# Local LLM Stack — free, offline AI coding environment on Windows

A fully local AI coding setup: **Ollama** serving open-weight models, **Claude Code** rewired to the local
Anthropic-compatible API, and **OpenClaw** as a local developer agent with a browser UI — all on
`127.0.0.1`, with **no paid API keys, no cloud, and no subscriptions**.

![OpenClaw web UI connected to the local gateway](docs/screenshots/openclaw-chat-test.png)

*OpenClaw web UI (`http://127.0.0.1:18789/chat/main`) connected to the local Gateway and sending the first
prompt to `glm-4.7-flash` (cold model load in progress).*

## What this repo gives you

- **One-command bootstrap** (`scripts/setup-local-llm.ps1`) that rebuilds the whole stack at user level (no admin).
- **PowerShell control script** (`scripts/llama.ps1`): `status`, `start`, `stop`, `restart`, `chat`, `test`,
  `pull`, `claude`, `openclaw`.
- **4 local models** with clear roles: `glm-4.7-flash` (power coder), `qwen3.5:9b` (main),
  `qwen3.5:4b` (fast), `qwen2.5-coder:1.5b` (autocomplete).
- **Claude Code** wired to Ollama's Anthropic-compatible endpoint (main → 9b, Opus → GLM, Haiku → 4b).
- **OpenClaw** configured against Ollama (GLM default, 9b fallback), local Gateway on loopback with token auth.
- **Auto-start at login** for both Ollama and the OpenClaw Gateway (Startup-folder `.vbs` items).
- **Python helpers** (`llm.py`, `bench.py`) using the OpenAI-compatible API.
- **Documentation**: full setup reference, prompt-engineering guide for local coding agents, sanitized config examples.

## Architecture

```mermaid
flowchart LR
    CC["Claude Code CLI"] -->|"Anthropic /v1/messages"| OLL["Ollama :11434"]
    OC["OpenClaw UI :18789 / CLI"] -->|"Ollama native /api/chat"| OLL
    PY["Python llm.py / bench.py"] -->|"OpenAI /v1"| OLL
    PS["llama.ps1"] -->|"start / stop / status"| OLL
    OLL --> GLM["glm-4.7-flash 19 GB"]
    OLL --> Q9["qwen3.5:9b 6.6 GB"]
    OLL --> Q4["qwen3.5:4b 3.3 GB"]
    OLL --> QC["qwen2.5-coder:1.5b 1 GB"]
```

Both services bind to `127.0.0.1` only. The OpenClaw Gateway uses a local token generated at onboarding
(stored in `%USERPROFILE%\.openclaw\openclaw.json`; never commit that file).

## Models

| Role | Model | Size | Use it for |
|---|---|---|---|
| Power / agent | `glm-4.7-flash` | ~19 GB | Multi-file features, refactors, agentic tool loops (30B MoE, ~4 active experts) |
| Main | `qwen3.5:9b` | 6.6 GB | Daily coding/chat, tools, vision; OpenClaw fallback |
| Fast | `qwen3.5:4b` | 3.3 GB | Quick questions and small edits |
| Autocomplete | `qwen2.5-coder:1.5b` | ~1 GB | FIM/tab completion, tiny snippets |

Models are stored in `%USERPROFILE%\.ollama\models` (system drive). Exact sizes and measured speeds are in
[`docs/SETUP.md`](docs/SETUP.md).

## Quick start

**Requirements:** Windows 10/11 x64, PowerShell 5.1+, ~31 GB free disk for all models, internet access for the
initial download. Optional: Node.js 24+ (OpenClaw), Python 3.10+ (helpers), Claude Code CLI.
No administrator rights required.

```powershell
git clone https://github.com/<your-user>/local-llm-stack.git
cd local-llm-stack

# Full setup: Ollama + env vars + auto-start + models + Claude Code + OpenClaw gateway
powershell -ExecutionPolicy Bypass -File scripts\setup-local-llm.ps1

# Or skip parts:
#   -SkipModels   -SkipClaude   -SkipOpenClaw   -OllamaVersion v0.40.24
```

Then check everything:

```powershell
& "$env:USERPROFILE\local-llm\llama.ps1" status
& "$env:USERPROFILE\local-llm\llama.ps1" test fast
```

`test fast` should reply `LOCAL_OK` and print timing stats.

## Daily usage

