<#
  setup-local-llm.ps1 - Builds the local, free, offline LLM stack on Windows.

  Everything is user-level; no administrator rights are required.

  What it does:
    1. Installs Ollama (zip release) to %USERPROFILE%\ollama-bin
    2. Sets the user environment variables (models on the system drive, 64K context,
       flash attention, q8_0 KV cache)
    3. Installs the control scripts into %USERPROFILE%\local-llm and creates the
       auto-start item %APPDATA%\...\Startup\OllamaLocalLLM.vbs
    4. Starts Ollama on http://127.0.0.1:11434
    5. Pulls the 4 local models (autocomplete / fast / main / power)
    6. Rewires Claude Code to the local Ollama Anthropic-compatible endpoint
       (backup of the existing settings.json is kept)
    7. Installs OpenClaw, configures it against Ollama (glm-4.7-flash default,
       qwen3.5:9b fallback) and installs/starts its local Gateway on
       http://127.0.0.1:18789 (loopback + token auth)

  Usage:
    powershell -ExecutionPolicy Bypass -File scripts\setup-local-llm.ps1
    ... -SkipModels        (skip the ~30 GB of model downloads)
    ... -SkipClaude        (leave Claude Code settings alone)
    ... -SkipOpenClaw      (do not install/configure OpenClaw)
    ... -OllamaVersion v0.40.24
    ... -InstallDir C:\path\to\local-llm

  Requirements: Windows 10/11 x64, PowerShell 5.1+, internet access for the download.
  Optional: Node.js 24+ (OpenClaw), Python 3.10+ (helper scripts), Claude Code CLI.
#>
param(
  [string]$OllamaVersion = 'v0.40.24',
  [switch]$SkipModels,
  [switch]$SkipClaude,
  [switch]$SkipOpenClaw,
  [string]$InstallDir = $(Join-Path $env:USERPROFILE 'local-llm')
)

$ErrorActionPreference = 'Stop'
$ScriptDir  = $PSScriptRoot
$RepoRoot   = Split-Path -Parent $ScriptDir
$UserHome   = $env:USERPROFILE
$OllamaDir  = Join-Path $UserHome 'ollama-bin'
$OllamaExe  = Join-Path $OllamaDir 'ollama.exe'
$ModelsDir  = Join-Path $UserHome '.ollama\models'
$StartScript = Join-Path $InstallDir 'start-ollama.ps1'
$BaseUrl    = 'http://127.0.0.1:11434'
$Models     = @('qwen2.5-coder:1.5b', 'qwen3.5:4b', 'qwen3.5:9b', 'glm-4.7-flash')

function Test-Ollama {
  try {
    Invoke-WebRequest -Uri "$BaseUrl/api/version" -UseBasicParsing -TimeoutSec 2 -ErrorAction Stop | Out-Null
    return $true
  } catch { return $false }
}

function Write-Utf8NoBom([string]$Path, [string]$Content) {
  $utf8 = New-Object System.Text.UTF8Encoding($false)
  [System.IO.File]::WriteAllText($Path, $Content, $utf8)
}

function New-OllamaModelEntry {
  param(
    [string]$Id,
    [bool]$Reasoning,
    [string[]]$InputModalities,
    [int]$ContextWindow
  )
  $entry = [ordered]@{
    id            = $Id
    name          = $Id
    reasoning     = $Reasoning
    input         = $InputModalities
    cost          = [ordered]@{ input = 0; output = 0; cacheRead = 0; cacheWrite = 0 }
    contextWindow = $ContextWindow
    maxTokens     = 16384
    compat        = [ordered]@{
      supportsTools                   = $true
      supportsUsageInStreaming        = $true
      supportsJsonSchemaResponseFormat = $true
    }
    contextTokens = 32768
  }
  if ($Reasoning) {
    $entry.thinkingLevelMap = [ordered]@{
      off = 'false'; minimal = $null; low = 'true'; medium = 'true'
      high = 'true'; xhigh = $null; max = 'true'
    }
  }
  return [pscustomobject]$entry
}

New-Item -ItemType Directory -Force -Path $InstallDir, $ModelsDir | Out-Null

