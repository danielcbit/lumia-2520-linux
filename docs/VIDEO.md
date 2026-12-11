# Hardware video decode (Venus)

H.264 decode runs on the tablet's Qualcomm Venus block (MSM8974, firmware VE 1.2, HFI v1)
through the mainline `venus` V4L2 stateful decoder, extended by patches 38-51.
Only **H.264 decode** is supported. Encode, HEVC, VP8/VP9 and MPEG-2/4 are not.

## Setup

1. Firmware: `firmware/fetch-firmware.sh ... --venus qcvss8974.mbn` (see
   [firmware/README.md](../firmware/README.md)); it becomes
   `/lib/firmware/qcom/msm8974/nokia/rx113/venus.mbn`.
2. Kernel: `rx113_defconfig` builds `venus-core`, `venus-dec` as modules. `/dev/video0` is the decoder.
3. Never `modprobe -r` the venus modules: unloading and reloading them is not supported yet. Reboot instead.

## What was verified (Debian 13, armhf, labwc session, 1080p/720p clips, 10 s)

| Player | Command | Result |
|---|---|---|
| ffmpeg | `-c:v h264_v4l2m2m` | bit-exact against software on 150/150 frames; 1080p30 at 1.7x real time, 1080p60 at 1.6x |
| GStreamer | `v4l2h264dec` (picked automatically, rank above `avdec_h264`) | 1080p60 at about 78 fps, 266 MHz codec clock |
| mpv | `--hwdec=v4l2m2m-copy` | decode never drops; zero-copy `--hwdec=v4l2m2m` is unsupported |
| VLC 3.0.24 | `--avcodec-codec=h264_v4l2m2m --avcodec-hw=none "--avcodec-options={pkt_timebase=1/1000000}"`, under Xwayland | works; without the `pkt_timebase` option VLC discards every frame |
| Falkon (QtWebEngine) | - | software only; Chromium has no V4L2 decode path outside ChromeOS |
| Epiphany (WebKitGTK) | - | decodes through Venus automatically, but GTK 4's GL renderer hangs the Adreno 330; not usable yet |

Decoding alone is real time at 1080p60 with 3-17 % CPU. **On screen** the limit is the
display path: VLC and mpv copy each decoded NV12 frame to RAM and upload it again, which
costs 25-40 % of the frames at 1080p30. A dma-buf import path would fix that.

## Known limits

- OCMEM works (patches 49-50) but is left off: the firmware does not need it, it gave no
  speed-up, and mainline has no driver for the `ocmemnoc` clock it would need.
- CoreSight is disabled in the device tree (patch 45): its deferred-probe retries flood the
  RPM with QDSS clock votes and wedge it on some boots. 8/8 clean reboots since.
- The clock follows `frame rate x macroblocks`. Players that never set a frame rate get it
  estimated from timestamps (patches 46-47); otherwise 1080p60 would stay at 133 MHz.
- No power measurement: the tablet has no fuel-gauge driver yet.
