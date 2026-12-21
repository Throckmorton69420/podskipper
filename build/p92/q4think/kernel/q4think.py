# Pass 92: Qwen4-35B-A3B THINKING-ON rematch on the 15 Dec 160 eval-v9 episodes (same windows, same why-first prompt;
# only thinking on and a larger max_tokens), so the 15 Dec thinking-off result can be compared fairly.
# Also saves the compiled llama-server (its build takes ~37 min on Kaggle) so later sessions skip it.
# job.json: slice [k, n] (k-th contiguous n-th of the windows), parallel, ctx, max_tokens, soft_min/hard_min
# (stop starting windows / stop the run, minutes after this script starts).
import glob, json, os, subprocess, sys, tarfile, time, urllib.request
T0 = time.time()
d = os.path.dirname(glob.glob("/kaggle/input/**/kaggle_teacher.py", recursive=True)[0])
job = json.load(open(os.path.join(d, "job.json"))); W = "/kaggle/working"
t = [sys.executable, os.path.join(d, "kaggle_teacher.py")]
TMP = "/kaggle/tmp" if os.path.isdir("/kaggle/tmp") else "/tmp"; LLAMA = os.path.join(TMP, "llama.cpp")
BIN = os.path.join(LLAMA, "build", "bin")
def mins(): return (time.time() - T0) / 60
def log(*a): print(time.strftime("%H:%M:%S"), f"+{mins():.1f}m", *a, flush=True)
log(subprocess.run(["nvidia-smi", "--query-gpu=name,memory.total", "--format=csv"], capture_output=True, text=True).stdout)

# 1. llama-server: a prebuilt tarball among the inputs, else build it and save one for later sessions
# (shipped as .tar.bin so Kaggle's uploader leaves it packed; if a dataset unpacked it anyway, copy the files back)
pre = sorted(glob.glob("/kaggle/input/**/llama-*-sm75.tgz", recursive=True) + glob.glob("/kaggle/input/**/llama-*-sm75.tar.bin", recursive=True))
unpacked = sorted(glob.glob("/kaggle/input/**/bin/llama-server", recursive=True))
if pre or unpacked:
    if pre:
        with tarfile.open(pre[0]) as tf: tf.extractall("/")
    else:
        import shutil; shutil.copytree(os.path.dirname(unpacked[0]), BIN, dirs_exist_ok=True)
    for f in glob.glob(f"{BIN}/*"): os.chmod(f, 0o755)
    log("prebuilt llama-server from", (pre or unpacked)[0])
else:
    subprocess.run(t + ["setup", "--tag", job["tag"]], check=True); log("built")
    with tarfile.open(f"{W}/llama-{job['tag']}-sm75.tgz", "w:gz") as tf: tf.add(BIN)
    log("saved", f"llama-{job['tag']}-sm75.tgz", round(os.path.getsize(f"{W}/llama-{job['tag']}-sm75.tgz") / 1e6), "MB")
subprocess.run(t + ["fetch", "--repo", job["repo"], "--pattern", job["pattern"]], check=True); log("fetched")

# 2. the server, thinking allowed (falls back to fewer slots if it can't load)
def start(parallel, ctx):
    p = subprocess.Popen(t + ["serve", "--parallel", str(parallel), "--ctx", str(ctx), "--reasoning-budget", "-1",
                              "--override-tensor", job["override"]],
                         stdout=open(f"{W}/server.log", "a"), stderr=subprocess.STDOUT)
    for _ in range(360):
        if p.poll() is not None: return None
        try:
            if urllib.request.urlopen("http://127.0.0.1:8080/health", timeout=5).status == 200: return p
        except Exception: pass
        time.sleep(5)
    p.terminate(); return None
parallel, ctx = job["parallel"], job["ctx"]
server = start(parallel, ctx)
if server is None:
    parallel = max(1, parallel - 1); log("server failed; retrying with", parallel, "slots"); server = start(parallel, ctx)
if server is None: raise SystemExit("server did not start")
log("serving", parallel, "slots x", ctx)

# 3. this session's windows
rows = [l for l in open(os.path.join(d, "batch-input.jsonl")) if l.strip()]
k, n = job["slice"]; a, b = len(rows) * k // n, len(rows) * (k + 1) // n
open(f"{W}/input.jsonl", "w").writelines(rows[a:b]); log(f"windows {a}..{b - 1} of {len(rows)}")

# 4. probe: does the JSON grammar still let the model think? (llama.cpp may apply it from the first token)
probe = json.loads(rows[a])["body"]; probe["max_tokens"] = job["max_tokens"]
probe["chat_template_kwargs"] = {"enable_thinking": True}
req = urllib.request.Request("http://127.0.0.1:8080/v1/chat/completions", data=json.dumps(probe).encode(),
                             headers={"Content-Type": "application/json"})
r = json.load(urllib.request.urlopen(req, timeout=1800)); m = r["choices"][0]["message"]
thought = len(m.get("reasoning_content") or ""); u = r.get("usage", {})
log("probe with schema: reasoning chars", thought, "answer chars", len(m.get("content") or ""), "usage", u,
    "finish", r["choices"][0].get("finish_reason"))
no_schema = thought == 0
json.dump({"probe_reasoning_chars": thought, "probe_usage": u, "no_schema": no_schema, "parallel": parallel,
           "ctx": ctx, "max_tokens": job["max_tokens"], "slice": [a, b]}, open(f"{W}/mode.json", "w"))
log("schema mode:", "dropped (grammar blocked thinking)" if no_schema else "kept")
if not no_schema:   # the probe is a real answer of the first window: keep it
    open(f"{W}/batch-output.jsonl", "a").write(json.dumps({"custom_id": json.loads(rows[a])["custom_id"],
        "response": {"status_code": 200, "body": r}, "error": None}) + "\n")

# 5. answer windows until the soft deadline; stop the run at the hard deadline (answers are flushed per window)
earlier = sorted(glob.glob("/kaggle/input/**/earlier-*.jsonl", recursive=True))
merged = f"{TMP}/earlier.jsonl"; open(merged, "w").writelines(l for f in earlier for l in open(f))
hours = max(0.01, (job["soft_min"] - mins()) / 60)
cmd = t + ["run", "--input", f"{W}/input.jsonl", "--output", f"{W}/batch-output.jsonl", "--parallel", str(parallel),
           "--hours", f"{hours:.3f}", "--report", "5", "--thinking", "--max-tokens", str(job["max_tokens"]),
           "--timeout", "2400"] + (["--resume-from", merged] if earlier else []) + (["--no-schema"] if no_schema else [])
run = subprocess.Popen(cmd)
while run.poll() is None and mins() < job["hard_min"]: time.sleep(10)
if run.poll() is None: run.terminate(); log("hard deadline: run stopped")
log("run exit", run.returncode); server.terminate()
os.system(f"tail -60 {W}/server.log > {W}/server-tail.log")
