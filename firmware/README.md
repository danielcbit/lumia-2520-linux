# Firmware

This directory has no firmware, only the script that collects it and the
checksums of the versions this port was tested with. Everything lands in
`firmware/out/` (gitignored), from where `./build.sh initramfs` and
`./build.sh rootfs` pick it up.

| Firmware | Installed as | Source | Licence |
|---|---|---|---|
| AR6004 hw3.0 WLAN (`fw-5.bin` 3.5.0.349-1, `bdata.bin`), plus hw1.3 | `ath6k/AR6004/hw3.0/` | [qca/ath6kl-firmware](https://github.com/qca/ath6kl-firmware) @ `2e02576`, downloaded and hash-checked | Qualcomm Atheros, binary redistribution permitted (`LICENSE.qca_firmware`) |
| Modem MBA | `qcom/msm8974/nokia/rx113/mba.b00` | your tablet: `qcdsp1v28974.mbn` | Microsoft/Nokia, not redistributable |
| Modem MPSS | `qcom/msm8974/nokia/rx113/modem.mdt`, `modem.b00`-`b27` | your tablet: `qcdsp28974.mbn`, split with `pil-split.py` | Microsoft/Nokia, not redistributable |
| Audio DSP (ADSP) | `adsp.mdt`, `adsp.b00`-`b12` | your tablet's running Windows: the **updated** `qcadsp8974.mbn` (`--adsp`); the recovery image's factory copy is rejected by TrustZone. See [docs/AUDIO.md](../docs/AUDIO.md#firmware) | Microsoft/Nokia, not redistributable |
| Video decoder (Venus) | `qcom/msm8974/nokia/rx113/venus.mbn` | your tablet: `qcvss8974.mbn` (VIDEO.VE.1.2-00025) from the graphics driver package, `qcdx8974.inf_arm_*`; `--venus` | Microsoft/Nokia, not redistributable |
| Adreno 330 (`a330_pm4.fw`, `a330_pfp.fw`) | `qcom/` | Debian `firmware-qcom-soc` (installed in the rootfs) | linux-firmware |

## Getting the modem images

Both modem files are in `\Windows\System32\DriverStore\FileRepository\qcamss8974.inf_*\`
of the tablet's Windows image. The C: partition is usually BitLocker
encrypted, so take them from the recovery image instead:
`\RecoveryImage\install.esd` on the NTFS recovery partition. From Linux, for
example in the rescue system, mount that partition read-only, then copy
`install.esd` (about 2.2 GB) to the build machine:

```
firmware/fetch-firmware.sh --esd install.esd
```

If you already extracted the two `.mbn` files, use `--dir DIR` instead.

The tested MBN files are plaintext signed images, not SSD-encrypted, and
TrustZone does not offer the modem PAS ids. The kernel therefore loads them
through the MBA self-authentication path (`qcom,msm8974-mss-pil`), with no
TrustZone patches. `SHA256SUMS.rx113-modem` covers the split files for modem
build `M8974A-AAAANAZM-1.0.26020`. Other builds may work but are untested.

## Never commit

- anything from `firmware/out/`
- the modem's EFS partitions (`Modem_FS1`, `Modem_FS2`, `Modem_FSC`,
  `Modem_FSG`, `DPP`, `SSD`): they hold this unit's IMEI and calibration.
  The rootfs opens them read-only (`rmtfs -r`, `blockdev --setro`).
