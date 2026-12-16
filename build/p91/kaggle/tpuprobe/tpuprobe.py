# Pass 91: what does account C's "TpuV5E8" session really give? (probe 1: no torch_xla in the image.) Prints the TPU
# device files, TPU/XLA packages, JAX's devices; if TPU chips exist, installs torch_xla and times one bf16 matmul.
import glob, os, subprocess, sys, time
sh = lambda c: subprocess.run(c, shell=True, capture_output=True, text=True).stdout.strip()
print("accel devices", glob.glob("/dev/accel*") + glob.glob("/dev/vfio/*"), "cpus", os.cpu_count(), flush=True)
print("mem", sh("free -g | head -2 | tail -1"), flush=True)
print("packages", sh("pip list 2>/dev/null | grep -iE 'tpu|jax|xla|^torch |tensorflow'").replace("\n", "; "), flush=True)
try:
    import jax; print("jax devices", jax.devices(), flush=True)
except Exception as ex:
    print("jax:", type(ex).__name__, str(ex)[:200], flush=True)
if glob.glob("/dev/accel*") or glob.glob("/dev/vfio/*"):
    v = sh("python -c 'import torch; print(torch.__version__.split(\"+\")[0])'")
    print("torch", v, "→ installing torch_xla", flush=True)
    print(sh(f"pip install -q 'torch_xla[tpu]=={v}' -f https://storage.googleapis.com/libtpu-releases/index.html 2>&1 | tail -2"), flush=True)
    try:
        import torch, torch_xla.runtime as xr, torch_xla.core.xla_model as xm
        print("device type", xr.device_type(), "devices", xr.global_runtime_device_count(), flush=True)
        d = xm.xla_device(); a = torch.randn(8192, 8192, device=d, dtype=torch.bfloat16); xm.mark_step()
        t = time.time()
        for _ in range(20): a = (a @ a) / 90.0
        xm.mark_step(); xm.wait_device_ops(); dt = time.time() - t
        print(f"TFLOP 20 matmuls 8192^3 bf16: {dt:.2f} s → {20 * 2 * 8192**3 / dt / 1e12:.1f} TFLOP/s on one chip", flush=True)
    except Exception as ex:
        print("torch_xla:", type(ex).__name__, str(ex)[:300], flush=True)
