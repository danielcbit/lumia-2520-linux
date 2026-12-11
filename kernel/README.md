# Kernel: the rx113-v1 series

Linux **v7.3.7** plus the 51 patches in `patches/`, configured with
`rx113_defconfig`. `SERIES` lists them with the expected tree hash;
`build.sh` downloads the v7.3.7 tarball from kernel.org, applies the series
with `git am`, checks the tree hash, embeds `out/initramfs` and builds
`zImage`, `rx113.dtb` and the modules.

To use another tree: `git am kernel/patches/*.patch` on top of v7.3.7, then
`make ARCH=arm rx113_defconfig` after copying the defconfig to
`arch/arm/configs/`.

## The patches

| # | Area | Patches | Origin | Upstream intent |
|---|---|---|---|---|
| 1 | clk | mmcc-msm8974: GENPD_FLAG_NO_STAY_ON | Dmitry Baryshkov | fix for a 7.x regression (MDSS GDSC) |
| 2-13 | IOMMU | MSM8974 IOMMUs in `qcom_iommu`: short-descriptor pagetables, SMMU global space, non-TZ-managed instances, context-bank restore, micro-MMU halt, fault termination, BFP prefetch, the five instances and their DT nodes | Dmitry Baryshkov | his series; carried here |
| 14, 17-19 | WWAN | `qcom_bam_dmux`: reset channels on modem shutdown, do not pad aligned packets, netdev stats, resync power control after a modem restart | 14: Korelis Labs; 17-19: this project | upstream |
| 15-16 | SMP | `microsoft,parking-protocol` enable method (binding + driver) | 15: this project; 16: Korelis Labs | upstream (RFC) |
| 20 | Wi-Fi | ath6kl: use channel/BSSID hints when connecting (5 GHz) | this project | upstream |
| 21-23 | DT | Nokia Lumia 2520 binding, common Microsoft/Nokia MSM8974 dtsi, RX-113 board | 22: Korelis Labs; 21, 23: this project | upstream |
| 24 | DRM | simpledrm: write-combined GEM buffers on ARM (stale cache with a render-only GPU) | this project | RFC |
| 25-29 | `[DEVICE-LOCAL]` | ChipIdea non-posted AHB writes and no runtime PM; never autosuspend root hubs or the NanoKVM; slower SDIO probe on the WLAN host; ath6kl `ht_force` and `force_recovery` parameters | this project | **not for upstream** as they are |
| 30-31 | GPU rail | adreno: attach a separate rail power domain ("gx" GDSC + "gfx" rail with required-opps); RX-113 DT votes VDD_GFX per GPU OPP | this project | 30: upstream (RFC); 31: rail levels not yet checked against downstream kgsl |

Where a carried patch was modified, the commit message says so in a
`[Daniel: ...]` line before the carrier's Signed-off-by.

### Before upstream submission

- Patches 14, 16 and 22 are authored by Korelis Labs
  ([lumia-1520-mainline](https://github.com/KorelisLabs/lumia-1520-mainline),
  MIT licensed) and do not carry their author's Signed-off-by. They cannot be
  submitted until the author adds it; nobody else may add it for them.
- Patches 1-13 are Dmitry Baryshkov's work. Submit against his series rather
  than resending it.
- `checkpatch.pl --strict` on the series: only the three missing Signed-off-by
  lines, MAINTAINERS hints for new files, an `extern` for an assembly entry
  point in platsmp.c, and Fixes:/downstream commit ids outside this tree.
- `dtbs_check` on `qcom-msm8974-nokia-rx113.dtb` reports only the
  `l2-cache: qcom,saw` warning that every MSM8974 board has.

## Kernel command line

Set in `boot/grub/cmdline` (embedded in boot.efi):

| Option | Why |
|---|---|
| `console=tty0` | framebuffer console |
| `clk_ignore_unused pd_ignore_unused regulator_ignore_unused` | keep the display path the firmware set up: no MDSS/panel driver claims it |
| `usbcore.autosuspend=-1` | the ChipIdea host does not resume reliably (see patch 26) |
| `cpuidle.off=1` | WFI only; SPM-based CPU idle is not supported with the parking protocol |
