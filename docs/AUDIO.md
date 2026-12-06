# Internal audio

The two speakers play through the Qualcomm audio stack: the ADSP (QDSP6 over
APR), its SLIMbus, and the WCD9320 ("Taiko") codec. The codec driver and the
sound card come from the [Lumia 1520 port](https://github.com/KorelisLabs/lumia-1520-mainline)
(same SoC, codec and Windows firmware), imported as kernel patches 33 and 34.
Patches 35 and 36 adapt them to 7.3 and to this board.

| | State |
|---|---|
| Speakers (stereo) | ✅ heard on hardware, plain ALSA playback, no setup |
| Headphone jack detection | ✅ the codec reports insert/remove; speakers mute while headphones are in |
| Headphones | ❔ path works on the 1520, untested here |
| Built-in microphone | ❔ capture runs (DMIC1, live noise floor) but has not been shown to pick up sound |
| PipeWire | ❌ not in the image yet (branch `audio/alsa-usb` moves the desktop session; needs its own test) |

## How it is wired

From the RX-113 DSDT (`\_SB.ADSP.SLM1.ADCM.AUDD` and its `\_SB.PEP0` power
table), confirmed on the tablet:

- SLIMbus NGD controller at `0xfe12f000`, owned by the ADSP; the codec's two
  SLIMbus functions enumerate as `217:a0:0:0` (interface) and `217:a0:1:0`
  (registers), WCD9320 id `0x0102`/`0x0001`.
- Codec reset TLMM 63, interrupt TLMM 72, supplies PM8941 S1/S2/S3/L1. The
  codec runs on its internal RC oscillator; the DIV_CLK1 MCLK path is
  described but not needed for playback.
- **Speakers:** codec LINEOUT1 (left, RX3) and LINEOUT2 (right, RX5) feed an
  analog amplifier enabled by **PM8841 MPP1**. That is the extra pin in the
  codec's ACPI `_CRS`, `\_SB.PM02` pin `0x500`: PM02 is the PM8841 (SPMI
  slave 4, four MPPs at peripheral `0xa0`), and pins are numbered
  `peripheral * 8 + irq`. By ear: sound only with MPP1 high, and only from
  LINEOUT1/2; LINEOUT3/4 and the codec's class-D `SPK_OUT` are silent.
  The card's `Speakers` DAPM widget drives MPP1 (`speaker-enable-gpios`).

## Firmware

The ADSP needs the **updated** `qcadsp8974.mbn` (Q6 build of 2013-09-24) that
Windows Update installs. Copy it from your running Windows:

```
C:\Windows\System32\DriverStore\FileRepository\qcadsp8974.inf_arm_*\qcadsp8974.mbn
```

The factory copy in the recovery image (`install.esd`, Q6 build of
2013-08-22) is rejected by TrustZone (`remoteproc remoteproc0: can't start
rproc adsp: -5`), so `--esd` alone does not provide it. Then:

```
./build.sh firmware --esd /path/to/install.esd --adsp /path/to/qcadsp8974.mbn
```

This splits it into `firmware/out/adsp/adsp.mdt` + `adsp.bNN` (checked
against `firmware/SHA256SUMS.rx113-adsp`), and the root filesystem build puts
them in `/usr/lib/firmware`. Without it everything else works and the card
simply does not appear.

## Boot sequence

1. The kernel's boot-time ADSP start fails (the firmware is not in the 7 MiB
   boot initramfs). This is expected: `Direct firmware load for adsp.mdt
   failed with error -2`.
2. `lumia-adsp.service` starts the ADSP from the SD root. This also orders it
   after the built-in SLIMbus NGD driver, which only starts its controller on
   the ADSP's power-up event. If the ADSP is running but SLIMbus is down, the
   script restarts it once.
3. SLIMbus enumerates the codec, `wcd9320.ko` initialises it, and the
   `Lumia2520` card registers.
4. `80-lumia-audio.rules` runs `lumia-audio-defaults` on the card: the Q6
   routes (MultiMedia1 → SLIMBUS_0_RX, SLIMBUS_0_TX → MultiMedia2), 0 dB
   digital gain, `Lineout Volume` 16 of 20, speakers on.

DAPM powers the codec path and the amplifier only while a stream runs.
Restarting the ADSP (`echo stop`/`start` on its remoteproc) tears the card
down and brings it back, defaults included.

## Controls

- `Lineout Volume` (0–20, 20 loudest): speaker gain. `RX3`/`RX5 Digital
  Volume` (84 = 0 dB) are the per-channel digital gains.
- `Speakers Switch`, `Headphones Switch` (the jack drives both), `Handset Mic
  Switch`.
- `lumia-audio-probe OUTPUT` plays a tone on one output while recording the
  mic and prints the 1 kHz level against silence.
