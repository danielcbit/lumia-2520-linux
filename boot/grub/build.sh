#!/bin/bash
# Build boot.efi: GRUB 2.12 (arm-efi) with the Lumia 2520 patch and an
# embedded configuration that boots /zImage + /rx113.dtb from the ESP with no
# keyboard input (GRUB cannot read the NanoKVM/USB keyboard on this firmware).
#
# Runs inside the builder container (see ../../build.sh). Output: out/boot.efi
set -euo pipefail
REPO=${REPO:-/src}
OUT=${OUT:-$REPO/out}
WORK=${WORK:-$REPO/work}
GRUB=grub-2.12
SHA256=f3c97391f7c4eaa677a78e090c7e97e6dc47b16f655f04683ebd37bef7fe0faa
CMDLINE=${CMDLINE:-$(cat "$REPO/boot/grub/cmdline")}
SRC=$WORK/$GRUB
B=$SRC/build-arm

mkdir -p "$WORK" "$OUT"
if [ ! -x "$B/grub-mkimage" ]; then
	[ -f "$WORK/$GRUB.tar.xz" ] || curl -fL --retry 3 -o "$WORK/$GRUB.tar.xz" "https://ftp.gnu.org/gnu/grub/$GRUB.tar.xz"
	echo "$SHA256  $WORK/$GRUB.tar.xz" | sha256sum -c -
	rm -rf "$SRC" && tar -xf "$WORK/$GRUB.tar.xz" -C "$WORK"
	patch -d "$SRC" -p1 < "$REPO/boot/grub/0001-grub-2.12-msm8974-lumia.patch"
	# The 2.12 release tarball lacks this generated file.
	[ -f "$SRC/grub-core/extra_deps.lst" ] || : > "$SRC/grub-core/extra_deps.lst"
	mkdir -p "$B" && cd "$B"
	../configure --target=arm-none-eabi --with-platform=efi --disable-werror --disable-nls \
		--disable-grub-mkfont --disable-grub-emu-usb --disable-grub-emu-pci \
		TARGET_CC=arm-none-eabi-gcc TARGET_OBJCOPY=arm-none-eabi-objcopy \
		TARGET_STRIP=arm-none-eabi-strip TARGET_NM=arm-none-eabi-nm \
		TARGET_RANLIB=arm-none-eabi-ranlib >configure.log 2>&1 \
		|| { tail -30 configure.log; exit 1; }
	make -j"${JOBS:-$(nproc)}" >make.log 2>&1 || { tail -30 make.log; exit 1; }
fi

sed "s|@CMDLINE@|$CMDLINE|" "$REPO/boot/grub/autoboot.cfg" > "$WORK/autoboot.cfg"
"$B/grub-script-check" "$WORK/autoboot.cfg"
"$B/grub-script-check" "$REPO/boot/grub/early.cfg"
python3 "$REPO/boot/grub/mkmemdisk.py" "$WORK/memdisk.tar" "$WORK/autoboot.cfg"

MODS="disk memdisk tar part_gpt part_msdos fat exfat ext2 normal linux fdt search search_fs_file
search_label echo test true configfile ls cat boot gettext halt"
# shellcheck disable=SC2086
"$B/grub-mkimage" -O arm-efi -d "$B/grub-core" -m "$WORK/memdisk.tar" -p '(memdisk)/boot/grub' \
	-c "$REPO/boot/grub/early.cfg" -o "$OUT/boot.efi" $MODS
echo "kernel command line: $CMDLINE"
sha256sum "$OUT/boot.efi"
# With the default command line this reproduces the hardware-tested boot.efi.
TESTED=1694e184d823058f54489cf6d90fc07820f4c382d85f4086af1be448868a31ed
[ "$(sha256sum "$OUT/boot.efi" | cut -d' ' -f1)" = "$TESTED" ] && echo "identical to the tested boot.efi" || true
