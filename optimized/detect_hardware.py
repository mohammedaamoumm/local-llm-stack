#!/usr/bin/env python3
"""Hardware detection + tier/model recommendation. Stdlib only, Win/mac/Linux."""
import json, os, platform, shutil, subprocess, sys

def ram_gb():
    try:
        if sys.platform.startswith("linux"):
            for l in open("/proc/meminfo"):
                if l.startswith("MemTotal"): return int(l.split()[1])/1048576
        if sys.platform=="darwin":
            return int(subprocess.check_output(["sysctl","-n","hw.memsize"]))/1073741824
        if os.name=="nt":
            import ctypes
            class MS(ctypes.Structure): _fields_=[("dwLength",ctypes.c_ulong),("dwMemoryLoad",ctypes.c_ulong)]+[ (n,ctypes.c_ulonglong) for n in ("ullTotalPhys","ullAvailPhys","ullTotalPageFile","ullAvailPageFile","ullTotalVirtual","ullAvailVirtual","ullAvailExtendedVirtual")]
            m=MS(); m.dwLength=ctypes.sizeof(m); ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(m))
            return m.ullTotalPhys/1073741824
    except Exception: pass
    return None

def gpus():
    out=[]
    if shutil.which("nvidia-smi"):
        try:
            r=subprocess.check_output(["nvidia-smi","--query-gpu=name,memory.total","--format=csv,noheader,nounits"],text=True,timeout=10)
            for l in r.strip().splitlines():
                n,v=l.rsplit(",",1); out.append({"name":n.strip(),"vram_gb":round(int(v)/1024,1),"vendor":"nvidia"})
        except Exception: pass
    if sys.platform=="darwin" and platform.machine()=="arm64":
        out.append({"name":"Apple Silicon (unified memory)","vram_gb":None,"vendor":"apple"})
    return out

def physical_cores():
    logical=os.cpu_count() or 4
    try:
        if sys.platform.startswith("linux"):
            cores=set()
            phys=core=None
            for l in open("/proc/cpuinfo"):
                if l.startswith("physical id"): phys=l.split(":")[1].strip()
                if l.startswith("core id"): core=l.split(":")[1].strip(); cores.add((phys,core))
            if cores: return len(cores),logical
    except Exception: pass
    return max(1,logical//2),logical  # SMT assumption; override with --threads

# tier: (min_ram, label, main, fast, autocomplete, num_ctx, kv_type, max_loaded, parallel)
TIERS=[
 (3.5,  "potato", "qwen2.5-coder:1.5b","qwen2.5-coder:1.5b","qwen2.5-coder:0.5b",4096,"q8_0",1,1),
 (7,  "low",    "qwen3.5:4b","qwen2.5-coder:1.5b","qwen2.5-coder:1.5b",8192,"q8_0",1,1),
 (14, "mid",    "qwen3.5:9b","qwen3.5:4b","qwen2.5-coder:1.5b",16384,"q8_0",2,1),
 (28, "high",   "qwen3.5:9b","qwen3.5:4b","qwen2.5-coder:1.5b",32768,"q8_0",2,2),
 (56, "workstation","glm-4.7-flash","qwen3.5:9b","qwen2.5-coder:1.5b",65536,"q8_0",3,2),
]
def recommend(ram,vram):
    # VRAM-resident model is ~5-20x faster: size main model to VRAM when present
    eff = vram if vram and vram>=4 else ram
    tier=TIERS[0]
    for t in TIERS:
        if eff>=t[0]: tier=t
    # context capped by RAM even if GPU is big (KV spills / system pressure)
    ctx=tier[5]
    if ram and ram<8: ctx=min(ctx,4096)
    elif ram and ram<16: ctx=min(ctx,8192)
    return tier,ctx

def main():
    ram=ram_gb(); g=gpus(); vram=max([x["vram_gb"] or 0 for x in g],default=0) or None
    phys,logical=physical_cores(); tier,ctx=recommend(ram or 8,vram)
    cfg={"os":platform.system(),"arch":platform.machine(),"ram_gb":round(ram,1) if ram else None,
      "gpus":g,"vram_gb":vram,"physical_cores":phys,"logical_cores":logical,
      "tier":tier[1],"models":{"main":tier[2],"fast":tier[3],"autocomplete":tier[4]},
      "options":{"num_ctx":ctx,"num_thread":phys,"num_batch":512,"num_gpu":999 if vram else 0,
                 "use_mmap":True,"num_predict":1024},
      "env":{"OLLAMA_FLASH_ATTENTION":"1","OLLAMA_KV_CACHE_TYPE":tier[6],
             "OLLAMA_MAX_LOADED_MODELS":str(tier[7]),"OLLAMA_NUM_PARALLEL":str(tier[8]),
             "OLLAMA_KEEP_ALIVE":"30m","OLLAMA_HOST":"127.0.0.1:11434"},
      "quantization":"Q4_K_M default (best speed/quality per GB); Q5_K_M/Q8_0 only if model+KV fits VRAM with 20% headroom; Q3/IQ quants only below 4GB"}
    print(json.dumps(cfg,indent=2)); return cfg
if __name__=="__main__": main()