# ---------------------------------------------------------------- 1. Ollama binary
Write-Host '=== 1/7 Ollama binary ==='
if (-not (Test-Path $OllamaExe)) {
  $zip = Join-Path $env:TEMP 'ollama-windows-amd64.zip'
  $url = "https://github.com/ollama/ollama/releases/download/$OllamaVersion/ollama-windows-amd64.zip"
  Write-Host "Downloading $url"
  Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing
  New-Item -ItemType Directory -Force -Path $OllamaDir | Out-Null
  Expand-Archive -LiteralPath $zip -DestinationPath $OllamaDir -Force
  Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
}
& $OllamaExe --version

# ---------------------------------------------------------------- 2. User environment variables
Write-Host '=== 2/7 User environment variables ==='
$userVars = [ordered]@{
  OLLAMA_MODELS          = $ModelsDir
  OLLAMA_CONTEXT_LENGTH  = '65536'
  OLLAMA_FLASH_ATTENTION = '1'
  OLLAMA_KV_CACHE_TYPE   = 'q8_0'
}
foreach ($k in $userVars.Keys) {
  [Environment]::SetEnvironmentVariable($k, $userVars[$k], 'User')
  Set-Item -Path "Env:$k" -Value $userVars[$k]
}
$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
if ($null -eq $userPath) { $userPath = '' }
if (-not (($userPath -split ';') -contains $OllamaDir)) {
  $newPath = if ($userPath.TrimEnd(';')) { $userPath.TrimEnd(';') + ';' + $OllamaDir } else { $OllamaDir }
  [Environment]::SetEnvironmentVariable('Path', $newPath, 'User')
}
$env:Path = (@($OllamaDir, (Join-Path $env:APPDATA 'npm'), $env:Path) -join ';')

# ---------------------------------------------------------------- 3. Scripts + startup item
Write-Host '=== 3/7 Control scripts and startup item ==='
$copies = @(
  @{ Src = Join-Path $ScriptDir 'llama.ps1';               Dst = Join-Path $InstallDir 'llama.ps1' },
  @{ Src = Join-Path $ScriptDir 'start-ollama.ps1';        Dst = $StartScript },
  @{ Src = Join-Path $RepoRoot 'python\llm.py';            Dst = Join-Path $InstallDir 'llm.py' },
  @{ Src = Join-Path $RepoRoot 'docs\SETUP.md';            Dst = Join-Path $InstallDir 'SETUP.md' },
  @{ Src = Join-Path $RepoRoot 'docs\OPENCLAW-GUIDE.md';   Dst = Join-Path $InstallDir 'OPENCLAW-GUIDE.md' }
)
foreach ($c in $copies) {
  if (Test-Path $c.Src) {
    $srcFull = [System.IO.Path]::GetFullPath($c.Src)
    $dstFull = [System.IO.Path]::GetFullPath($c.Dst)
    if ($srcFull -ne $dstFull) {
      Copy-Item -LiteralPath $c.Src -Destination $c.Dst -Force
    }
  }
}
if (-not (Test-Path $StartScript)) {
  throw "start-ollama.ps1 is missing from $InstallDir and from $ScriptDir."
}

$startupDir = [Environment]::GetFolderPath('Startup')
$vbsPath = Join-Path $startupDir 'OllamaLocalLLM.vbs'
$vbsTemplate = @'
Set WshShell = CreateObject("WScript.Shell")
WshShell.Run "powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File ""__START__""", 0, False
'@
Write-Utf8NoBom $vbsPath ($vbsTemplate.Replace('__START__', $StartScript))
Write-Host "Installed scripts: $InstallDir"
Write-Host "Startup item     : $vbsPath"

