# Optimized Ollama launcher (Windows) - same knobs as the .sh version
$env:OLLAMA_HOST = "127.0.0.1:11434"
$env:OLLAMA_FLASH_ATTENTION = "1"
$env:OLLAMA_KV_CACHE_TYPE = "q8_0"
$env:OLLAMA_MAX_LOADED_MODELS = "1"
$env:OLLAMA_NUM_PARALLEL = "1"
$env:OLLAMA_KEEP_ALIVE = "30m"
$env:OLLAMA_MAX_QUEUE="32"
$env:OLLAMA_LOAD_TIMEOUT="10m"
ollama serve