```powershell
# Control the Ollama server
& "$env:USERPROFILE\local-llm\llama.ps1" status
& "$env:USERPROFILE\local-llm\llama.ps1" start
& "$env:USERPROFILE\local-llm\llama.ps1" chat fast "Explain Python decorators in 5 lines"
& "$env:USERPROFILE\local-llm\llama.ps1" chat power "Write a FastAPI hello world"

# OpenClaw (local developer agent)
openclaw dashboard                     # web UI -> http://127.0.0.1:18789/
openclaw tui                           # terminal UI
openclaw gateway status
openclaw agent exec --cwd C:\dev\myapp --model ollama/glm-4.7-flash --local-model-lean --thinking off "Add a /health endpoint and a test"

# Claude Code (already wired to Ollama)
claude
claude --model qwen3.5:4b              # faster

# Python helper
pip install -r python\requirements.txt
python python\llm.py qwen3.5:4b "Hello"
```

First request after idle is slow: the model loads from disk (40–75 s for GLM) and the prompt is evaluated.
On the reference laptop CPU+GPU split, expect ~8 tok/s generation for GLM/4B, ~4 tok/s for 9B, and
~11 minutes for a full multi-step OpenClaw agent task. Keep sessions alive and batch instructions.

## Measured results (reference machine)

Reference machine: Xeon E-2186M (6c/12t), 32 GB RAM, Quadro P1000 4 GB, Windows 11, Ollama 0.40.24,
OpenClaw 2026.12.15.

| Test | Outcome |
|---|---|
| `llama.ps1 test fast` | `LOCAL_OK` (qwen3.5:4b), ~40 s cold |
| Claude Code one-shot | `LOCAL_OK` on qwen3.5:9b (slow first prefill ~4–6 min at 64K context) |
| OpenClaw `infer model run --gateway` (GLM, cold) | `GLM_OK` in 116 s |
| OpenClaw agent `exec` (`--local-model-lean --thinking off`) | Wrote and ran `fizz.py` correctly in 674 s (~11 min) — artifact in [`examples/fizz.py`](examples/fizz.py) |
| OpenClaw web UI | Gateway token accepted; prompt sent to `glm-4.7-flash` — screenshot above |

## Repository layout

```text
.
├── README.md
├── LICENSE
├── .gitignore
├── config/
│   ├── claude-settings.example.json     # Claude Code -> local Ollama settings (no secrets)
│   └── openclaw.example.json            # sanitized OpenClaw reference (placeholder token)
├── docs/
│   ├── SETUP.md                         # complete setup/configuration reference
│   ├── OPENCLAW-GUIDE.md                # how to prompt and build apps with OpenClaw
│   └── screenshots/openclaw-chat-test.png
├── examples/
│   └── fizz.py                          # artifact from the measured OpenClaw agent test
├── python/
│   ├── llm.py                           # tiny OpenAI-compatible helper with model constants
│   ├── bench.py                         # per-model speed/VRAM benchmark
│   └── requirements.txt
└── scripts/
    ├── setup-local-llm.ps1              # reproducible installer / configurator
    ├── llama.ps1                        # control script (start/stop/status/chat/test/...)
    └── start-ollama.ps1                 # Ollama server launcher with stack env vars
```

## Configuration and secrets

- The setup script writes the real configs and keeps backups; this repo only contains **sanitized examples**.
- The OpenClaw gateway token is generated during onboarding. Read it in an interactive terminal with
  `openclaw gateway auth-token --show`; it lives in `%USERPROFILE%\.openclaw\openclaw.json` under
  `gateway.auth.token`. Do not commit that file.
- Ollama's API needs no real key (`ollama` is used as a dummy token for `/v1` and Claude Code).
- `tools.profile: "full"` in OpenClaw means the agent can modify files and run commands — work in dedicated
  git-initialized project folders and review its changes.
- Auto-start is implemented with Startup-folder `.vbs` launchers (no admin, no scheduled tasks):
  `OllamaLocalLLM.vbs` (Ollama) and `OpenClaw Gateway.vbs` (gateway).

## Documentation

- **[Setup & configuration reference](docs/SETUP.md)** — every path, env var, config file, endpoint, troubleshooting step, and measured result.
- **[OpenClaw developer guide](docs/OPENCLAW-GUIDE.md)** — daily commands, local-model flags, 6-block prompt template, 10 prompting rules, 6 app-building example prompts, development loop.

## License

[MIT](LICENSE)