# ---------------------------------------------------------------- 4. Start Ollama
Write-Host '=== 4/7 Start Ollama ==='
if (Test-Ollama) {
  Write-Host "Ollama already running at $BaseUrl"
} else {
  Start-Process -FilePath 'powershell.exe' `
    -ArgumentList @('-NoProfile', '-WindowStyle', 'Hidden', '-ExecutionPolicy', 'Bypass', '-File', "`"$StartScript`"") `
    -WindowStyle Hidden
  $deadline = (Get-Date).AddSeconds(30)
  while ((Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 700; if (Test-Ollama) { break } }
  if (-not (Test-Ollama)) { throw "Ollama did not start. Check $env:LOCALAPPDATA\ollama-serve.log" }
  Write-Host "Ollama started at $BaseUrl"
}

# ---------------------------------------------------------------- 5. Models
Write-Host '=== 5/7 Models ==='
if ($SkipModels) {
  Write-Host 'Skipped (-SkipModels)'
} else {
  foreach ($m in $Models) {
    Write-Host "--- pulling $m ---"
    & $OllamaExe pull $m
  }
}
& $OllamaExe list

# ---------------------------------------------------------------- 6. Claude Code
Write-Host '=== 6/7 Claude Code -> Ollama ==='
if ($SkipClaude) {
  Write-Host 'Skipped (-SkipClaude)'
} else {
  $claudeDir = Join-Path $UserHome '.claude'
  New-Item -ItemType Directory -Force -Path $claudeDir | Out-Null
  $settingsPath = Join-Path $claudeDir 'settings.json'
  $backupPath   = "$settingsPath.backup-before-ollama"
  if ((Test-Path $settingsPath) -and -not (Test-Path $backupPath)) {
    Copy-Item -LiteralPath $settingsPath -Destination $backupPath
  }
  $localEnv = [ordered]@{
    ANTHROPIC_BASE_URL               = 'http://127.0.0.1:11434'
    ANTHROPIC_AUTH_TOKEN             = 'ollama'
    ANTHROPIC_MODEL                  = 'qwen3.5:9b'
    ANTHROPIC_DEFAULT_OPUS_MODEL     = 'glm-4.7-flash'
    ANTHROPIC_DEFAULT_SONNET_MODEL   = 'qwen3.5:9b'
    ANTHROPIC_DEFAULT_HAIKU_MODEL    = 'qwen3.5:4b'
    ANTHROPIC_SMALL_FAST_MODEL       = 'qwen3.5:4b'
    CLAUDE_CODE_MAX_OUTPUT_TOKENS    = '8192'
    CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC = '1'
    CLAUDE_CODE_MAX_CONTEXT_TOKENS   = '65536'
    API_TIMEOUT_MS                   = '600000'
  }
  if (-not (Test-Path $settingsPath)) {
    $newSettings = [ordered]@{
      autoUpdatesChannel = 'latest'
      theme              = 'light'
      env                = $localEnv
    }
    Write-Utf8NoBom $settingsPath ($newSettings | ConvertTo-Json -Depth 6)
  } else {
    $cur = Get-Content -Path $settingsPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if (-not $cur.PSObject.Properties['env']) {
      $cur | Add-Member -NotePropertyName env -NotePropertyValue ([pscustomobject]$localEnv)
    } else {
      foreach ($k in $localEnv.Keys) {
        $cur.env | Add-Member -NotePropertyName $k -NotePropertyValue $localEnv[$k] -Force
      }
    }
    Write-Utf8NoBom $settingsPath ($cur | ConvertTo-Json -Depth 10)
  }
  Write-Host "Claude Code settings updated: $settingsPath"

  # Approve the local dummy key "ollama" so Claude Code does not ask for a login.
  $claudeJson = Join-Path $UserHome '.claude.json'
  if ((Test-Path $claudeJson) -and (Get-Command python -ErrorAction SilentlyContinue)) {
    $py = @'
import json, os
p = os.path.join(os.path.expanduser("~"), ".claude.json")
if os.path.exists(p):
    try:
        d = json.load(open(p, encoding="utf-8"))
    except Exception:
        raise SystemExit(0)
    c = d.setdefault("customApiKeyResponses", {})
    a = c.setdefault("approved", [])
    if "ollama" not in a:
        a.append("ollama")
        json.dump(d, open(p, "w", encoding="utf-8"), indent=2)
'@
    try { $py | python - 2>$null | Out-Null } catch { Write-Warning 'Could not approve the local key automatically; approve "ollama" when Claude Code asks.' }
  }
}

# ---------------------------------------------------------------- 7. OpenClaw
Write-Host '=== 7/7 OpenClaw -> Ollama ==='
if ($SkipOpenClaw) {
  Write-Host 'Skipped (-SkipOpenClaw)'
} else {
  $npm = Get-Command npm -ErrorAction SilentlyContinue
  if (-not $npm) {
    Write-Warning 'npm (Node.js) not found. Install Node.js 24+, then re-run this script with -SkipModels -SkipClaude.'
  } else {
    $ocCmd = Join-Path $env:APPDATA 'npm\openclaw.ps1'
    if (-not (Test-Path $ocCmd)) {
      Write-Host 'Installing OpenClaw (npm install -g openclaw)...'
      npm install -g openclaw --no-fund --no-audit
    }
    if (-not (Test-Path $ocCmd)) {
      $found = Get-Command openclaw -ErrorAction SilentlyContinue
      if ($found) { $ocCmd = $found.Source }
    }
    $ocConfig = Join-Path $UserHome '.openclaw\openclaw.json'
    if (-not (Test-Path $ocConfig)) {
      Write-Host 'OpenClaw onboarding (Ollama provider)...'
      & $ocCmd onboard --non-interactive --accept-risk --skip-health --auth-choice ollama --custom-base-url $BaseUrl --custom-model-id 'qwen3.5:9b'
    }
    if (Test-Path $ocConfig) {
      $oc = Get-Content -Path $ocConfig -Raw -Encoding UTF8 | ConvertFrom-Json
      if (-not $oc.models -or -not $oc.models.providers -or -not $oc.models.providers.ollama) {
        throw 'OpenClaw config has no Ollama provider. Run "openclaw onboard" manually, then re-run with -SkipModels -SkipClaude.'
      }
      $provider = $oc.models.providers.ollama
      $desired = @(
        (New-OllamaModelEntry -Id 'glm-4.7-flash'       -Reasoning $true  -InputModalities @('text')          -ContextWindow 202752),
        (New-OllamaModelEntry -Id 'qwen3.5:9b'          -Reasoning $true  -InputModalities @('text', 'image') -ContextWindow 262144),
        (New-OllamaModelEntry -Id 'qwen3.5:4b'          -Reasoning $true  -InputModalities @('text', 'image') -ContextWindow 262144),
        (New-OllamaModelEntry -Id 'qwen2.5-coder:1.5b'  -Reasoning $false -InputModalities @('text')          -ContextWindow 32768)
      )
      $existing = @($provider.models | Where-Object { $_ })
      $merged = @($desired)
      foreach ($e in $existing) {
        if (-not ($desired | Where-Object { $_.id -eq $e.id })) { $merged += $e }
      }
      $provider | Add-Member -NotePropertyName baseUrl -NotePropertyValue $BaseUrl -Force
      $provider | Add-Member -NotePropertyName api -NotePropertyValue 'ollama' -Force
      $provider | Add-Member -NotePropertyName apiKey -NotePropertyValue 'ollama-local' -Force
      $provider | Add-Member -NotePropertyName models -NotePropertyValue $merged -Force
      if (-not $oc.agents -or -not $oc.agents.defaults) {
        throw 'OpenClaw config has no agents.defaults section. Re-run "openclaw onboard" and retry.'
      }
      $oc.agents.defaults | Add-Member -NotePropertyName model -NotePropertyValue ([pscustomobject]@{
        primary   = 'ollama/glm-4.7-flash'
        fallbacks = @('ollama/qwen3.5:9b')
      }) -Force
      Write-Utf8NoBom $ocConfig ($oc | ConvertTo-Json -Depth 30)
      Write-Host "OpenClaw config updated: $ocConfig"

      $gatewayCmd = Join-Path $UserHome '.openclaw\gateway.cmd'
      if (-not (Test-Path $gatewayCmd)) {
        & $ocCmd gateway install
      }
      & $ocCmd gateway restart 2>$null
      if ($LASTEXITCODE -ne 0) { & $ocCmd gateway start }
      & $ocCmd models list --provider ollama
    }
  }
}

Write-Host ''
Write-Host '=== DONE ==='
Write-Host "Ollama API : $BaseUrl  (OpenAI: $BaseUrl/v1, Anthropic: $BaseUrl/v1/messages)"
Write-Host "Control    : $InstallDir\llama.ps1 status | start | stop | chat | test"
Write-Host 'OpenClaw   : http://127.0.0.1:18789/  (openclaw dashboard)'
Write-Host 'Claude Code: claude  (or llama.ps1 claude)'
