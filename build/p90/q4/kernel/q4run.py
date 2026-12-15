# Pass 90: Qwen4-35B-A3B (UD-Q4_K_XL, llama.cpp b13356, 2xT4) answers the 160-episode teacher batch (p90-q4-batch).
import glob, json, os, shutil, subprocess, sys, time
d = os.path.dirname(glob.glob("/kaggle/input/**/kaggle_teacher.py", recursive=True)[0])
job = json.load(open(os.path.join(d, "job.json"))); W = "/kaggle/working"
t = [sys.executable, os.path.join(d, "kaggle_teacher.py")]
def log(*a): print(time.strftime("%H:%M:%S"), *a, flush=True)
for p in ("/kaggle/tmp", "/tmp", W): 
    if os.path.isdir(p): log("disk", p, round(shutil.disk_usage(p).free / 1e9, 1), "GB free")
log(subprocess.run(["nvidia-smi", "--query-gpu=name,memory.total", "--format=csv"], capture_output=True, text=True).stdout)
log(subprocess.run(["free", "-g"], capture_output=True, text=True).stdout)
subprocess.run(t + ["setup", "--tag", job["tag"]], check=True); log("built")
subprocess.run(t + ["fetch", "--repo", job["repo"], "--pattern", job["pattern"]], check=True); log("fetched")
server = subprocess.Popen(t + ["serve", "--parallel", str(job["parallel"]), "--ctx", str(job["ctx"]),
                               "--override-tensor", job["override"]],
                          stdout=open(f"{W}/server.log", "w"), stderr=subprocess.STDOUT)
earlier = os.path.join(d, "batch-output.jsonl")
r = subprocess.run(t + ["run", "--input", os.path.join(d, "batch-input.jsonl"), "--output", f"{W}/batch-output.jsonl",
                        "--resume-from", earlier if os.path.exists(earlier) else "", "--parallel", str(job["parallel"]),
                        "--hours", str(job["hours"]), "--report", "10"], check=False)
log("run exit", r.returncode); server.terminate()
os.system(f"tail -40 {W}/server.log > {W}/server-tail.log; grep -iE 'error|offload|CPU_Mapped|CUDA0|CUDA1|buffer size' {W}/server.log | head -40 > {W}/server-mem.log")
