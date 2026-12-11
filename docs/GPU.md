# GPU (Adreno 330): hangs, recovery, GTK 4 and unexpected resets

The Adreno 330 renders the labwc desktop through `/dev/dri/renderD128` (Mesa
freedreno, GLES 3.0) behind its IOMMU. This page records what is known about GPU
hangs on this board, what the kernel series changes, and what is still open.
All numbers below were measured on the rx113-v2 kernel unless noted.

## Summary

| Problem | Cause | Status |
|---|---|---|
| Recovery after a GPU hang logged `timeout waiting to drain ringbuffer 0 rptr/wptr = 0/...` (before rx113-v2) | recovery calls `a3xx_pm_suspend()`, which waits a second for the *hung* GPU to go idle, then skips the suspend | fixed by patch 52: 16 recoveries in two rx113-v2 boots, no drain timeout; glmark2 renders normally afterwards |
| The recovery soft reset ran with AXI transactions in flight | the VBIF was not halted first (kgsl halts it) | patch 52 |
| `WARNING ... msm_devfreq_get_dev_status` after a GPU reset (before rx113-v2) | the busy counter restarts and the 64-bit difference wraps | patch 54: no WARN after 16 recoveries |
| Long submits could be killed by the hangcheck although the CP was advancing | A3xx had no progress callback | patch 53 (`msm.a3xx_hangcheck_progress`, on by default) |
| **GTK 4's GL renderer (`ngl`) hangs the GPU** | freedreno A3xx bug, not fixed | worked around: the rootfs sets `GSK_RENDERER=cairo` |
| **The tablet sometimes leaves Linux and comes up in Windows** | the whole SoC freezes while the GPU renders, then the MSM resets itself through PS_HOLD; Windows is the boot default | reproducible (below); cause of the freeze is open |
| Runtime-suspending the GPU broke it during bring-up | - | the rootfs keeps `power/control=on`. v7.3.7 drains the VBIF before an A3xx suspend; not re-tested |

## GTK 4 GL renderer

The same problem is reported upstream for the Adreno 306 (GTK issue 6594,
postmarketOS forces `GSK_RENDERER=cairo` on A3xx). GTK 4.17 removed the old `gl`
renderer, so on A3xx the choice is `ngl` or `cairo`. Reproducer:
`gtk4-widget-factory` (package `gtk-4-examples`) on the labwc session.

| `GSK_RENDERER=ngl` plus | Result (40 s run) |
|---|---|
| nothing | 2 GPU hangs, first after 10 s, recovered |
| `GSK_GPU_DISABLE=all` (all GTK renderer optimisations off) | 2 hangs, first after 12 s |
| `GDK_GL_DISABLE=base-instance` | 2 hangs, first after 13 s |
| `IR3_SHADER_DEBUG=nofp16` | 2 hangs, first after 13 s |
| `FD_MESA_DEBUG=noscis` | 2 hangs, first after 13 s |
| `FD_MESA_DEBUG=flush` (flush after every draw) | no hang in 60 s; WebKitGTK still hung with it (earlier kernel) |
| `FD_MESA_DEBUG=nobin` or `sysmem` | **the SoC freezes** (see next section) |
| `GSK_RENDERER=cairo` instead | no hang |

At the hang the CP has stopped (it is not a long submit: patch 53 sees no progress)
and `RBBM_STATUS = 0xe0684003`: the CP, `PC_DCALL`, `VFD`, `VPC` and `HLSQ` are
busy; SP, TP, RB, UCHE and the VBIF are idle. The geometry front end is stuck, not
memory. The hanging submits decoded from msm's hang capture are GTK's texture
blits (`CP_DRAW_INDX` RECTLIST draws with fragment texture loads). The fix belongs
in Mesa's freedreno A3xx backend.

`FD_MESA_DEBUG=sysmem` is broken on A3xx independently of GTK: glmark2 with it hangs
the GPU four times in 25 s (each recovered, no freeze).

To try the GL renderer for one application anyway (expect GPU resets, which restart
the desktop through `lumia-gpu-watchdog`):

```sh
GSK_RENDERER=ngl FD_MESA_DEBUG=flush gtk4-widget-factory
```

Never combine GTK 4's GL renderer with `FD_MESA_DEBUG=nobin` or `sysmem`.

## Why the tablet drops out of Linux into Windows

`GSK_RENDERER=ngl FD_MESA_DEBUG=nobin gtk4-widget-factory` freezes the whole tablet
within about 15 s (every attempt, on the bring-up kernel and on rx113-v2). What
was observed on rx113-v2:

- A live `dmesg -w` stream to another machine shows **no message at all** after the
  start: no hangcheck, no IOMMU fault, no oops. Ordinary GPU hangs on this board are
  logged 10-13 s after start and their messages always reach the stream, and the
  recovery reset only runs about 0.4 s after them. So the SoC freezes while the GPU
  is still rendering, before hang detection or the recovery reset. Patch 52 (halting
  the VBIF before the reset) therefore does not prevent it.
- The device restarts by itself: 80 s after the test started, Windows (the default
  boot entry) was up and talking to the network. The PM8941 records the restart as a hard reset requested through
  PS_HOLD by the MSM (`PON_REASON1 = 0x01`, `WARM_RESET_REASON1 = POFF_REASON1 = 0x02`).
  It is not the PMIC watchdog, a brown-out, overtemperature or the power key. Linux
  did not reboot it: the kernel was frozen and has no lockup detector or panic.
  The likeliest initiator is a watchdog in the secure world or the RPM.
- The journal of the frozen boot ends when the test started.

Earlier unexplained drops to Windows happened right after GTK/WebKit GPU hangs
in the default configuration, with the same signature (journal ends abruptly, no
oops). That they are the same freeze is likely but not proven.

What is still unknown is which bus access freezes the SoC. Next steps: read the
MSM8974 bus-timeout and NoC error registers after the reset (they may survive a
PS_HOLD warm reset), and capture the hanging submit before it runs (Mesa
`FD_RD_DUMP`) to find the draw that differs from glmark2's sysmem draws, which do
not freeze.

## Debugging aids in the rootfs

- `lumia-gpu-watchdog` restarts labwc after a GPU reset and keeps the kernel log,
  GPU state and devcoredump in `/var/lib/lumia/gpu-hangs/<time>/`.
- `lumia-gpu-hangrd` keeps msm's hang command-stream capture (`hangrd-*.rd`, decode
  with Mesa's `cffdump`). Mesa's `crashdec` needs the `revision:` line rewritten to
  `330 (3.3.0.1)` to parse these devcoredumps.
- A frozen SoC leaves nothing in the journal: stream `dmesg -w` to another machine
  (SSH with keepalives) to see the last messages.
- Reset reason: PM8941 PON registers `0x808` (PON reason), `0x80a`/`0x80b` (warm
  reset reason), `0x80c`/`0x80d` (power-off reason) in
  `/sys/kernel/debug/regmap/0-00/registers`. Reading that whole file walks invalid
  SPMI addresses and logs `spmi-pmic-arb` warnings; they are harmless.
