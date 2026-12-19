"""Quick speed test for each installed local model (tokens/s + GPU/CPU split)."""
import json, os, time, urllib.request

HOST = os.environ.get("LOCAL_LLM_HOST", "http://127.0.0.1:11434")
PROMPT = "Write a Python function that merges two sorted lists. Code only, no explanation."


def post(path, payload):
    req = urllib.request.Request(
        HOST + path, data=json.dumps(payload).encode(),
        headers={"Content-Type": "application/json"}, method="POST")
    with urllib.request.urlopen(req, timeout=1800) as r:
        return json.loads(r.read().decode())


def tags():
    with urllib.request.urlopen(HOST + "/api/tags", timeout=30) as r:
        return [m["name"] for m in json.loads(r.read().decode())["models"]]


def test(model):
    t0 = time.time()
    resp = post("/api/chat", {
        "model": model, "stream": False, "messages": [{"role": "user", "content": PROMPT}],
        "options": {"num_predict": 160, "temperature": 0.2},
    })
    wall = time.time() - t0
    eval_count = resp.get("eval_count", 0)
    eval_dur = resp.get("eval_duration", 1) / 1e9
    load_dur = resp.get("load_duration", 0) / 1e9
    prompt_count = resp.get("prompt_eval_count", 0)
    prompt_dur = resp.get("prompt_eval_duration", 1) / 1e9
    content = resp["message"]["content"]
    ok = ("def " in content) or ("sorted" in content)
    print(f"{model:<24} gen {eval_count/max(eval_dur,1e-9):5.1f} tok/s | "
          f"prefill {prompt_count/max(prompt_dur,1e-9):5.0f} tok/s | "
          f"load {load_dur:4.1f}s | total {wall:4.1f}s | {'OK' if ok else '?'}")
    print("    " + content.strip().splitlines()[0][:90])
    try:
        with urllib.request.urlopen(HOST + "/api/ps", timeout=30) as r:
            data = json.loads(r.read().decode())
        for m in data.get("models", []):
            if m["name"] == model:
                print(f"    size {m.get('size',0)/1e9:.1f} GB | vram {m.get('size_vram',0)/1e9:.1f} GB | ctx {m.get('context_length')}")
    except Exception:
        pass


if __name__ == "__main__":
    for m in tags():
        try:
            test(m)
        except Exception as e:
            print(f"{m:<24} FAILED: {e}")
