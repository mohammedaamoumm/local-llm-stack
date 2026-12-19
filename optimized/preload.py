#!/usr/bin/env python3
"""Preload model into RAM/VRAM at login so first prompt is warm. Usage: preload.py [model]"""
import json,sys,urllib.request
m=sys.argv[1] if len(sys.argv)>1 else "qwen2.5-coder:1.5b"
body=json.dumps({"model":m,"prompt":"","keep_alive":"30m","options":{"num_ctx":4096}}).encode()
print(urllib.request.urlopen(urllib.request.Request("http://127.0.0.1:11434/api/generate",body,{"Content-Type":"application/json"}),timeout=600).read().decode())
