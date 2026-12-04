# Boot chain

```
UEFI firmware (Secure Boot on; LoadImage only accepts db-signed images)
 └ \EFI\Microsoft\Boot\bootmgfw.efi       Microsoft-signed, unchanged
    └ Windows Boot Manager, test signing on (Golden Key policy)
       └ BCD entry "Linux" (osloader, testsigning/nointegritychecks/isolatedcontext)
          └ S:\bootproof.efi              boot/shim: boot application, test-signed
             └ S:\boot.efi                boot/grub: GRUB 2.12, mapped by the shim
                └ S:\zImage + S:\rx113.dtb
                   └ rescue initramfs (embedded) ─ switch_root ─ microSD Debian 13
```

## Windows Boot Manager → shim

bootmgr starts `bootproof.efi` as a Windows boot application (PE machine
0x1c4 ARMNT, subsystem 16, page-aligned sections, real base relocations,
image base 0x400000). The application entry runs in bootmgr's own MMU
context. imbushuo's `BlApplicationEntry`/`Context.c` switch back to the
firmware context (TTBR0, SCTLR, VBAR and TPIDRPRW from the boot
application parameters) before any EFI call. Both are compiled unchanged.

`EFIApp2520.c` then reads `\boot.efi` from the ESP. It does not call
`LoadImage`: the firmware answers `EFI_SECURITY_VIOLATION` (0x8000001A) even
for an image test-signed with the certificate bootmgr accepted. Instead the
shim:

1. copies the PE headers and sections into `EfiLoaderCode` memory and
   applies the HIGHLOW base relocations,
2. cleans the D-cache to PoU and invalidates the I-cache,
3. installs a fabricated `EFI_LOADED_IMAGE_PROTOCOL` (device handle and
   file path of the ESP) on a new handle,
4. calls the entry point with (handle, system table).

It also prints the EFI conventional memory map, which the DT memory
reservations were derived from.

`./build.sh shim` (LLVM 23) produces the tested shim's code exactly; only the
PE timestamp and checksum differ. `boot/shim/test_entry.py` (needs `pefile`
and `unicorn`) checks the PE layout and emulates the Thumb entry through the
context switch to the payload call.

## GRUB

`boot/grub/0001-grub-2.12-msm8974-lumia.patch`:

- **Secure Boot lockdown off.** GRUB reads `SecureBoot=1` from the firmware
  and would refuse `linux`/`devicetree`.
- **Raw zImage loader.** GRUB's arm-efi `linux` command boots an EFI-stub
  kernel through `LoadImage`, which hits the same signature wall. The patch
  instead reserves a fixed arena (0x02000000, 34 MiB), copies the zImage to
  0x03a00000 and the DTB (with `bootargs` and
  `linux,usable-memory-range = <0x02000000 ...>`) to 0x04200000, exits boot
  services, disables the MMU and caches with a clean, and enters the zImage
  with r0=0, r1=~0, r2=DTB. The kernel's AUTO_ZRELADDR then places itself
  at 0x02008000. The arena leaves 8 MiB for the zImage plus 1 MiB of
  workspace, hence the **7 MiB zImage limit**.
- **No keyboard.** GRUB reads the firmware's ConIn, which does not see USB
  keyboards on this tablet. The configuration is embedded (memdisk) and
  boots without input. Messages are printed with the `EARLYFIX:` prefix.

`./build.sh grub` with the default command line reproduces the tested
`boot.efi` bit for bit (SHA-256 `1694e184...31ed`).

## Kernel

- 2 GiB of RAM at 0, with the UEFI framebuffer (0x00400000, 8 MiB), the
  Parking Protocol mailboxes (0x00301000, 4 pages) and 0x07f00000-0x07ffffff
  reserved. That last range is not conventional memory in the UEFI map:
  SDHCI DMA into it fails with ADMA errors, and a filesystem then goes
  read-only.
- CPUs 1-3 are woken through their Parking Protocol mailboxes (patch 16).
  They cannot be offlined, because there is no way back into the firmware
  loop.

## Rescue initramfs and SD root

`/init` (initramfs/rootfs) runs `/sbin/lumia-sdroot`, which mounts the SD
card's `LUMIA-DATA` partition and decides:

- `lumia/boot-once` (consumed), else `lumia/boot-default`: `sd` or `rescue`
- `lumia/sd-tries`: counts SD attempts. The SD system's
  `lumia-boot-ok.service` resets it, and two failed attempts force the
  rescue system.

For `sd` it mounts `lumia-root` read-only on `/newroot`, checks it, and
`/init` does `switch_root`. Otherwise the rescue system starts: BusyBox,
WLAN power-up (`wlan-start`), USB networking to a NanoKVM (`nanokvm-net`),
and Dropbear SSH when an authorized key was built in. Every decision is
logged to `LUMIA-DATA:/lumia/`.

## Arming a boot from Windows

`boot-linux-once.ps1` uses `bcdedit /bootsequence` (one-shot) and leaves
the default on Windows, so a hung Linux boot returns to Windows after the
next reset. The scripts are Constrained-Language-Mode safe: no .NET method
calls, only cmdlets and `bcdedit`/`mountvol`/`shutdown`.
