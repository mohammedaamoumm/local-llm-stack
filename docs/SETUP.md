# Local LLM Stack — Complete Setup Reference

> A **free, offline, local** AI coding environment for Windows: Ollama + quantized open models +
> Claude Code + OpenClaw as a local developer agent. No cloud API keys, no subscriptions, no admin rights.

Everything in this guide is reproducible with [`scripts/setup-local-llm.ps1`](../scripts/setup-local-llm.ps1),
and this document is the detailed reference for doing it manually or understanding every piece.

## 1. Architecture

```mermaid
flowchart LR
    subgraph Apps["Local apps (no cloud)"]
        CC["Claude Code CLI"]
        OC["OpenClaw<br/>Web UI :18789 / TUI / CLI"]
        PY["Python scripts<br/>llm.py, bench.py"]
        PS["llama.ps1<br/>PowerShell control"]
    end

    subgraph Server["Ollama 0.40.24 — 127.0.0.1:11434"]
        API["Native /api/chat<br/>OpenAI /v1<br/>Anthropic /v1/messages"]
        M["Models on disk<br/>%USERPROFILE%\\.ollama\\models"]
        API --> M
    end

    subgraph Models["Local models"]
        GLM["glm-4.7-flash — 19 GB<br/>power coder / agents"]
        Q9["qwen3.5:9b — 6.6 GB<br/>main daily driver"]
        Q4["qwen3.5:4b — 3.3 GB<br/>fast chat"]
        QC["qwen2.5-coder:1.5b — 1 GB<br/>autocomplete"]
    end

    CC -->|"Anthropic-compatible /v1/messages"| API
    OC -->|"Ollama native /api/chat"| API
    PY -->|"OpenAI-compatible /v1"| API
    PS -->|"start / stop / status"| Server
    M --> GLM & Q9 & Q4 & QC
```

Ports:

| Service | Address | Auth | Purpose |
|---|---|---|---|
| Ollama | `http://127.0.0.1:11434` | Local only (any dummy key for `/v1`) | Model server (native, OpenAI-compatible, Anthropic-compatible APIs) |
| OpenClaw Gateway | `http://127.0.0.1:18789` (WS) | Local token (`gateway.auth.token`) | Web UI, sessions, agent runtime |

## 2. Reference environment

Tested on (2026-12-19):

- **OS:** Windows 11 x64, PowerShell 5.1 / 7
- **CPU:** Intel Xeon E-2186M, 6 cores / 12 threads
- **RAM:** 32 GB DDR4
- **GPU:** NVIDIA Quadro P1000, 4 GB VRAM, CUDA 12.8
- **Disk:** models/tooling on the system drive (`C:`), ~31 GB for the 4 models
- **Software:** Ollama `0.40.24`, Node.js `26.5.0`, OpenClaw `2026.12.15`, Claude Code CLI, Python 3

The setup is portable: user paths are resolved from `%USERPROFILE%` (`$env:USERPROFILE`).
You do **not** need a GPU — Ollama falls back to CPU — but expect lower speed on CPU-only machines.
For GLM (19 GB), 32 GB RAM is comfortable; 16 GB works but leaves little headroom for other apps.
With a 4 GB GPU only a handful of layers fit in VRAM, hence the CPU/GPU split.

## 3. What gets installed and where

