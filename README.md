# Mainline Linux on the Nokia Lumia 2520

Linux 7.3 and Debian 13 on the Nokia Lumia 2520 (RX-113 "Sirius"), the
Windows RT 8.1 tablet built on the Qualcomm Snapdragon 800 (MSM8974). Linux
boots from the Windows Boot Manager menu and runs from a microSD card.
Windows stays installed and remains the default.

This repository contains sources, patches and build scripts only. It ships
no proprietary firmware and no prebuilt images: you collect the firmware from
your own device (`firmware/fetch-firmware.sh`) and build everything with
Docker.

## Status

| Area | State | Notes |
|---|---|---|
| Boot | ✅ | Windows Boot Manager → test-signed shim → GRUB → zImage + DTB. Needs the Secure Boot debug policy ("Golden Key") for test signing. |
| CPU | ✅ | 4 cores, woken through the Microsoft Parking Protocol. CPU idle beyond WFI is off. |
| Display | ✅ | UEFI framebuffer (simpledrm), 1920×1080. No panel driver: no brightness control or panel power-off. |
| GPU | ✅ | Adreno 330 rendering (msm, render node) with the MSM8974 IOMMUs, frequency scaling, safe hang recovery. labwc desktop. GTK 4 apps use the CPU renderer: GTK's GL renderer hangs A3xx GPUs (Mesa bug). See [docs/GPU.md](docs/GPU.md). |
| Storage | ✅ | eMMC and microSD. The root filesystem lives on the microSD card. |
| USB | ✅ | Host mode: HID keyboard/mouse, hubs, a USB network gadget (tested with a NanoKVM). |
| Wi-Fi | ✅ | AR6004 over SDIO, 2.4 and 5 GHz, WPA2-PSK, NetworkManager. |
| LTE | ✅ | Data through ModemManager + NetworkManager, raw IP over BAM-DMUX. No voice or SMS. |
| Touchscreen | ❌ | No driver. |
| Battery, charging | ❌ | No fuel gauge or charger driver. |
| Audio | ✅ | Stereo speakers (WCD9320 over SLIMbus, QDSP6), headphone-jack detection. Mic and headphones untested; no PipeWire yet. Needs the updated ADSP firmware from your Windows. See [docs/AUDIO.md](docs/AUDIO.md). |
| Video decode | ✅ (H.264) | Hardware H.264 decode on Venus with zero-copy display (`lumia-play`, any GStreamer app): 1080p30 with at most 2 of 300 frames dropped. mpv and VLC (`lumia-vlc`) decode on Venus and copy frames. Browsers are software-only for now. Needs the Venus firmware from your Windows. See [docs/VIDEO.md](docs/VIDEO.md). |
| Cameras, Bluetooth, sensors | ❌ | Not started. |
| Suspend | ❔ | Untested. |

Tested on one RX-113 (modem firmware M8974A-AAAANAZM-1.0.26020).

## How it boots

```
UEFI (Secure Boot on) → bootmgfw.efi (Microsoft) → Windows Boot Manager
   └─ "Linux" entry, test signing → bootproof.efi   (boot/shim, imbushuo boot-shim + patches)
        └─ maps boot.efi itself → GRUB 2.12       (boot/grub, raw zImage loader)
             └─ /zImage + /rx113.dtb on the ESP   (kernel/, embedded rescue initramfs)
                  └─ switch_root to the microSD Debian 13 root (rootfs/)
```

The firmware's `LoadImage` refuses any image that its own key database does
not sign, even test-signed ones. That is why the shim maps GRUB manually and
GRUB jumps into a raw zImage instead of calling the EFI stub. See
[docs/BOOT.md](docs/BOOT.md).

## Quick start

1. Unlock test signing on the tablet and check that Windows still boots
   ([docs/INSTALL.md](docs/INSTALL.md) §1).
2. Collect firmware from the tablet's recovery image:
   `./build.sh firmware --esd /path/to/install.esd`
3. Build: `boot/make-test-cert.sh`, then
   `AUTHORIZED_KEYS=~/.ssh/id_ed25519.pub ./build.sh all`.
4. Write the root filesystem to a microSD card
   (`rootfs/write-sdcard.sh /dev/sdX out/rootfs-*.tar.zst`).
5. Copy `out/esp/` to the tablet and run `install-linux.ps1` there, then
   pick **Linux** in the boot menu or run `boot-linux-once.ps1`.

## Repository layout

| Path | Contents |
|---|---|
| `kernel/` | The `rx113-v2` patch series on Linux v7.3.7 (54 patches), `rx113_defconfig`, build script |
| `initramfs/` | Rescue initramfs scripts (SD root selection, Wi-Fi power-up, NanoKVM USB network) and its build script |
| `boot/shim/` | Patches to [imbushuo/boot-shim](https://github.com/imbushuo/boot-shim) and the build script |
| `boot/grub/` | GRUB 2.12 patch, embedded configuration, kernel command line |
| `boot/windows/` | PowerShell installer and one-shot boot script (Windows RT compatible) |
| `firmware/` | Firmware fetch script and checksums (no firmware files) |
| `userspace/modemmanager/` | ModemManager 1.24 patch and Debian package build |
| `rootfs/` | Debian 13 armhf root filesystem (Dockerfile, overlay, LTE/Wi-Fi/GUI tools) |
| `docs/` | Installation, boot chain, hardware notes, known issues, release notes ([RELEASES.md](docs/RELEASES.md)) |

## Upstream status

The kernel series is being prepared for upstream submission. Patches
1-24 and 30-31 are written for upstream review. Patches 25-29 are tagged
`[DEVICE-LOCAL]`: they are workarounds for this device or this bench and are
not meant for upstream as they are. Three patches come from the
[Lumia 1520 port by Korelis Labs](https://github.com/KorelisLabs/lumia-1520-mainline)
and still need their author's Signed-off-by before submission. See
[kernel/README.md](kernel/README.md).

## Contributing

Bug reports from other RX-113 units and patches are welcome; see
[CONTRIBUTING.md](CONTRIBUTING.md).

## Licences

Kernel patches: GPL-2.0 (the new device trees are BSD-3-Clause, as marked in
the files). GRUB patch: GPL-3.0-or-later. boot-shim patches: GPL-2.0.
ModemManager patch: GPL-2.0-or-later. Scripts and documentation in this
repository: GPL-2.0-only unless a file says otherwise. `firmware/pil-split.py`
is MIT (Korelis Labs). See [THIRD-PARTY.md](THIRD-PARTY.md).

Firmware for the modem, WLAN and GPU belongs to its owners (Microsoft/Nokia,
Qualcomm). Do not redistribute the images you build: they contain it.
