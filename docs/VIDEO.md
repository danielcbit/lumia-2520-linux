# Hardware video decode (Venus)

H.264 decode runs on the tablet's Qualcomm Venus block (MSM8974, firmware VE 1.2, HFI v1)
through the mainline `venus` V4L2 stateful decoder, extended by patches 38-51.
Only **H.264 decode** is supported. Encode, HEVC, VP8/VP9 and MPEG-2/4 are not.

## Setup

1. Firmware: `firmware/fetch-firmware.sh ... --venus qcvss8974.mbn` (see
   [firmware/README.md](../firmware/README.md)); it becomes
   `/lib/firmware/qcom/msm8974/nokia/rx113/venus.mbn`.
2. Kernel: `rx113_defconfig` builds `venus-core`, `venus-dec` as modules; they load
   automatically. `/dev/video0` is the decoder (group `video`, which user `lumia` is in).
3. Never `modprobe -r` the venus modules: unloading and reloading them is not supported yet.
   Reboot instead.

## Playing video

| Use | Command | What happens |
|---|---|---|
| Desktop default for video files | **`lumia-play FILE`** ("Video Player (hardware)") | GStreamer: Venus decodes, the GPU imports the frames as dma-bufs (zero-copy), fullscreen |
| Any GStreamer application | `gst-play-1.0`, `playbin`, `autovideosink` | same zero-copy path, picked automatically |
| mpv | `mpv FILE` (`/etc/mpv/mpv.conf`: `hwdec=v4l2m2m-copy`) | Venus decodes, frames are copied back to the GPU |
| VLC | `lumia-vlc FILE` (the VLC menu entry uses it) | Venus decodes through FFmpeg, frames are copied |

Measured on screen (labwc, 10 s clips, frames shown of the clip's total):

| Path | 1080p30 | 1080p60 |
|---|---|---|
| `lumia-play` / `glimagesink`, window | 284 of 300, 0 dropped, 12 % CPU | 570 of 600, 2 dropped, 16 % CPU |
| `lumia-play` / `glimagesink`, fullscreen | 283 of 300, 0 dropped, 23 % CPU | 494 rendered, 46 dropped (49-56 fps), 32 % CPU |
| mpv `v4l2m2m-copy`, fullscreen | 73-84 of 300 dropped by the VO, 34 % CPU | - |
| VLC, Xwayland | about 165 of 270 shown, 50 % CPU | - |
| software decode (mpv / VLC) | 140 dropped, 76 % CPU / 111 shown, 72 % CPU | - |

Scanout is the UEFI framebuffer through simpledrm (no display driver yet, see
HARDWARE.md), so the compositor's output still reaches the screen through a CPU-mapped
buffer; that is the likely limit for fullscreen 1080p60 (not measured separately).
`lumia-play` needs `gst-play-1.0` (package `gstreamer1.0-plugins-base-apps`).

### Why mpv and VLC are not zero-copy

They decode through FFmpeg's `h264_v4l2m2m`, which in Debian's FFmpeg cannot export the
decoded buffers (no DRM-PRIME output), so `mpv --hwdec=v4l2m2m` is rejected and both
players copy every frame. The copy reads Venus' capture buffers, which are mapped
uncached on this non-coherent SoC. Making them cacheable through vb2's non-coherent mode
does not work here: the ARM32 IOMMU DMA ops have no `alloc_noncontiguous`, so every
capture allocation fails. It would need moving Venus to vb2-dma-sg.

### Why GStreamer uses glimagesink, not waylandsink

labwc (wlroots 0.18) advertises NV12 dma-bufs with the LINEAR modifier. To clients that
bind `zwp_linux_dmabuf_v1` at version 3, wlroots sends a format that only supports
LINEAR and INVALID as INVALID alone, and GStreamer's `waylandsink` (which binds version 3
and ignores implicit modifiers by design) then sees no dma-buf format at all. A fix would
be dma-buf feedback (version 4) in GStreamer's Wayland library. `glimagesink` imports the
frames itself and already outranks `waylandsink`, so `autovideosink` picks it.

### VLC details

VLC never sets FFmpeg's packet time base; FFmpeg's V4L2 wrapper then returns every frame
with timestamp 0 and VLC 3 drops all of them silently ("video decoded" counts up,
"displayed" stays 0). `lumia-vlc` passes `pkt_timebase=1/1000000`. Files that are not
H.264 keep VLC's normal decoders (VLC checks the codec id of the forced decoder).
VLC 3's Qt interface needs Xwayland (`QT_QPA_PLATFORM=xcb`).

## Browsers

| Browser | Venus | Notes |
|---|---|---|
| Falkon (QtWebEngine) | no | Chromium has no V4L2 decode path outside ChromeOS; software decode (720p: 53 of 300 dropped, 72 % CPU) |
| WebKitGTK (Epiphany, MiniBrowser) | yes, automatically | needs GTK 4's GL renderer to show the video, which hangs the Adreno 330 (see [GPU.md](GPU.md)); with the default `GSK_RENDERER=cairo` the video area stays blank |

## What was verified (decode only)

| Player | Command | Result |
|---|---|---|
| ffmpeg | `-c:v h264_v4l2m2m` | bit-exact against software on 150/150 frames; 1080p30 at 1.7x real time, 1080p60 at 1.6x |
| GStreamer | `v4l2h264dec` (picked automatically, rank above `avdec_h264`) | 1080p60 at about 78 fps, 266 MHz codec clock |

## Known limits

- OCMEM works (patches 49-50) but is left off: the firmware does not need it, it gave no
  speed-up, and mainline has no driver for the `ocmemnoc` clock it would need.
- CoreSight is disabled in the device tree (patch 45): its deferred-probe retries flood the
  RPM with QDSS clock votes and wedge it on some boots. 8/8 clean reboots since.
- The clock follows `frame rate x macroblocks`. Players that never set a frame rate get it
  estimated from timestamps (patches 46-47); otherwise 1080p60 would stay at 133 MHz.
- No power measurement: the tablet has no fuel-gauge driver yet.
