#!/usr/bin/env bash
# Optimized Ollama launcher (Linux/macOS). Values from detect_hardware.py tiers.
set -euo pipefail
export OLLAMA_HOST="${OLLAMA_HOST:-127.0.0.1:11434}"
export OLLAMA_FLASH_ATTENTION=1          # faster attention, required for KV quant
export OLLAMA_KV_CACHE_TYPE=q8_0         # half the KV RAM of f16, ~no quality loss
export OLLAMA_MAX_LOADED_MODELS="${OLLAMA_MAX_LOADED_MODELS:-1}"  # avoid RAM thrash
export OLLAMA_NUM_PARALLEL="${OLLAMA_NUM_PARALLEL:-1}"            # parallel = KV x N
export OLLAMA_KEEP_ALIVE="${OLLAMA_KEEP_ALIVE:-30m}"              # no cold reloads
export OLLAMA_MAX_QUEUE="${OLLAMA_MAX_QUEUE:-32}"
export OLLAMA_LOAD_TIMEOUT="${OLLAMA_LOAD_TIMEOUT:-10m}"
exec "${OLLAMA_BIN:-ollama}" serve
