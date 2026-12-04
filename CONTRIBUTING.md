# Contributing

Thanks for helping with Linux on the Nokia Lumia 2520. This is a one-device
port, so reports from other RX-113 units are especially useful.

## Reporting a problem

Open an issue with:

- what you ran and what happened, step by step;
- the release or commit you built (`git describe --always`) and
  `/etc/lumia-build` from the tablet;
- the relevant log: `dmesg`, `journalctl -b`, or a photo of the screen if
  the boot stops before Linux userspace;
- your tablet's model (RX-113, Wi-Fi only or LTE) and modem firmware version
  if the problem concerns LTE.

Remove personal data before posting: Wi-Fi names and passwords, APN
credentials, IMEI/ICCID/IMSI, phone numbers, MAC and IP addresses.

**Never attach firmware files** (`firmware/out`, `/usr/lib/firmware/qcom/...`)
or images you built: they contain firmware owned by Microsoft/Nokia and
Qualcomm that this project cannot redistribute.

## Sending changes

1. Fork, branch, and keep each commit to one logical change.
2. Build what you changed (`./build.sh <step>`, see `./build.sh help`) and
   say in the pull request how you tested it: built only, or booted on a
   tablet (and which features you checked).
3. Commit messages: a short subject in the style of the area you touch
   (`kernel: ...`, `rootfs: ...`, `boot: ...`), a body explaining why.
4. Sign off your commits (`git commit -s`), certifying the
   [Developer Certificate of Origin](https://developercertificate.org/).

### Kernel patches

The kernel lives as a patch series in `kernel/patches/` on top of the
release named in `kernel/SERIES`. To change it:

1. `./build.sh kernel` once, then work in a git tree of that release with
   the series applied (`git am kernel/patches/*.patch`).
2. Follow the kernel's own rules: `scripts/checkpatch.pl --strict`,
   `make dtbs_check` for device tree changes, one change per patch, the
   subsystem's subject prefix.
3. If you modify someone else's patch, keep their authorship and
   Signed-off-by and add a note such as `[yourname: what changed]` before
   your own Signed-off-by. Never add a Signed-off-by for another person.
4. Regenerate the series with `git format-patch --no-signature` and update
   the `tree:` line in `kernel/SERIES` (`git rev-parse 'HEAD^{tree}'`).

Workarounds that only make sense on this device or a test bench go at the
end of the series with a `[DEVICE-LOCAL]` subject tag.

## Licence

By contributing you agree that your work is distributed under the licence
of the files you change: GPL-2.0 for this repository's scripts and
documentation (see [LICENSE](LICENSE)), and the upstream licence for
patches to other projects ([THIRD-PARTY.md](THIRD-PARTY.md)).
