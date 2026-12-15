# Pass 91: does account C get a TPU v5e-8 (A queues for hours, B gets the CPU image)? Prints the XLA device type and
# count, and one bf16 matmul's speed; nothing else.
import time
import torch, torch_xla, torch_xla.runtime as xr, torch_xla.core.xla_model as xm
print("device type", xr.device_type(), "devices", xr.global_runtime_device_count(), flush=True)
d = xm.xla_device(); a = torch.randn(8192, 8192, device=d, dtype=torch.bfloat16); xm.mark_step()
t = time.time()
for _ in range(20): a = (a @ a) / 90.0
xm.mark_step(); xm.wait_device_ops(); dt = time.time() - t
print(f"20 matmuls 8192^3 bf16: {dt:.2f} s → {20 * 2 * 8192**3 / dt / 1e12:.1f} TFLOP/s on one chip", flush=True)
