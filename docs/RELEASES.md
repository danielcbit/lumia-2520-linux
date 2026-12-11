# Releases

## rx113-v2 (2026-12-11)

Linux v7.3.7 + 54 patches (`kernel/SERIES`, tree
`d1f826ab1a611e909afd9b8b4187331e67aa2d61`). Supersedes rx113-v1 (29 patches).

### New

- **Audio**: stereo speakers through the QDSP6 ADSP, SLIMbus and the WCD9320 codec
  (patches 34-37, [AUDIO.md](AUDIO.md)). Needs the ADSP firmware from your Windows.
- **Hardware video decode**: H.264 on the Venus block, real time up to 1080p60
  (patches 38-51, [VIDEO.md](VIDEO.md)). Needs the Venus firmware from your Windows
  (`fetch-firmware.sh --venus`).
- **Zero-copy video display**: GStreamer hands decoded frames to the GPU as dma-bufs.
  `lumia-play` is the desktop's default video player (1080p30 without drops, 12-23 % CPU).
  mpv defaults to Venus decoding (`/etc/mpv/mpv.conf`); `lumia-vlc` runs VLC with the
  options it needs to use Venus.
- **GPU**: frequency scaling with a working busy counter (patch 32), idle clock clamp,
  VDD_GFX rail vote (30-31), and safe hang recovery (52-54: the VBIF is drained before
  the soft reset, the recovery no longer leaks clock references, A3xx hangcheck progress
  detection, no devfreq WARN after a reset). See [GPU.md](GPU.md).
- **Boot reliability**: CoreSight is disabled in the RX-113 DT (patch 45); its
  deferred-probe retries could wedge the RPM during boot. smd-rpm matches
  acknowledgements to their requests (patch 48).
- **Wi-Fi**: the WBRC reset line stays an input (patch 33), so the AR6004 always
  comes out of reset.
- rootfs: GStreamer (base, base-apps, good, bad, libav, GL), FFmpeg, mpv, VLC and v4l-utils;
  GTK 4 apps use `GSK_RENDERER=cairo`.

### Verified on hardware

Release kernel built by `./build.sh kernel` from the kernel.org tarball, deployed
with the Windows one-shot loop and booted on the RX-113: 4 CPUs, CoreSight off,
Venus loaded automatically, Wi-Fi associated, LTE connected, ADSP running, labwc
up, no failed units.

- Video: `lumia-play` on a 1080p30 H.264 file uses `v4l2h264dec` and `glimagesink`
  and plays to the end; `playbin` reports 286 frames rendered, 2 dropped, with
  dma-buf caps. mpv with the shipped configuration uses `hwdec=v4l2m2m-copy`, no
  decoder drops.
- GPU: 16 GPU hangs provoked (GTK `ngl` variants, glmark2 with `sysmem`), all
  recovered without a drain timeout or WARN; glmark2 scores 469 afterwards.
- The Linux-to-Windows drop was reproduced and traced to a SoC freeze plus a
  PS_HOLD reset ([GPU.md](GPU.md)).

The root filesystem image was rebuilt with the new packages and its contents
checked; it was not flashed. The same files were installed on the tested SD root.

### Known issues

- GTK 4's GL renderer hangs the Adreno 330 (Mesa freedreno A3xx, GTK issue 6594),
  so GTK 4 uses the CPU renderer. As a consequence WebKitGTK (Epiphany) shows a blank
  video area.
- Some GPU workloads freeze the whole SoC; the MSM then resets and the tablet comes
  up in Windows. Reproducible with GTK's GL renderer plus `FD_MESA_DEBUG=nobin`;
  the bus access that freezes it is not identified yet.
- mpv and VLC copy every decoded frame (FFmpeg has no DRM-PRIME output for V4L2 M2M
  decoders in Debian); fullscreen 1080p30 drops about 25 % of the frames.
- `waylandsink` cannot import Venus frames from labwc (linux-dmabuf v3 vs implicit
  modifiers); `glimagesink` is used instead.
- The GPU stays runtime-resumed (`power/control=on`). The upstream VBIF-drain fix for
  A3xx runtime suspend is in v7.3.7 but has not been re-tested on the 2520.
- Falkon (QtWebEngine) cannot use Venus.

### Artifacts

| File | SHA-256 |
|---|---|
| `zImage` | `b42e91785273ea6dd248e750f6802286474b62b88b0589a15268ac96b549891a` |
| `rx113.dtb` | `d113bc45d34b741e59c1132887b84f131721878a856ac11460852f17234edfa8` |
| `modules-7.3.7.tar.zst` | `c269cd340020122e4c4a5994ce86787bc7d2a38bfbd117c197ded513a4946160` |

The kernel image embeds the rescue initramfs built by `./build.sh initramfs`; a
rebuild reproduces the same source tree and `.config`, not necessarily the same
bytes (build timestamps).

## rx113-v1 (2026-12-03, commit 87cdbfe)

First public series: boot chain, rescue initramfs, Debian 13 SD root, Wi-Fi, LTE,
Adreno 330 behind the IOMMU, labwc desktop (29 patches).
