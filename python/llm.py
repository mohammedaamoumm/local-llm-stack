"""Tiny local-LLM helper: talks to Ollama through the OpenAI-compatible API (free, offline)."""
import os
from openai import OpenAI

BASE_URL = os.environ.get("LOCAL_LLM_URL", "http://127.0.0.1:11434/v1")
client = OpenAI(base_url=BASE_URL, api_key="ollama")

# Model roles (stored in %USERPROFILE%\.ollama\models)
AUTOCOMPLETE = "qwen2.5-coder:1.5b"   # ~1 GB  - fast tab autocomplete / tiny tasks
FAST         = "qwen3.5:4b"           # ~3.3 GB - quick chat, partially on GPU
MAIN         = "qwen3.5:9b"           # 6.6 GB  - daily driver (GPU + RAM split)
POWER        = "glm-4.7-flash"        # 19 GB   - heavy coding/agent tasks on CPU+RAM (patient mode)


def chat(prompt, model=FAST, system=None, stream=False, max_tokens=1024, temperature=0.7):
    messages = []
    if system:
        messages.append({"role": "system", "content": system})
    messages.append({"role": "user", "content": prompt})
    if not stream:
        r = client.chat.completions.create(
            model=model, messages=messages, max_tokens=max_tokens, temperature=temperature
        )
        return r.choices[0].message.content
    out = []
    for chunk in client.chat.completions.create(
        model=model, messages=messages, max_tokens=max_tokens,
        temperature=temperature, stream=True
    ):
        delta = chunk.choices[0].delta.content or ""
        print(delta, end="", flush=True)
        out.append(delta)
    return "".join(out)


if __name__ == "__main__":
    import sys
    model = sys.argv[1] if len(sys.argv) > 1 else FAST
    prompt = " ".join(sys.argv[2:]) or "Write a Python function that reverses a string. Reply with code only."
    chat(prompt, model=model, stream=True)
    print()
