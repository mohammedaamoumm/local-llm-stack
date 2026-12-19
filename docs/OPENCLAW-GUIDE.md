# Using OpenClaw as your local developer agent (100% free / offline)

This guide assumes `scripts/setup-local-llm.ps1` (or the manual steps in [SETUP.md](SETUP.md)) has been run.

## What is installed

| Component | Where |
|---|---|
| OpenClaw CLI 2026.12.15 | global npm (`%APPDATA%\npm\openclaw.ps1`) |
| OpenClaw config | `%USERPROFILE%\.openclaw\openclaw.json` |
| OpenClaw workspace | `%USERPROFILE%\.openclaw\workspace` |
| Gateway (local only) | `http://127.0.0.1:18789` (token auth, loopback) |
| Auto-start (gateway) | Startup folder item `OpenClaw Gateway.vbs` (+ `%USERPROFILE%\.openclaw\gateway.cmd`) |
| Ollama server | `http://127.0.0.1:11434` (auto-start via `OllamaLocalLLM.vbs`) |
| Models (Ollama) | `glm-4.7-flash` (30B-A3B power coder), `qwen3.5:9b` (main), `qwen3.5:4b` (fast), `qwen2.5-coder:1.5b` (autocomplete) |

OpenClaw talks to Ollama's native API (`/api/chat`), not `/v1`. The config uses
`models.providers.ollama.baseUrl = http://127.0.0.1:11434` and provider `ollama`.

> **Gateway token:** generated during onboarding and stored in `openclaw.json` under `gateway.auth.token`.
> To read it in an interactive PowerShell terminal, run `openclaw gateway auth-token --show`.
> Never commit it to git. The web UI asks for it the first time you open `http://127.0.0.1:18789/`.

## Daily commands (PowerShell)

```powershell
openclaw gateway status          # is the Gateway running?
openclaw gateway start           # start it (or it auto-starts at login)
openclaw gateway restart         # after changing config / models
openclaw dashboard               # opens the web UI: http://127.0.0.1:18789/
openclaw tui                     # terminal chat UI
openclaw models list --provider ollama
openclaw models set ollama/glm-4.7-flash          # make GLM the default
openclaw models fallbacks add ollama/qwen3.5:9b   # fallback if GLM fails
```

One-shot developer turn (through the Gateway):

```powershell
openclaw agent --agent main --message "Reply with exactly: OK"
openclaw agent --agent main --model ollama/qwen3.5:4b --message "..."
```

Headless coding run in a project folder (recommended for scripts/CI; no Gateway needed):

```powershell
openclaw agent exec --cwd C:\dev\myapp --model ollama/glm-4.7-flash --local-model-lean --thinking off "Read the repo and add a /health endpoint with a test"
openclaw agent exec --cwd C:\dev\myapp --message-file task.md
```

Useful flags for local models:

- `--local-model-lean` — smaller tool surface = shorter prompt, faster and more reliable on local models.
- `--thinking off` — skip reasoning tokens for simple tasks; use `--thinking medium`/`high` for hard problems.
- `--timeout 1800` — timeout in seconds.
- `--json` — machine-readable output.

Inside any chat (dashboard/TUI) you can switch model for the session with `/model ollama/glm-4.7-flash`
or check with `/model status`. `/think off` makes replies faster; `/think high` gives deeper reasoning.

### What to expect (measured on the reference machine)

Reference machine: Xeon E-2186M (6c/12t), 32 GB RAM, NVIDIA Quadro P1000 4 GB, SSD, Windows 11.

- `openclaw infer model run --gateway --model ollama/glm-4.7-flash --prompt "Reply with exactly: GLM_OK"`
  → `GLM_OK` in **116 s** cold (includes loading the 19 GB model).
- Full agent turn
  `openclaw agent exec --cwd ... --model ollama/glm-4.7-flash --local-model-lean --thinking off`
  asked to write `fizz.py` and run it → correct file + correct run output in **674 s (~11 min)** across
  6 model calls (~9.5K-token prompt each, first prefill ~4 min, then ~8 tok/s generation,
  GPU 12% / CPU 88%). See [`examples/fizz.py`](../examples/fizz.py).
- Web UI test: the dashboard chat (`http://127.0.0.1:18789/chat/main`) connected with the gateway token
  and sent `OPENCLAW_OK` to `glm-4.7-flash` — see [`docs/screenshots/openclaw-chat-test.png`](screenshots/openclaw-chat-test.png).
  The first prompt waits while the model loads and the prompt is evaluated.

It works, it is just slow — batch your instructions into one clear task instead of many tiny chat turns.

## Model roles

| Model | Size | Use it for | Speed on reference machine |
|---|---|---|---|
| `ollama/glm-4.7-flash` | 19 GB (30B MoE, 64 experts, ~4 active) | **main developer brain**: multi-file features, bug fixing, refactors, agentic tool loops | ~8 tok/s gen, ~43 tok/s prompt prefill; cold load 40–75 s — best quality |
| `ollama/qwen3.5:9b` | 6.6 GB dense, vision+tools | general chat, code Q&A, small edits, GLM fallback | ~4 tok/s gen, ~60–85 tok/s prefill |
| `ollama/qwen3.5:4b` | 3.3 GB, vision+tools | quick questions, small prompts, drafting, fast iteration | ~7–8 tok/s gen |
| `ollama/qwen2.5-coder:1.5b` | 1 GB | autocomplete, tiny snippets, commit messages | fast |

Practical rule: **plan/architecture + hard code with GLM; quick edits and questions with 4B/9B**.

