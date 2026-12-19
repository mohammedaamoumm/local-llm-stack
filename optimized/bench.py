#!/usr/bin/env python3
"""Benchmark Ollama: TTFT, prompt-eval tok/s, generation tok/s, cold vs warm.
Usage: python3 bench.py [model] [--ctx 4096] [--threads 4] [--runs 3]"""
import argparse, json, statistics, time, urllib.request
ap=argparse.ArgumentParser(); ap.add_argument("model",nargs="?",default="qwen2.5-coder:1.5b")
ap.add_argument("--ctx",type=int,default=4096); ap.add_argument("--threads",type=int,default=4)
ap.add_argument("--runs",type=int,default=3); ap.add_argument("--host",default="http://127.0.0.1:11434")
a=ap.parse_args()
PROMPT="Write a Python function that returns the nth Fibonacci number iteratively, with a docstring. Then explain it in two sentences."
def run():
    body=json.dumps({"model":a.model,"prompt":PROMPT,"stream":True,"keep_alive":"30m",
      "options":{"num_ctx":a.ctx,"num_thread":a.threads,"num_batch":512,"num_predict":160,"temperature":0}}).encode()
    req=urllib.request.Request(a.host+"/api/generate",body,{"Content-Type":"application/json"})
    t0=time.time(); ttft=None; final={}
    with urllib.request.urlopen(req,timeout=600) as r:
        for line in r:
            d=json.loads(line)
            if d.get("response") and ttft is None: ttft=time.time()-t0
            if d.get("done"): final=d
    wall=time.time()-t0
    return {"ttft_s":round(ttft,2) if ttft else None,"wall_s":round(wall,2),
      "prompt_tok_s":round(final.get("prompt_eval_count",0)/(final.get("prompt_eval_duration",1)/1e9),1),
      "gen_tok_s":round(final.get("eval_count",0)/(final.get("eval_duration",1)/1e9),1),
      "load_s":round(final.get("load_duration",0)/1e9,2),"gen_tokens":final.get("eval_count")}
rows=[run() for _ in range(a.runs)]
for i,r in enumerate(rows): print(("cold " if i==0 else "warm ")+json.dumps(r))
warm=rows[1:] or rows
print(json.dumps({"model":a.model,"ctx":a.ctx,"threads":a.threads,
  "median_gen_tok_s":statistics.median(r["gen_tok_s"] for r in warm),
  "median_ttft_s":statistics.median(r["ttft_s"] for r in warm)}))
