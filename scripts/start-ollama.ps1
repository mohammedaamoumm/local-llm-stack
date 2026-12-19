# Starts the local Ollama server with the stack's configuration.
# Portable: binaries live in %USERPROFILE%\ollama-bin, models in %USERPROFILE%\.ollama\models.
param(
  [int]$ContextLength = 65536
)

$OllamaDir = if ($env:OLLAMA_BIN) { $env:OLLAMA_BIN } else { Join-Path $env:USERPROFILE 'ollama-bin' }
$OllamaExe = Join-Path $OllamaDir 'ollama.exe'

$env:OLLAMA_MODELS          = Join-Path $env:USERPROFILE '.ollama\models'
$env:OLLAMA_CONTEXT_LENGTH  = "$ContextLength"
$env:OLLAMA_FLASH_ATTENTION = '1'
$env:OLLAMA_KV_CACHE_TYPE   = 'q8_0'
$env:OLLAMA_HOST            = '127.0.0.1:11434'

if (-not (Test-Path $OllamaExe)) {
  throw "Ollama not found at $OllamaExe. Run setup-local-llm.ps1 first."
}

$log = Join-Path $env:LOCALAPPDATA 'ollama-serve.log'
Set-Location $OllamaDir
& $OllamaExe serve *>> $log
