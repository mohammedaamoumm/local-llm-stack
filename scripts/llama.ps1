<#
  llama.ps1 - Control the local LLM stack (Ollama + local models + OpenClaw), 100% free/offline.

  Portable: resolves everything from %USERPROFILE% and the folder containing this script.
  Works both from the repo (scripts\llama.ps1) and from the installed copy (%USERPROFILE%\local-llm\llama.ps1).

  Usage (from any PowerShell window):
    & "$env:USERPROFILE\local-llm\llama.ps1" status
    & "$env:USERPROFILE\local-llm\llama.ps1" start | stop | restart
    & "$env:USERPROFILE\local-llm\llama.ps1" models | ps | pull <model>
    & "$env:USERPROFILE\local-llm\llama.ps1" chat [model] [prompt]
    & "$env:USERPROFILE\local-llm\llama.ps1" ask <model> <prompt>
    & "$env:USERPROFILE\local-llm\llama.ps1" test [model]
    & "$env:USERPROFILE\local-llm\llama.ps1" claude [args]
    & "$env:USERPROFILE\local-llm\llama.ps1" openclaw [args]
    & "$env:USERPROFILE\local-llm\llama.ps1" help

  Tip: add an alias to your PowerShell profile:
    Add-Content $PROFILE "Set-Alias llama '$(Join-Path $env:USERPROFILE 'local-llm\llama.ps1')'"
  Then simply: llama status, llama start, llama chat fast "hello"
#>
param(
  [Parameter(Position = 0)][string]$Command = 'status',
  [Parameter(Position = 1, ValueFromRemainingArguments = $true)][string[]]$Rest
)

$ErrorActionPreference = 'Continue'
$Root        = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$OllamaBin   = if ($env:OLLAMA_BIN) { $env:OLLAMA_BIN } else { Join-Path $env:USERPROFILE 'ollama-bin' }
$OllamaExe   = Join-Path $OllamaBin 'ollama.exe'
$StartScript = Join-Path $Root 'start-ollama.ps1'
if (-not (Test-Path $StartScript)) {
  $StartScript = Join-Path $env:USERPROFILE 'local-llm\start-ollama.ps1'
}
$ModelsDir   = Join-Path $env:USERPROFILE '.ollama\models'
$OllamaHost  = '127.0.0.1:11434'
$BaseUrl     = "http://$OllamaHost"
$NpmGlobal   = Join-Path $env:APPDATA 'npm'

# Same configuration as start-ollama.ps1 / user environment variables
$env:OLLAMA_MODELS          = $ModelsDir
$env:OLLAMA_CONTEXT_LENGTH  = '65536'
$env:OLLAMA_FLASH_ATTENTION = '1'
$env:OLLAMA_KV_CACHE_TYPE   = 'q8_0'
$env:OLLAMA_HOST            = $OllamaHost
$env:Path = (@($NpmGlobal, $OllamaBin, $env:Path) -join ';')

