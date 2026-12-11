# Hardware notes and known issues

Nokia Lumia 2520, RX-113: Qualcomm MSM8974 (Snapdragon 800, 4× Krait 400,
soc_id 126), PM8841 + PM8941, 2 GiB RAM, 32 GB eMMC, microSD, 10.1"
1920×1080, Adreno 330, Qualcomm Atheros AR6004 Wi-Fi (SDIO), integrated
LTE modem (MSM8974 MSS).

## Wi-Fi (AR6004 hw3.0, SDC3 `f9864900.mmc`)

- **Power enable**: PMIC_GPIO_DV1 = PM8941 GPIO33 (Linux GPIO 694),
  active-high, found in the Windows DSDT. `pinctrl-spmi-gpio` does not apply
  the direction when a consumer requests the line, so neither `gpio-hog`,
  `mmc-pwrseq-simple` nor a regulator enable GPIO actually drives it. A
  userspace write does: `lumia-wlan-power.service` (SD system) and
  `/sbin/wlan-start` (rescue) set it high and re-probe the SDIO host.
- **WBRC**: TLMM GPIO132 is the WLAN/BT reset control and must be an input
  (high-Z; the board pulls it high). Driven low it holds the AR6004 in reset:
  SDIO enumerates but BMI times out (`Unable to send get target info: -110`).
  The DT sets `output-disable`, since a boot after Windows can inherit it as
  an output driven low.
- **Rails**: L10 (VDDIO 1.8 V) and L19 (3.3 V) need
  `regulator-allow-set-load` with the loads Windows votes (150 mA / 600 mA).
  In the RPM's low-power mode the bus works during BMI and then fails with
  CRC errors.
- 5 GHz association needs patch 20 (connect hints). Patch 28 advertises HT
  on firmware without RSN-CAP-OVERRIDE (`ath6kl_core.ht_force=0` turns it
  off).
- **Known issue**: the firmware sometimes wedges (every scan fails with
  EBUSY), often after modem activity. `rx113-nm-wifi-kick` detects that and
  triggers the driver's firmware recovery (patch 29). Never unbind
  `ath6kl_sdio` while `wlan0` is up: it deadlocks RTNL.

## LTE (MSS + BAM-DMUX)

- The modem firmware loads through the MBA (`qcom,msm8974-mss-pil`). The
  tested images are plaintext signed MBN, and TrustZone does not offer the
  modem PAS ids. Rails: mss = PM8841 S3, mx = PM8841 S1, pll = PM8941 L12.
- **EFS read-only**: `rx113-lte` marks the six modem partitions read-only
  (`blockdev --setro`), runs `rmtfs -r` (modem writes stay in RAM), and
  compares the partition hashes after stopping.
- Data path: raw IP over BAM-DMUX (`wwan0`). The Windows firmware needs
  three things from the host, which the ModemManager patch adds as udev
  opt-ins (`rootfs/tools/mm/78-rx113-mm.rules`):
  1. link layer set by QMI CTL Set Data Format, not WDA: WDA leaves RX dead
     (802.3) or crashes the modem (raw IP);
  2. WDS Bind Data Port to SIO 0x0E04 (`a2-mux-rmnet0`);
  3. a direct, CTL-synced QMI port open (no qmi-proxy).
- **Modem crash trigger**: WDS Get Current Settings asking for
  OPERATOR_RESERVED_PCO kills the PS data path, and the MSS watchdog fires
  seconds later ("task starvation of ds/ps"). Avoided with ModemManager's
  `ID_MM_QMI_PCO_DISABLED=1` quirk.
- **Modem restarts within one boot**: the A2 power-control bit survives a
  modem stop (patches 14 and 19). `rx113-lte` also tears down in an A2-safe
  order: interface down, wait for bam-dmux runtime suspend and the modem's
  pc 1→0 edge, and only then stop the MSS.
- No voice, SMS or USSD. Never dial emergency numbers while testing.

## Display and GPU

- Scanout stays on the UEFI framebuffer (simpledrm). There is no MDSS/DSI
  panel driver, so no brightness control, no DPMS, and the command line has
  to keep the display clocks and rails on (`clk_ignore_unused
  pd_ignore_unused regulator_ignore_unused`).
- The Adreno 330 renders through `/dev/dri/renderD128`, behind its IOMMU
  (patches 2-13); labwc runs with `WLR_RENDER_DRM_DEVICE=/dev/dri/renderD128`
  on `card0` (simpledrm). Patch 24 maps simpledrm's buffers write-combined:
  without it, stale cache lines leave cursor and window trails.
- The GPU stays runtime-resumed (`power/control=on`, `80-lumia-gpu-pm.rules`); idle
  power is saved by clamping the clock instead. GPU hangs, recovery and GTK 4: [GPU.md](GPU.md).

## USB

Host only (`dr_mode = "host"`). The ChipIdea controller wedges its EHCI
async schedule with posted AHB writes and does not resume reliably from
autosuspend (patches 25-26, `usbcore.autosuspend=-1`). The rootfs keeps
`usb-storage` from binding a NanoKVM's virtual disk
(`lumia-no-usb-storage.conf`), because that binding triggered the wedge.

## CPU

4 cores via the Parking Protocol. CPU idle is limited to WFI
(`cpuidle.off=1`): the SPM power-collapse path would need a warm-boot entry
that works with this firmware, which nobody has tried yet. CPU hotplug is
impossible (no `cpu_die`).

## Not working

Touchscreen (no driver), battery and charger, backlight, cameras, Bluetooth, sensors, display panel power
management. Suspend is untested. The kernel is built without IPv6.

## Open items

- The RX-113 DT reserves 0x05000000-0x05003fff ("parking" carveouts). They
  date from an earlier trampoline-based parking implementation that the
  current code does not use. Drop them after a hardware test.
- Patches 14, 16, 22, 34 and 35 need their author's Signed-off-by before upstream
  submission (see `kernel/README.md`).
- Some GPU workloads freeze the whole SoC, after which the MSM resets and the tablet
  boots Windows (the default entry). Reproducible; the cause is open. See
  [GPU.md](GPU.md).
