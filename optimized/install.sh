#!/usr/bin/env bash
# One-click local LLM setup (Linux/macOS): detect hardware -> install Ollama if
# missing -> start optimized server -> pull tier models -> preload -> smoke test.
# Usage: ./install.sh [--dry-run] [--fast-only] [--no-autostart] [--bench]
set -euo pipefail
cd "$(dirname "$0")"
DRY=0; FAST_ONLY=0; AUTOSTART=1; BENCH=0
for a in "$@"; do case "$a" in
  --dry-run) DRY=1;; --fast-only) FAST_ONLY=1;;
  --no-autostart) AUTOSTART=0;; --bench) BENCH=1;;
  *) echo "Unknown option: $a"; exit 2;; esac; done
say(){ printf '\n==> %s\n' "$*"; }
run(){ if [ "$DRY" = 1 ]; then echo "[dry-run] $*"; else "$@"; fi; }

PY=$(command -v python3 || command -v python || true)
[ -n "$PY" ] || { echo "Python 3 required: https://www.python.org/downloads/"; exit 1; }

say "1/6 Detecting hardware"
"$PY" detect_hardware.py > config.json
cat config.json
eval "$("$PY" - <<'PY'
import json; c=json.load(open("config.json"))
print(f"TIER={c['tier']}")
print(f"MAIN={c['models']['main']}"); print(f"FAST={c['models']['fast']}")
print(f"AUTO={c['models']['autocomplete']}")
for k,v in c['env'].items(): print(f"export {k}={v}")
print(f"export OLLAMA_MAX_QUEUE=32"); print(f"export OLLAMA_LOAD_TIMEOUT=10m")
PY
)"
echo "Tier: $TIER | main=$MAIN fast=$FAST autocomplete=$AUTO"

say "2/6 Installing Ollama (if missing)"
OLLAMA="${OLLAMA_BIN:-ollama}"
if command -v "$OLLAMA" >/dev/null; then "$OLLAMA" --version || true
elif [ "$(uname)" = "Darwin" ] && command -v brew >/dev/null; then run brew install ollama
else run sh -c 'curl -fsSL https://ollama.com/install.sh | sh'; fi

say "3/6 Starting optimized server (flash-attn, q8_0 KV, keep-alive 30m)"
if curl -fsS http://127.0.0.1:11434/api/version >/dev/null 2>&1; then
  echo "Ollama already running (restart it via start-ollama-optimized.sh to apply env)"
elif [ "$DRY" = 1 ]; then echo "[dry-run] nohup ./start-ollama-optimized.sh > ollama.log 2>&1 &"
else nohup ./start-ollama-optimized.sh > ollama.log 2>&1 &
  for i in $(seq 1 30); do curl -fsS http://127.0.0.1:11434/api/version >/dev/null 2>&1 && break; sleep 1; done
  curl -fsS http://127.0.0.1:11434/api/version; echo; fi

say "4/6 Pulling models for tier '$TIER'"
MODELS="$FAST"; [ "$FAST_ONLY" = 1 ] || MODELS="$MAIN $FAST $AUTO"
SEEN=""; for m in $MODELS; do case " $SEEN " in *" $m "*) continue;; esac; SEEN="$SEEN $m"; run "$OLLAMA" pull "$m"; done

say "5/6 Preloading fast model (warm first prompt) + smoke test"
if [ "$DRY" = 1 ]; then echo "[dry-run] $PY preload.py $FAST"
else "$PY" preload.py "$FAST" >/dev/null && echo "preloaded $FAST"
  curl -fsS http://127.0.0.1:11434/api/generate -d "{\"model\":\"$FAST\",\"prompt\":\"Reply with exactly: OK\",\"stream\":false,\"options\":{\"num_predict\":8}}" | "$PY" -c 'import json,sys; print("smoke:",json.load(sys.stdin)["response"].strip())'; fi

say "6/6 Autostart + config"
"$PY" - <<'PY'
import json; c=json.load(open("config.json"))
open("env.sh","w").write("\n".join(f"export {k}={v}" for k,v in c["env"].items())+"\nexport OLLAMA_MAX_QUEUE=32\nexport OLLAMA_LOAD_TIMEOUT=10m\n")
print("wrote config.json + env.sh")
PY
if [ "$AUTOSTART" = 1 ] && [ "$DRY" = 0 ] && [ "$(uname)" = "Linux" ] && command -v systemctl >/dev/null; then
  mkdir -p ~/.config/systemd/user
  cat > ~/.config/systemd/user/local-llm.service <<EOF
[Unit]
Description=Optimized local LLM (Ollama)
After=network.target
[Service]
WorkingDirectory=$PWD
EnvironmentFile=$PWD/env.sh
ExecStart=$(command -v "$OLLAMA") serve
Restart=on-failure
[Install]
WantedBy=default.target
EOF
  systemctl --user daemon-reload && systemctl --user enable local-llm.service && echo "autostart enabled (systemd user)"
else echo "autostart skipped (use --no-autostart to silence, or start-ollama-optimized.sh manually)"; fi
[ "$BENCH" = 1 ] && [ "$DRY" = 0 ] && "$PY" bench.py "$FAST" || true
say "Done. Chat: ollama run $FAST | API: http://127.0.0.1:11434 | Bench: python3 bench.py $FAST"