function Test-Server {
  try {
    Invoke-WebRequest -Uri "$BaseUrl/api/version" -UseBasicParsing -TimeoutSec 2 -ErrorAction Stop | Out-Null
    return $true
  } catch { return $false }
}
function Get-ServerVersion {
  try { return (Invoke-RestMethod -Uri "$BaseUrl/api/version" -TimeoutSec 2).version } catch { return $null }
}
function Get-Listener {
  Get-NetTCPConnection -LocalPort 11434 -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
}
function Test-Port([int]$Port, [int]$TimeoutMs = 500) {
  $client = New-Object System.Net.Sockets.TcpClient
  try {
    $ar = $client.BeginConnect('127.0.0.1', $Port, $null, $null)
    if ($ar.AsyncWaitHandle.WaitOne($TimeoutMs)) { $client.EndConnect($ar); return $true }
    return $false
  } catch { return $false } finally { $client.Close() }
}
function Resolve-Model([string]$name) {
  switch -Regex ($name.ToLower()) {
    '^(autocomplete|tiny|1\.5b)$' { return 'qwen2.5-coder:1.5b' }
    '^(fast|4b)$'                 { return 'qwen3.5:4b' }
    '^(main|9b)$'                 { return 'qwen3.5:9b' }
    '^(power|heavy|glm)$'         { return 'glm-4.7-flash' }
    default                       { return $name }
  }
}
function Start-Server {
  if (Test-Server) { Write-Host "Ollama is already running at $BaseUrl (v$(Get-ServerVersion))."; return }
  if (-not (Test-Path $OllamaExe))  { Write-Host "ERROR: $OllamaExe not found. Run setup-local-llm.ps1 first."; exit 1 }
  if (-not (Test-Path $StartScript)) { Write-Host "ERROR: $StartScript missing. Run setup-local-llm.ps1 first."; exit 1 }
  Start-Process -FilePath 'powershell.exe' `
    -ArgumentList @('-NoProfile', '-WindowStyle', 'Hidden', '-ExecutionPolicy', 'Bypass', '-File', "`"$StartScript`"") `
    -WindowStyle Hidden
  $deadline = (Get-Date).AddSeconds(30)
  while ((Get-Date) -lt $deadline) {
    Start-Sleep -Milliseconds 700
    if (Test-Server) { break }
  }
  if (Test-Server) {
    Write-Host "Ollama started at $BaseUrl (v$(Get-ServerVersion))."
    Write-Host "Log: $env:LOCALAPPDATA\ollama-serve.log"
  } else {
    Write-Host "Ollama did not answer within 30 s. Check $env:LOCALAPPDATA\ollama-serve.log"
    exit 1
  }
}
function Stop-Server {
  $c = Get-Listener
  if (-not $c) { Write-Host 'Ollama is not running.'; return }
  $serverPid = $c.OwningProcess
  Get-CimInstance Win32_Process -Filter "ParentProcessId=$serverPid" -ErrorAction SilentlyContinue |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  Stop-Process -Id $serverPid -Force -ErrorAction SilentlyContinue
  Start-Sleep -Milliseconds 800
  if (Test-Server) { Write-Host 'WARNING: port 11434 still answers.' } else { Write-Host 'Ollama stopped.' }
}
function Show-Status {
  if (Test-Server) {
    Write-Host "Ollama: RUNNING at $BaseUrl (v$(Get-ServerVersion))"
    $c = Get-Listener
    if ($c) { Write-Host "  PID $($c.OwningProcess) | log: $env:LOCALAPPDATA\ollama-serve.log" }
    if (Test-Path $OllamaExe) {
      Write-Host '--- loaded models ---'
      & $OllamaExe ps 2>$null
      Write-Host '--- installed models ---'
      & $OllamaExe list 2>$null
    }
  } else {
    Write-Host 'Ollama: STOPPED  (run: llama.ps1 start)'
  }
  Write-Host '--- OpenClaw gateway ---'
  # Fast port check (do not call "openclaw gateway status" here: it can block while the gateway is busy)
  $openclaw = Join-Path $NpmGlobal 'openclaw.ps1'
  if (-not (Test-Path $openclaw)) {
    $found = Get-Command openclaw -ErrorAction SilentlyContinue
    if ($found) { $openclaw = $found.Source }
  }
  if (Test-Port 18789) {
    Write-Host 'Gateway: RUNNING on http://127.0.0.1:18789/ (loopback, token auth)'
  } elseif ($openclaw -and (Test-Path $openclaw)) {
    Write-Host 'Gateway: not listening on port 18789  (start: openclaw gateway start)'
  } else {
    Write-Host 'OpenClaw not installed.'
  }
  $startupVbs = Join-Path ([Environment]::GetFolderPath('Startup')) 'OpenClaw Gateway.vbs'
  if (Test-Path $startupVbs) { Write-Host 'Auto-start: OpenClaw Gateway.vbs found in Startup folder' }
  Write-Host 'For gateway details: openclaw gateway status'
  Write-Host '--- disk ---'
  $driveName = $env:SystemDrive.TrimEnd(':')
  $free = (Get-PSDrive -Name $driveName).Free
  Write-Host ("{0} free {1:n1} GB | models folder: {2}" -f $env:SystemDrive, ($free / 1GB), $ModelsDir)
}
function Show-Help {
  @'
llama.ps1 - local Ollama + OpenClaw control (free / offline)

  status                 Show Ollama, loaded/installed models, OpenClaw gateway, disk
  start | stop | restart Start / stop / restart the Ollama server on 127.0.0.1:11434
  models                 List installed models (ollama list)
  ps                     List models loaded in memory (ollama ps)
  pull <model>           Download a model (e.g. pull qwen3.5:4b)
  chat [model] [prompt]  Chat in the terminal. Model defaults to qwen3.5:4b.
                         Aliases: fast=4b, main=9b, power=glm, autocomplete=1.5b
                         Example: llama.ps1 chat power "Write a FastAPI hello world"
  ask <model> <prompt>   One-shot answer, then exits
  test [model]           Send a tiny request and print speed stats (default qwen3.5:4b)
  claude [args]          Launch Claude Code wired to local Ollama (settings.json already local)
  openclaw [args]        Run the OpenClaw CLI (e.g. openclaw models list, openclaw dashboard)
  help                   This help

Model roles:
  qwen2.5-coder:1.5b  autocomplete, tiny snippets           ~1 GB
  qwen3.5:4b          fast chat / quick edits               ~3.3 GB   (alias: fast)
  qwen3.5:9b          main daily driver (tools + vision)    ~6.6 GB   (alias: main)
  glm-4.7-flash       power coder, heavy/agent tasks        ~19 GB    (alias: power)
'@ | Write-Host
}

