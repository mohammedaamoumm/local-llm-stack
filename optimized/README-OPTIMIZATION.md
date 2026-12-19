# Making local-llm-stack fast on any computer
Core principle: **inference is memory-bandwidth bound.** Speed = how fast weights+KV
stream from RAM/VRAM. Every knob below either shrinks that stream or avoids reloading it.

## 1. Right-size the model (biggest lever, 2-10x)
Run `python3 detect_hardware.py` → tier by RAM/VRAM:
| Tier | RAM/VRAM | Main | Fast | Autocomplete | num_ctx |
|---|---|---|---|---|---|
| potato | <7GB | qwen2.5-coder:1.5b | 1.5b | 0.5b | 4096 |
| low | 8GB | qwen3.5:4b | 1.5b | 1.5b | 8192 |
| mid | 16GB | qwen3.5:9b | 4b | 1.5b | 16384 |
| high | 32GB | qwen3.5:9b | 4b | 1.5b | 32768 |
| workstation | 64GB | glm-4.7-flash | 9b | 1.5b | 65536 |
Rule: weights + KV + ~1GB overhead <= 70% of RAM (or VRAM). Swapping = 10-50x slower.
Route by task: autocomplete→1.5b, chat→fast, agent→main. Never use the big model for everything.
## 2. Quantization
Q4_K_M default (best tok/s per GB, near-lossless). Q5_K_M/Q8_0 only if it still fits
VRAM with 20% headroom (quality up, speed down). Q3/IQ only <4GB. FP16 on CPU = pointless.
## 3. Context = hidden RAM (KV cache)
KV bytes ≈ 2 × layers × kv_heads × head_dim × num_ctx × bytes/elem, **per parallel slot**.
64K ctx can cost more RAM than the model. Cap num_ctx to the tier; raise only for agent tasks.
## 4. Flash attention + KV quantization
`OLLAMA_FLASH_ATTENTION=1` + `OLLAMA_KV_CACHE_TYPE=q8_0` → KV RAM halved vs f16,
negligible quality loss, faster long-context. q4_0 only on potato tier.
## 5. Threads & batch
`num_thread` = **physical** cores (hyperthreads thrash bandwidth). `num_batch=512`
(prompt processing; 1024 on workstation). Verify with bench.py thread sweep — fewer can win.
## 6. Never reload: keep-alive + preload
`OLLAMA_KEEP_ALIVE=30m` (or -1 for the main model on a dedicated box) + `preload.py`
at login. Cold load measured here: 9-27s. Warm TTFT: 0.09s.
## 7. Concurrency discipline
`OLLAMA_MAX_LOADED_MODELS=1` (low) / 2 (mid+), `OLLAMA_NUM_PARALLEL=1` (2 only 32GB+):
each extra loaded model / parallel slot multiplies KV and evicts the working model.
## 8. GPU offload
All layers on GPU if model+KV fits VRAM (`num_gpu=999`); partial offload still helps
but the CPU-resident layers set the floor. Apple Silicon: unified memory = treat RAM as VRAM.
## 9. Prompt-side speed
Stable system prompt (prefix/KV reuse), cap `num_predict`, use stop tokens,
stream output (perceived latency), summarize long histories instead of growing ctx.
## 10. Measure, don't guess
`python3 bench.py <model> --ctx 4096 --threads 4` → cold/warm TTFT, prompt & gen tok/s.
Re-run after every knob change; shared/noisy machines need medians of warm runs.

## One-click setup (any user, any machine)
Prerequisite: Python 3. Then one command does everything — hardware detection,
Ollama install if missing, optimized server (flash-attention, q8_0 KV cache,
keep-alive, queue/timeout limits), tier model pull (deduplicated), preload,
smoke test, config.json + env file, autostart (systemd user / Windows Startup):
- Linux/macOS: `./install.sh`  (options: `--dry-run --fast-only --no-autostart --bench`)
- Windows: `powershell -ExecutionPolicy Bypass -File .\install.ps1`  (options: `-DryRun -FastOnly -NoAutostart -Bench`)
`--fast-only` pulls only the fast model (small download, ideal first run).
Custom Ollama binary: `OLLAMA_BIN=/path/to/ollama ./install.sh`.
