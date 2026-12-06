# Installing Linux on the Lumia 2520

Windows RT stays installed and remains the default boot entry. Linux gets
its own entry in the Windows Boot Manager menu, its boot files live on the
EFI system partition (ESP), and its root filesystem lives on a microSD card.
Nothing on the eMMC is changed apart from four files on the ESP and one BCD
entry.

## 1. Precondition: test signing in Windows Boot Manager

Windows Boot Manager only starts the Linux shim when test signing is
enabled in `{bootmgr}`. On Windows RT that needs the leaked Secure Boot debug
policy ("Golden Key", MS16-094). UEFI Secure Boot itself stays on.

The unit this port was developed on already had the policy installed, so no
unlock procedure was tested as part of this project. For the procedure, see
the [Windows RT devices guide](https://windows-rt-devices.gitbook.io/) (Golden
Keys section) and the
[original write-up](https://rol.im/securegoldenkeyboot/). Microsoft updates
from late 2016 revoke the policy on Qualcomm RT devices. Do not install
updates on a tablet you want to unlock.

Check from an elevated command prompt on the tablet:

```
bcdedit /enum {bootmgr}
```

The output must contain `testsigning Yes`. The desktop also shows a "Test
Mode" watermark.

## 2. Collect the firmware

The modem firmware is not redistributable. Take it from your own tablet's
recovery image, `\RecoveryImage\install.esd` on its NTFS recovery partition.
That partition is readable even when C: is BitLocker-encrypted. Copy the file
to the build machine, then:

```
./build.sh firmware --esd /path/to/install.esd
```

For internal audio, add `--adsp /path/to/qcadsp8974.mbn`: the updated audio
DSP firmware from your running Windows, not the recovery image's (see
[AUDIO.md](AUDIO.md#firmware)).

This downloads the AR6004 WLAN firmware from
[qca/ath6kl-firmware](https://github.com/qca/ath6kl-firmware) (pinned commit
and SHA-256), extracts `qcdsp1v28974.mbn` and `qcdsp28974.mbn` with wimlib,
and splits them into `mba.b00` and `modem.mdt`/`modem.bNN` under
`firmware/out`. GPU firmware comes from Debian's `firmware-qcom-soc` package
in the root filesystem.

Without the modem firmware everything except LTE still works:
`./build.sh firmware --wlan-only`.

## 3. Build

Needs Docker. The root filesystem is built for arm/v7 under emulation:
Docker Desktop includes it; on a Linux host install `qemu-user-static` and
`binfmt-support`.

```
export AUTHORIZED_KEYS=~/.ssh/id_ed25519.pub   # optional: key-only SSH as root
boot/make-test-cert.sh                          # once: local key that signs the shim
./build.sh all
```

| Step | Output |
|---|---|
| `initramfs` | `out/initramfs/` (embedded into the kernel) |
| `kernel` | `out/zImage`, `out/rx113.dtb`, `out/modules-7.3.7.tar.zst` |
| `grub` | `out/boot.efi` |
| `shim` | `out/bootproof.efi` (signed with `boot/signing/`) |
| `mm` | `out/debs/*.deb` (built under arm/v7 emulation) |
| `rootfs` | `out/rootfs-*.tar.zst` (built under arm/v7 emulation) |
| `esp` | `out/esp/`, the files for the tablet |

On an 8-core Apple silicon Mac the whole chain takes about 30 minutes, most
of it spent in `mm` and `rootfs`. x86 hosts emulate arm/v7 more slowly.

`boot.efi` cannot load a zImage larger than 7 MiB. `kernel/build.sh` refuses
to produce one.

## 4. Write the microSD card

On a Linux PC, as root. This erases the card:

```
rootfs/write-sdcard.sh /dev/sdX out/rootfs-*.tar.zst
```

It creates `LUMIA-DATA` (FAT32, 1 GiB, boot flags and logs) and `lumia-root`
(ext4) and sets `lumia/boot-default` to `sd`.

## 5. Install the boot files on the tablet

`./build.sh esp` collects everything the tablet needs into `out/esp/`:
`bootproof.efi`, `boot.efi`, `zImage`, `rx113.dtb`, `SHA256SUMS`,
`install-linux.ps1` and `boot-linux-once.ps1`. Copy that folder to the
tablet (USB stick, network share).
Then, in an elevated PowerShell on the tablet:

```
powershell -ExecutionPolicy Bypass -File install-linux.ps1
```

The script checks the hashes, backs up any previous Linux files to
`C:\LumiaLinuxBootBackups\`, copies the payload to the ESP with read-back,
and creates the boot entry "Linux" with Windows as the default and a
30-second menu timeout. It works in Windows RT's Constrained Language Mode
and needs English `bcdedit` output.

## 6. Boot

Pick **Linux** in the boot menu, or arm a single Linux boot from Windows:

```
powershell -ExecutionPolicy Bypass -File boot-linux-once.ps1
```

A failed or hung Linux boot returns to Windows on the next reset.

The kernel first runs the embedded rescue system, which mounts `LUMIA-DATA`
and reads `lumia/boot-default` (`sd` or `rescue`), `lumia/boot-once`
(consumed) and `lumia/sd-tries`. After two SD boots that never reach
`lumia-boot-ok.service` it falls back to the rescue system. The rescue
system has a console shell, USB-network SSH (with `AUTHORIZED_KEYS`),
`lumia-wifi-rescue SSID`, and `lumia-sd-install` for reinstalling the card.

## 7. First setup on the SD system

The console (tty1) logs in as root. The labwc desktop runs as user `lumia`.

```
lumia-wifi-setup "My Network"     # asks for the passphrase
lumia-lte-setup internet.example  # your carrier's APN; needs modem firmware
```

LTE comes up through ModemManager; `wwan0` gets route metric 700, so Wi-Fi
stays the preferred route. `mmcli -L`, `nmcli device status` and
`journalctl -u rx113-lte` show the state.

## Security notes

- tty1 logs in as root automatically, and user `lumia` has passwordless
  sudo: anyone holding the tablet is root. Remove
  `/etc/systemd/system/getty@tty1.service.d/autologin.conf` and
  `/etc/sudoers.d/10-lumia` and set passwords if that matters to you.
- SSH accepts keys only (`PermitRootLogin prohibit-password`). Without
  `AUTHORIZED_KEYS` nobody can log in over SSH.
- The signing key in `boot/signing/` only matters to your own tablet. Keep it
  out of version control (it is gitignored).

## Removing Linux

In an elevated command prompt on the tablet: `bcdedit /delete
{a1b2c3d4-e5f6-7890-abcd-ef1234567890}`, then `mountvol S: /S` and delete
`S:\bootproof.efi`, `S:\boot.efi`, `S:\zImage` and `S:\rx113.dtb`.