Cold start of a coding agent turn processes thousands of prompt tokens on CPU, so expect the first
answer to take a few minutes (e.g. 5–10K prompt tokens ≈ 2–4 min at ~43 tok/s). Subsequent turns in
the same session are faster (prompt cache). The first request after idle also reloads the 19 GB
model from disk (40–75 s), so keep the session going once you start.
OpenClaw caps local context at 32K (`contextTokens: 32768`) and sends `num_ctx` to Ollama — keep tasks
focused so you don't overflow it.

## How to write prompts for a coding agent

A good prompt has 6 blocks. Copy this template and fill the brackets:

```text
CONTEXT
- Project: <name> at <C:\dev\project>; stack: <language/framework/versions>
- Relevant files: <src/api.py, tests/test_api.py, ...>

GOAL
- <one concrete outcome, e.g. "Add user registration endpoint POST /register with email+password validation">

CONSTRAINTS
- No new dependencies unless you ask first. Keep public APIs stable.
- Follow the existing code style. Do not touch unrelated files.

ACCEPTANCE CRITERIA
- <e.g. "pytest passes, returns 201 on success, 409 on duplicate email, 422 on bad email">
- Run the tests yourself and paste the output.

PROCESS
1. Read the relevant files first and summarize your plan in 5 lines.
2. Wait for my OK. (or: proceed if trivial)
3. Make the edits, then run the tests and show results.

OUTPUT
- List changed files, the exact commands you ran, and anything you could not verify.
```

### Prompting rules that matter

1. **One task per prompt.** "Add login" yes; "rewrite my backend" no. Small tasks fit the 32K context and are easy to verify.
2. **Give file paths** (`read src/auth.py first`) instead of letting the model grep the whole disk. Less prompt = faster prefill.
3. **Define "done" as a checkable command** (`npm test`, `pytest -q`, `dotnet build`). Agents work much better when they can verify.
4. **Ask for a plan first** on anything non-trivial. Correct the plan in one line, then say "go".
5. **Point to an example** (`follow the pattern in routes/users.py`).
6. **For bugs: give the error + reproduction steps**, not just "it's broken".
7. **Let it read before writing**: "Before editing, read the 3 files you'll change and confirm you understand the data flow."
8. **Keep the session short and focused**; start a new session for a new feature. Long chat = slow context.
9. **Ask for diffs/commits**: "commit each logical change with a clear message" (init git first — it's your undo button).
10. **Review everything.** Local models can hallucinate APIs. You are the senior engineer.

## Example prompts for building new applications

### 1) Start a new app from an empty folder

```powershell
mkdir C:\dev\todo-api; cd C:\dev\todo-api; git init
openclaw agent exec --cwd C:\dev\todo-api --model ollama/glm-4.7-flash "Create a FastAPI + SQLite todo API from scratch: CRUD endpoints at /todos (title, done, created_at), SQLAlchemy models, Pydantic schemas, and pytest tests using TestClient. Add requirements.txt and a README with run instructions. Create a venv, install deps, run pytest and fix failures until green. First show me the plan, then implement it completely."
```

### 2) Add a feature to an existing project

```text
Read README.md and the files under src/. Goal: add CSV export for the invoices list (GET /invoices/export.csv).
Constraints: reuse existing auth and query helpers; no new deps; keep the endpoint under the same router.
Acceptance: new test in tests/test_invoices.py covers 200 + correct columns; existing tests still pass.
Show a short plan first, then implement and run the test suite.
```

### 3) Fix a failing test

```text
Run `npm test` and fix the failing test(s). Do not delete or weaken tests. Explain the root cause in 3 lines before changing code. After the fix, run the full suite and paste the summary.
```

### 4) Explore / understand a codebase

```text
Analyze this repository and produce: (1) architecture in 10 bullets, (2) entry points and how a request flows,
(3) top 5 risky areas, (4) where I should add a new background job. Read-only; do not modify files.
```

### 5) Refactor safely

```text
Refactor src/utils.py: split into io.py and validation.py, update imports, keep public functions unchanged.
Run the test suite before and after; both must pass. Commit after it passes.
```

### 6) Write tests

```text
Add pytest tests for src/pricing.py to reach 90% line coverage of that module. Cover edge cases: empty cart, negative price, discount > 100%. Run coverage and show the report.
```

## A good loop to develop anything

1. **Idea → spec** (you, 5 lines): goal, stack, endpoints/screens, acceptance.
2. **Plan**: ask GLM for a step-by-step plan + file list. Approve or adjust.
3. **Scaffold**: "implement step 1 and 2 only, run the app/tests".
4. **Iterate**: one feature per turn, run tests each time, `git commit` after each green step.
5. **Review**: read the diff yourself; ask the model to explain risky parts.
6. **Next session**: start fresh with a status summary ("we finished X, next is Y").

## Safety & practical notes

- OpenClaw's tool profile is `full` (it can read/write files, run commands, browse). Work in a dedicated
  project folder (`C:\dev\...`), keep git initialized, and don't point it at sensitive folders.
- Everything runs locally: Ollama `127.0.0.1:11434`, Gateway `127.0.0.1:18789`. No cloud keys are configured.
- The Gateway is bound to loopback and protected by a local token; do not expose port 18789 on the network.
- Any previous Claude Code settings are backed up as `%USERPROFILE%\.claude\settings.json.backup-before-ollama`.
- OpenClaw prints a Node.js security warning on older patch levels; use Node 24.22.1+ or 26.12.1+ to avoid it.
- Logs: `%USERPROFILE%\.openclaw\tmp\openclaw\`. Diagnostics: `openclaw doctor` / `openclaw triage`.