| Component | Location |
|---|---|
| Ollama binary + libs (zip, no admin) | `%USERPROFILE%\ollama-bin\ollama.exe` (+ `lib\`) |
| Models | `%USERPROFILE%\.ollama\models` |
| Installed control scripts & docs | `%USERPROFILE%\local-llm\` (copied by the setup script) |
| Ollama log | `%LOCALAPPDATA%\ollama-serve.log` |
| Ollama auto-start | Startup folder `OllamaLocalLLM.vbs` → `%USERPROFILE%\local-llm\start-ollama.ps1` |
| Claude Code settings | `%USERPROFILE%\.claude\settings.json` (backup: `.backup-before-ollama`) |
| OpenClaw CLI | global npm (`%APPDATA%\npm\openclaw.ps1`, resolved from `PATH`) |
| OpenClaw config | `%USERPROFILE%\.openclaw\openclaw.json` |
| OpenClaw gateway launcher + auto-start | `%USERPROFILE%\.openclaw\gateway.cmd` + Startup folder `OpenClaw Gateway.vbs` |

## 4. Quick install

Requirements:

- Windows 10/11 x64, PowerShell 5.1+
- Internet access for the initial download
- Optional: **Node.js 24+** (for OpenClaw), **Python 3.10+** (for the helper scripts), **Claude Code CLI** (for Claude Code)
- ~31 GB free disk space for all 4 models (or use `-SkipModels` and pull only what you need)

```powershell
git clone https://github.com/<your-user>/local-llm-stack.git
cd local-llm-stack

powershell -ExecutionPolicy Bypass -File scripts\setup-local-llm.ps1
```

Options:

```powershell
# Skip ~31 GB of model downloads (pull models later with llama.ps1 pull <model>)
powershell -ExecutionPolicy Bypass -File scripts\setup-local-llm.ps1 -SkipModels

# Do not touch Claude Code or OpenClaw
powershell -ExecutionPolicy Bypass -File scripts\setup-local-llm.ps1 -SkipClaude -SkipOpenClaw

# Pin a different Ollama release or install directory
powershell -ExecutionPolicy Bypass -File scripts\setup-local-llm.ps1 -OllamaVersion v0.40.24 -InstallDir "$env:USERPROFILE\local-llm"
```

The script performs 7 steps (each is detailed below):

1. Downloads and extracts the Ollama Windows zip into `%USERPROFILE%\ollama-bin`.
2. Sets user environment variables (models path, 64K context, flash attention, Q8 KV cache).
3. Copies the control scripts/docs to `%USERPROFILE%\local-llm` and writes the Startup `.vbs`.
4. Starts Ollama on `127.0.0.1:11434`.
5. Pulls the 4 models.
6. Merges the local endpoint into `%USERPROFILE%\.claude\settings.json` (keeping a backup) and approves the dummy `ollama` key if Python is available.
7. Installs OpenClaw, runs non-interactive onboarding against Ollama, merges the model catalog + default model (`ollama/glm-4.7-flash`, fallback `ollama/qwen3.5:9b`), and installs/starts the local Gateway.

The script is safe to re-run: existing files/models are kept, and the Claude backup is only created once.

## 5. Daily control: `llama.ps1`

The repo keeps the script at `scripts\llama.ps1`; setup copies it to `%USERPROFILE%\local-llm\llama.ps1`.
It resolves everything from `%USERPROFILE%` and the folder containing the script, so either location works.

```powershell
# See everything at a glance: Ollama, loaded/installed models, gateway, disk
& "$env:USERPROFILE\local-llm\llama.ps1" status

# Start / stop / restart Ollama on 127.0.0.1:11434
& "$env:USERPROFILE\local-llm\llama.ps1" start
& "$env:USERPROFILE\local-llm\llama.ps1" stop
& "$env:USERPROFILE\local-llm\llama.ps1" restart

# One-line health check: replies LOCAL_OK and prints speed
& "$env:USERPROFILE\local-llm\llama.ps1" test fast

# Terminal chat (model defaults to qwen3.5:4b)
& "$env:USERPROFILE\local-llm\llama.ps1" chat fast "Explain Python decorators in 5 lines"
& "$env:USERPROFILE\local-llm\llama.ps1" chat power "Write a FastAPI hello world"
```

| Command | Effect |
|---|---|
| `status` | Ollama status/version/PID, loaded models, installed models, OpenClaw gateway, disk free |
| `start` / `stop` / `restart` | Start/stop/restart Ollama (`stop` also kills its child `llama-server`) |
| `models` / `ps` | `ollama list` / `ollama ps` |
| `pull <model>` | Download a model |
| `chat [model] [prompt]` | Terminal chat (interactive if no prompt). Default `qwen3.5:4b` |
| `ask <model> <prompt>` | One-shot answer then exit |
| `test [model]` | Sends "Reply with exactly: LOCAL_OK" and prints timing stats (default `qwen3.5:4b`) |
| `claude [args]` | Launch Claude Code (already pointed at Ollama) |
| `openclaw [args]` | Run the OpenClaw CLI |
| `help` | Help |

Model aliases for `chat` / `ask` / `test` / `pull`: `autocomplete` = `qwen2.5-coder:1.5b`,
`fast` = `qwen3.5:4b`, `main` = `qwen3.5:9b`, `power` = `glm-4.7-flash`.

Optional alias (add once in your PowerShell `$PROFILE`):

```powershell
Add-Content $PROFILE "Set-Alias llama '$(Join-Path $env:USERPROFILE 'local-llm\llama.ps1')'"
# Then: llama status | llama start | llama chat power "..."
```

If script execution is blocked by policy, run `powershell -ExecutionPolicy Bypass -File <script>`.

## 6. Manual configuration reference

The setup script automates all of this; use this section to understand or reproduce it by hand.

### 6.1 Ollama (zip release, no admin)

```powershell
$ver = 'v0.40.24'
$zip = Join-Path $env:TEMP 'ollama-windows-amd64.zip'
Invoke-WebRequest "https://github.com/ollama/ollama/releases/download/$ver/ollama-windows-amd64.zip" -OutFile $zip
New-Item -ItemType Directory -Force (Join-Path $env:USERPROFILE 'ollama-bin') | Out-Null
Expand-Archive $zip (Join-Path $env:USERPROFILE 'ollama-bin') -Force
& (Join-Path $env:USERPROFILE 'ollama-bin\ollama.exe') --version
```

The zip contains `ollama.exe` and `lib\` (including CUDA/CPU backends). No installer, no service, no admin.

### 6.2 User environment variables

Set at **User** scope (persistent, no admin) and also applied inside `start-ollama.ps1` / `llama.ps1`:

| Variable | Value | Why |
|---|---|---|
| `OLLAMA_MODELS` | `%USERPROFILE%\.ollama\models` | Keep models on the system drive / user profile |
| `OLLAMA_CONTEXT_LENGTH` | `65536` | Claude Code sends ~23K-token prompts; 16K context fails, 64K works |
| `OLLAMA_FLASH_ATTENTION` | `1` | Flash attention: less KV memory / faster |
| `OLLAMA_KV_CACHE_TYPE` | `q8_0` | Quantized KV cache: lowers RAM/VRAM usage |
| `Path` (User) | `...;%USERPROFILE%\ollama-bin` | `ollama` available in the CLI |

```powershell
[Environment]::SetEnvironmentVariable('OLLAMA_MODELS', "$env:USERPROFILE\.ollama\models", 'User')
[Environment]::SetEnvironmentVariable('OLLAMA_CONTEXT_LENGTH', '65536', 'User')
[Environment]::SetEnvironmentVariable('OLLAMA_FLASH_ATTENTION', '1', 'User')
[Environment]::SetEnvironmentVariable('OLLAMA_KV_CACHE_TYPE', 'q8_0', 'User')
$p = [Environment]::GetEnvironmentVariable('Path', 'User')
$bin = Join-Path $env:USERPROFILE 'ollama-bin'
if (($p -split ';') -notcontains $bin) {
  [Environment]::SetEnvironmentVariable('Path', ($p.TrimEnd(';') + ';' + $bin), 'User')
}
```

### 6.3 Server launcher — `start-ollama.ps1`

[`scripts/start-ollama.ps1`](../scripts/start-ollama.ps1) sets the env vars and runs `ollama serve`:

```powershell
param([int]$ContextLength = 65536)

$OllamaDir = if ($env:OLLAMA_BIN) { $env:OLLAMA_BIN } else { Join-Path $env:USERPROFILE 'ollama-bin' }
$OllamaExe = Join-Path $OllamaDir 'ollama.exe'

$env:OLLAMA_MODELS          = Join-Path $env:USERPROFILE '.ollama\models'
$env:OLLAMA_CONTEXT_LENGTH  = "$ContextLength"
$env:OLLAMA_FLASH_ATTENTION = '1'
$env:OLLAMA_KV_CACHE_TYPE   = 'q8_0'
$env:OLLAMA_HOST            = '127.0.0.1:11434'

$log = Join-Path $env:LOCALAPPDATA 'ollama-serve.log'
Set-Location $OllamaDir
& $OllamaExe serve *>> $log
```

Server log: `%LOCALAPPDATA%\ollama-serve.log`.

### 6.4 Auto-start at login

The setup script writes `OllamaLocalLLM.vbs` into your Startup folder
(`[Environment]::GetFolderPath('Startup')`) with your real script path:

```vbscript
Set WshShell = CreateObject("WScript.Shell")
WshShell.Run "powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File ""C:\Users\<you>\local-llm\start-ollama.ps1""", 0, False
```

No scheduled task is needed (and `schtasks` may be denied without admin); the Startup folder is enough.
OpenClaw's Gateway registers its own Startup-folder item when you run `openclaw gateway install`.

### 6.5 Models

```powershell
$o = Join-Path $env:USERPROFILE 'ollama-bin\ollama.exe'
& $o pull qwen2.5-coder:1.5b   # ~1 GB   autocomplete / tiny snippets
& $o pull qwen3.5:4b           # ~3.3 GB fast chat, vision + tools + thinking
& $o pull qwen3.5:9b           # ~6.6 GB main driver, vision + tools + thinking
& $o pull glm-4.7-flash        # ~19 GB  30B MoE (64 experts, ~4 active) power coder
```

| Model | Size | Role | Measured on reference machine |
|---|---|---|---|
| `qwen2.5-coder:1.5b` | ~1 GB | Autocomplete, tiny snippets | fast |
| `qwen3.5:4b` | 3.3 GB | Fast chat, small edits, drafting | ~7–8 tok/s generation |
| `qwen3.5:9b` | 6.6 GB | Main daily driver: code, tools, vision | ~4 tok/s generation, ~60–85 tok/s prefill |
| `glm-4.7-flash` | 19 GB | Power coder, agents, multi-file tasks | ~8 tok/s generation, ~35–55 tok/s prefill, cold load 40–75 s |

Notes:

- Ollama downloads in parallel chunks into preallocated `-partial` blobs; size/time can look stalled while data keeps arriving.
- Check the CPU/GPU split with `ollama ps` (e.g. on a 4 GB GPU only a few layers fit in VRAM).
- `glm-4.7-flash` on CPU+RAM takes minutes per full agent turn; the prompt is ~9–10K tokens.

### 6.6 API endpoints

| API | URL | Notes |
|---|---|---|
| Ollama native | `http://127.0.0.1:11434/api/chat`, `/api/tags`, `/api/show`, `/api/ps`, `/api/pull` | Used by OpenClaw and `bench.py` |
| OpenAI-compatible | `http://127.0.0.1:11434/v1` | `api_key="ollama"` (any dummy value works); used by `llm.py` / any OpenAI SDK |
| Anthropic-compatible | `http://127.0.0.1:11434/v1/messages` | Used by Claude Code; supports text, thinking, and `tool_use` |

### 6.7 Claude Code wired to Ollama

Target file: `%USERPROFILE%\.claude\settings.json` (example: [`config/claude-settings.example.json`](../config/claude-settings.example.json)).

```json
{
  "autoUpdatesChannel": "latest",
  "theme": "light",
  "env": {
    "ANTHROPIC_BASE_URL": "http://127.0.0.1:11434",
    "ANTHROPIC_AUTH_TOKEN": "ollama",
    "ANTHROPIC_MODEL": "qwen3.5:9b",
    "ANTHROPIC_DEFAULT_OPUS_MODEL": "glm-4.7-flash",
    "ANTHROPIC_DEFAULT_SONNET_MODEL": "qwen3.5:9b",
    "ANTHROPIC_DEFAULT_HAIKU_MODEL": "qwen3.5:4b",
    "ANTHROPIC_SMALL_FAST_MODEL": "qwen3.5:4b",
    "CLAUDE_CODE_MAX_OUTPUT_TOKENS": "8192",
    "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1",
    "CLAUDE_CODE_MAX_CONTEXT_TOKENS": "65536",
    "API_TIMEOUT_MS": "600000"
  }
}
```

- The setup script keeps a backup of any previous settings as `settings.json.backup-before-ollama`.
- `ANTHROPIC_AUTH_TOKEN=ollama` is a local dummy token, not a paid API key.
- In `%USERPROFILE%\.claude.json`, the dummy key `ollama` is listed in `customApiKeyResponses.approved`
  so Claude Code does not ask for a login.
- Model mapping: main/Sonnet → `qwen3.5:9b`, Opus → `glm-4.7-flash`, Haiku/fast → `qwen3.5:4b`.
- Run: `claude` (or `llama.ps1 claude`); for snappier replies: `claude --model qwen3.5:4b`.
- A cold Claude Code session pre-fills ~23K prompt tokens (~4–6 min on the reference machine), then ~4 tok/s
  for 9B. `[claude-code:unrecognized_model]` warnings are harmless.
- Verified end-to-end: `claude -p "Reply with exactly: LOCAL_OK"` → `LOCAL_OK`.

### 6.8 OpenClaw wired to Ollama

Install (Node.js 24+ recommended; Node 26.5.0 works but prints a security-patch warning):

```powershell
npm install -g openclaw --no-fund --no-audit
openclaw --version        # 2026.12.15
```

Non-interactive onboarding:

```powershell
openclaw onboard --non-interactive --accept-risk --skip-health `
  --auth-choice ollama --custom-base-url "http://127.0.0.1:11434" --custom-model-id "qwen3.5:9b"
```

Then the setup script merges the local model catalog and default model into
`%USERPROFILE%\.openclaw\openclaw.json`. A sanitized full example lives in
[`config/openclaw.example.json`](../config/openclaw.example.json). Key parts:

- `gateway`: `mode: "local"`, `port: 18789`, `bind: "loopback"`, `auth.mode: "token"`, `tailscale.mode: "off"`.
  The real token is generated by OpenClaw onboarding and stored in `gateway.auth.token`.
  **Never commit the real `openclaw.json`** — this repo only ships a placeholder.
- `tools.profile: "full"` — the agent can read/write files and run commands. Work in a dedicated
  project folder (`C:\dev\...`), initialized with git.
- `models.providers.ollama`: `baseUrl http://127.0.0.1:11434`, `api "ollama"`, `apiKey "ollama-local"`.
- Model catalog:
  - `glm-4.7-flash` — `contextWindow: 202752`, `contextTokens: 32768`, `maxTokens: 16384`, reasoning + tools
  - `qwen3.5:9b` — `contextWindow: 262144`, `contextTokens: 32768`, `maxTokens: 16384`, reasoning + tools + image
  - `qwen3.5:4b` — `contextWindow: 262144`, `contextTokens: 32768`, `maxTokens: 16384`, reasoning + tools + image
  - `qwen2.5-coder:1.5b` — `contextWindow: 32768`, `contextTokens: 32768`, `maxTokens: 16384`, tools, no reasoning
- `agents.defaults.model`: `primary: "ollama/glm-4.7-flash"`, `fallbacks: ["ollama/qwen3.5:9b"]`.

Gateway lifecycle (auto-starts at login via Startup-folder item):

```powershell
openclaw gateway install     # registers the Startup-folder item + ~/.openclaw/gateway.cmd
openclaw gateway start       # start now
openclaw gateway status      # should report Runtime: running
openclaw gateway restart     # after config/model changes
```

- Web UI: `openclaw dashboard` or `http://127.0.0.1:18789/`. On first open, paste the gateway token:
  run `openclaw gateway auth-token --show` in an interactive terminal, or read `gateway.auth.token`
  from `%USERPROFILE%\.openclaw\openclaw.json`.
- CLI/TUI: `openclaw tui`; agent: `openclaw agent exec ...` (see [OPENCLAW-GUIDE.md](OPENCLAW-GUIDE.md)).
- Verify the models: `openclaw models list --provider ollama`
  (`glm-4.7-flash` default, `qwen3.5:9b` fallback #1, plus 4b and 1.5b).

## 7. Python helpers

```powershell
pip install -r python\requirements.txt
python python\llm.py qwen3.5:4b "Explain Python decorators in 5 lines"
python python\bench.py
```

```python
# from the python/ folder (or copy llm.py next to your script)
from llm import chat, AUTOCOMPLETE, FAST, MAIN, POWER
print(chat("Explain Python decorators in 5 lines", model=FAST))
```

Any OpenAI-compatible client can target `http://127.0.0.1:11434/v1` with `api_key="ollama"`:

```python
from openai import OpenAI
client = OpenAI(base_url="http://127.0.0.1:11434/v1", api_key="ollama")
```

`bench.py` measures generation/prefill speeds and VRAM split for every installed model via `/api/chat` and `/api/ps`.

## 8. Verification and measured results

| Check | Result on reference machine |
|---|---|
| `llama.ps1 test fast` | `LOCAL_OK` (qwen3.5:4b), ~40 s including cold model load |
| Ollama API | `/api/version` → `0.40.24`; all 4 models in `/api/tags` |
| Claude Code local | `claude -p "Reply with exactly: LOCAL_OK"` → `LOCAL_OK` |
| OpenClaw gateway model call (GLM, cold) | `GLM_OK` in 116 s |
| OpenClaw headless agent (GLM, `--local-model-lean --thinking off`) | Wrote and ran `fizz.py` correctly in 674 s (~11 min, 6 model calls, ~9.5K-token prompts, prefill 35–76 tok/s, gen ~8 tok/s) |
| OpenClaw web UI | Connected to gateway, sent `OPENCLAW_OK` to `glm-4.7-flash` — [screenshot](screenshots/openclaw-chat-test.png) |

Expect the first request after idle to be slow (model load from disk), and agent turns to take minutes on CPU.
Keep one session going once loaded; batch instructions into one clear prompt.

## 9. Troubleshooting

| Problem | Fix |
|---|---|
| Ollama does not answer | `llama.ps1 status`, then `llama.ps1 start`; read `%LOCALAPPDATA%\ollama-serve.log` |
| Port 11434 stuck / old server | `llama.ps1 stop` (or `restart`) |
| Claude Code: "prompt longer than the context length" | Ensure `OLLAMA_CONTEXT_LENGTH=65536` and `CLAUDE_CODE_MAX_CONTEXT_TOKENS=65536`, then restart Ollama |
| Models saved on the wrong drive | Set `OLLAMA_MODELS=%USERPROFILE%\.ollama\models` and restart Ollama |
| OpenClaw gateway stopped | `openclaw gateway start` or `openclaw gateway restart`; check `openclaw gateway status` |
| Web UI asks for token | `openclaw gateway auth-token --show` (interactive terminal), paste in **Gateway secret** |
| First reply is very slow | Normal: cold model load (40–75 s for GLM) + prompt evaluation; watch `llama.ps1 status` / `ollama ps` |
| OpenClaw warns about Node.js security patch | Use Node 24.22.1+ or 26.12.1+ (harmless locally, but upgrade when convenient) |
| Scripts blocked by execution policy | `powershell -ExecutionPolicy Bypass -File <script>` |
| `openclaw` / `claude` not found | Open a new terminal (PATH refresh) or run via `llama.ps1 openclaw ...` / `llama.ps1 claude` |

## 10. Security and privacy notes

- Everything binds to **loopback only** (`127.0.0.1`). No ports are exposed to the network and no cloud
  API keys are used. The Gateway requires a local token generated at onboarding.
- Do not commit `%USERPROFILE%\.openclaw\openclaw.json`, `%USERPROFILE%\.claude\settings.json.backup-*`,
  logs, or `.env` files — they can contain machine-specific paths or tokens. This repo's `.gitignore`
  ignores local state; config examples use placeholders.
- OpenClaw's `tools.profile: "full"` lets the agent edit files and execute commands. Use dedicated project
  folders, keep git initialized, and review changes before committing.
- Model outputs can be wrong (especially small local models); review code and commands before running them.

## 11. Disk hygiene (optional)

The models need ~31 GB and Ollama/pip/npm/Gradle/browser caches can grow to tens of GB. Safe wins:

- Clean regenerable caches only: `%TEMP%`, package-manager caches (`pip cache purge`, `npm cache clean --force`,
  `gradle --stop` + `%USERPROFILE%\.gradle\caches`), browser/IDE caches, crash dumps.
- Do not delete user projects, `.ollama\models`, or documents.
- Unused optional software (old Android NDK versions, unused emulator images, Docker images) should be removed
  intentionally via their own managers, not blindly.
- `C:\Windows.old` (previous Windows install) requires admin: Settings → System → Storage → Temporary files
  → "Previous Windows installation(s)".
- Windows keeps the pagefile dynamic: it can grow while large models are loaded and shrinks after unload.

## 12. Manual reproduction checklist

1. Ollama zip → `%USERPROFILE%\ollama-bin`.
2. Set user env vars (`OLLAMA_MODELS`, `OLLAMA_CONTEXT_LENGTH=65536`, `OLLAMA_FLASH_ATTENTION=1`, `OLLAMA_KV_CACHE_TYPE=q8_0`, PATH).
3. Install `start-ollama.ps1`, `llama.ps1`, `llm.py` in `%USERPROFILE%\local-llm`; create Startup `OllamaLocalLLM.vbs`.
4. Start Ollama; verify `http://127.0.0.1:11434/api/version`.
5. Pull the 4 models; verify `ollama list`.
6. Write Claude Code `settings.json` (example in `config/`); back up the old one; approve dummy `ollama` key.
7. Install OpenClaw, onboard with Ollama provider, merge the 4-model catalog and GLM default + 9b fallback,
   `openclaw gateway install` + `start`; verify `openclaw models list --provider ollama` and `openclaw gateway status`.
8. Verify: `llama.ps1 status`, `llama.ps1 test fast` → `LOCAL_OK`, open the dashboard, paste gateway token,
   send a short prompt.
9. For prompting and app-building workflows, read [OPENCLAW-GUIDE.md](OPENCLAW-GUIDE.md).
