# One-click local LLM setup (Windows): detect hardware -> install Ollama if
# missing -> start optimized server -> pull tier models -> preload -> smoke test.
# Usage: powershell -ExecutionPolicy Bypass -File .\install.ps1 [-DryRun] [-FastOnly] [-NoAutostart] [-Bench]
param([switch]$DryRun,[switch]$FastOnly,[switch]$NoAutostart,[switch]$Bench)
$ErrorActionPreference="Stop"; Set-Location $PSScriptRoot
function Say($m){ Write-Host "`n==> $m" -ForegroundColor Cyan }
function Run($cmd){ if($DryRun){ Write-Host "[dry-run] $cmd" } else { Invoke-Expression $cmd } }

$py = (Get-Command python -ErrorAction SilentlyContinue).Source
if(-not $py){ $py = (Get-Command py -ErrorAction SilentlyContinue).Source }
if(-not $py){ throw "Python 3 required: https://www.python.org/downloads/ (tick 'Add to PATH')" }

Say "1/6 Detecting hardware"
& $py detect_hardware.py | Out-File -Encoding utf8 config.json
$cfg = Get-Content config.json -Raw | ConvertFrom-Json
$cfg | ConvertTo-Json -Depth 5
$main=$cfg.models.main; $fast=$cfg.models.fast; $auto=$cfg.models.autocomplete
Write-Host "Tier: $($cfg.tier) | main=$main fast=$fast autocomplete=$auto"
foreach($p in $cfg.env.PSObject.Properties){ Set-Item "env:$($p.Name)" $p.Value }
$env:OLLAMA_MAX_QUEUE="32"; $env:OLLAMA_LOAD_TIMEOUT="10m"

Say "2/6 Installing Ollama (if missing)"
if(Get-Command ollama -ErrorAction SilentlyContinue){ ollama --version }
elseif(Get-Command winget -ErrorAction SilentlyContinue){ Run "winget install --id Ollama.Ollama -e --accept-source-agreements --accept-package-agreements" }
else { throw "Install Ollama from https://ollama.com/download then re-run" }

Say "3/6 Starting optimized server (flash-attn, q8_0 KV, keep-alive 30m)"
try { Invoke-RestMethod http://127.0.0.1:11434/api/version | Out-Null; Write-Host "Ollama already running" }
catch { if($DryRun){ Write-Host "[dry-run] Start-Process ollama serve (hidden)" }
  else { Start-Process ollama -ArgumentList "serve" -WindowStyle Hidden
    foreach($i in 1..30){ Start-Sleep 1; try{ Invoke-RestMethod http://127.0.0.1:11434/api/version | Out-Null; break }catch{} } } }

Say "4/6 Pulling models for tier '$($cfg.tier)'"
$models = if($FastOnly){ @($fast) } else { @($main,$fast,$auto) | Select-Object -Unique }
foreach($m in $models){ Run "ollama pull $m" }

Say "5/6 Preloading fast model + smoke test"
if($DryRun){ Write-Host "[dry-run] $py preload.py $fast" } else {
  & $py preload.py $fast | Out-Null; Write-Host "preloaded $fast"
  $r = Invoke-RestMethod -Method Post http://127.0.0.1:11434/api/generate -Body (@{model=$fast;prompt="Reply with exactly: OK";stream=$false;options=@{num_predict=8}} | ConvertTo-Json) -ContentType "application/json"
  Write-Host "smoke: $($r.response.Trim())" }

Say "6/6 Autostart + config"
$lines = foreach($p in $cfg.env.PSObject.Properties){ "`$env:$($p.Name)=`"$($p.Value)`"" }
($lines + '$env:OLLAMA_MAX_QUEUE="32"','$env:OLLAMA_LOAD_TIMEOUT="10m"') | Out-File -Encoding utf8 env.ps1
Write-Host "wrote config.json + env.ps1"
if(-not $NoAutostart -and -not $DryRun){
  $vbs = Join-Path ([Environment]::GetFolderPath("Startup")) "local-llm.vbs"
  $dir = $PSScriptRoot -replace '"','""'
  "CreateObject(`"Wscript.Shell`").Run `"powershell -WindowStyle Hidden -ExecutionPolicy Bypass -File `"`"$dir\start-ollama-optimized.ps1`"`"`", 0" | Out-File -Encoding ascii $vbs
  Write-Host "autostart enabled: $vbs" } else { Write-Host "autostart skipped" }
if($Bench -and -not $DryRun){ & $py bench.py $fast }
Say "Done. Chat: ollama run $fast | API: http://127.0.0.1:11434 | Bench: python bench.py $fast"