switch ($Command.ToLower()) {
  'start'   { Start-Server }
  'stop'    { Stop-Server }
  'restart' { Stop-Server; Start-Sleep -Seconds 1; Start-Server }
  'status'  { Show-Status }
  'models'  { & $OllamaExe list }
  'ps'      { & $OllamaExe ps }
  'pull' {
    if (-not $Rest -or $Rest.Count -lt 1) { Write-Host 'Usage: llama.ps1 pull <model>' }
    else { & $OllamaExe pull (Resolve-Model $Rest[0]) }
  }
  'chat' {
    $model = 'qwen3.5:4b'
    $promptParts = @()
    if ($Rest -and $Rest.Count -ge 1) {
      $first = $Rest[0]
      if ($first -match '^(autocomplete|tiny|fast|main|power|heavy|glm|qwen|llama|gemma|mistral|deepseek)') {
        $model = Resolve-Model $first
        if ($Rest.Count -gt 1) { $promptParts = $Rest[1..($Rest.Count - 1)] }
      } else {
        $promptParts = $Rest
      }
    }
    if (-not (Test-Server)) { Start-Server }
    if ($promptParts.Count -gt 0) { & $OllamaExe run $model ($promptParts -join ' ') }
    else { & $OllamaExe run $model }
  }
  'ask' {
    if (-not $Rest -or $Rest.Count -lt 2) { Write-Host 'Usage: llama.ps1 ask <model> <prompt...>' }
    else {
      if (-not (Test-Server)) { Start-Server }
      $model = Resolve-Model $Rest[0]
      $prompt = ($Rest[1..($Rest.Count - 1)] -join ' ')
      & $OllamaExe run $model $prompt
    }
  }
  'test' {
    $model = 'qwen3.5:4b'
    if ($Rest -and $Rest.Count -ge 1) { $model = Resolve-Model $Rest[0] }
    if (-not (Test-Server)) { Start-Server }
    $body = @{
      model    = $model
      stream   = $false
      messages = @(@{ role = 'user'; content = 'Reply with exactly: LOCAL_OK' })
    } | ConvertTo-Json -Depth 5
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $r = Invoke-RestMethod -Uri "$BaseUrl/api/chat" -Method Post -ContentType 'application/json' -Body $body -TimeoutSec 900
    $sw.Stop()
    $pe = if ($r.prompt_eval_duration -gt 0) { $r.prompt_eval_count / ($r.prompt_eval_duration / 1e9) } else { 0 }
    $ge = if ($r.eval_duration -gt 0) { $r.eval_count / ($r.eval_duration / 1e9) } else { 0 }
    Write-Host ("model: {0} | reply: {1} | total {2:n1}s | prompt {3} tok @ {4:n1} tok/s | gen {5} tok @ {6:n1} tok/s" -f $model, $r.message.content, $sw.Elapsed.TotalSeconds, $r.prompt_eval_count, $pe, $r.eval_count, $ge)
  }
  'claude' {
    $claude = Join-Path $env:USERPROFILE '.local\bin\claude.exe'
    $cmd = Get-Command claude -ErrorAction SilentlyContinue
    if ($cmd) { & $cmd.Source @Rest }
    elseif (Test-Path $claude) { & $claude @Rest }
    else { Write-Host "Claude Code CLI not found (expected 'claude' in PATH or $claude)." }
  }
  'openclaw' {
    $oc = Join-Path $NpmGlobal 'openclaw.ps1'
    if (-not (Test-Path $oc)) {
      $found = Get-Command openclaw -ErrorAction SilentlyContinue
      if ($found) { $oc = $found.Source }
    }
    if ($oc -and (Test-Path $oc)) { & $oc @Rest }
    else { Write-Host 'OpenClaw not installed. Run setup-local-llm.ps1 first.' }
  }
  'help'    { Show-Help }
  default   { Write-Host "Unknown command: $Command"; Write-Host ''; Show-Help }
}
