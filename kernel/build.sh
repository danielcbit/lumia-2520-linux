#!/bin/bash
# Build the Lumia 2520 kernel: Linux v7.3.7 + kernel/patches, rx113_defconfig,
# with the rescue initramfs (out/initramfs) embedded.
#
# Runs inside the builder container (see ../build.sh). Outputs in $OUT:
#   zImage, rx113.dtb, modules-<release>.tar.zst, kernel-config, BUILD-INFO
set -euo pipefail
REPO=${REPO:-/src}
OUT=${OUT:-$REPO/out}
WORK=${WORK:-$REPO/work}
LINUX_VERSION=7.3.7
LINUX_TARBALL=linux-$LINUX_VERSION.tar.xz
LINUX_URL=https://cdn.kernel.org/pub/linux/kernel/v7.x/$LINUX_TARBALL
# Tree of the patched series (git rev-parse 'HEAD^{tree}'); checked after git am.
EXPECT_TREE=$(sed -n 's/^tree: \([0-9a-f]*\).*/\1/p' "$REPO/kernel/SERIES")
ZIMAGE_MAX=$((7 * 1024 * 1024))   # boot.efi rejects larger images
JOBS=${JOBS:-$(nproc)}
# LOCALVERSION= (empty) + no LOCALVERSION_AUTO: the release is plain "7.3.7",
# as on the tested system (/lib/modules/7.3.7), independent of local commit ids.
MAKE=(make -C "$WORK/linux" O="$WORK/linux-out" ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- LOCALVERSION= -j"$JOBS")

mkdir -p "$OUT" "$WORK"
[ -d "$OUT/initramfs" ] || { echo "out/initramfs missing: run ./build.sh initramfs first" >&2; exit 1; }

if [ ! -d "$WORK/linux/.git" ]; then
	[ -f "$WORK/$LINUX_TARBALL" ] || curl -fL --retry 3 -o "$WORK/$LINUX_TARBALL" "$LINUX_URL"
	rm -rf "$WORK/linux" && mkdir -p "$WORK/linux"
	tar -xf "$WORK/$LINUX_TARBALL" -C "$WORK/linux" --strip-components=1
	git -C "$WORK/linux" init -q
	git -C "$WORK/linux" add -A
	git -C "$WORK/linux" commit -q -m "Linux $LINUX_VERSION"
	git -C "$WORK/linux" tag base
	git -C "$WORK/linux" am -q "$REPO"/kernel/patches/*.patch
fi
tree=$(git -C "$WORK/linux" rev-parse 'HEAD^{tree}')
if [ -n "$EXPECT_TREE" ] && [ "$tree" != "$EXPECT_TREE" ]; then
	echo "WARNING: patched tree $tree != expected $EXPECT_TREE" >&2
fi

cp "$REPO/kernel/rx113_defconfig" "$WORK/linux/arch/arm/configs/rx113_defconfig"
"${MAKE[@]}" rx113_defconfig
"$WORK/linux/scripts/config" --file "$WORK/linux-out/.config" \
	--set-str INITRAMFS_SOURCE "$OUT/initramfs" --disable LOCALVERSION_AUTO
"${MAKE[@]}" olddefconfig
"${MAKE[@]}" zImage dtbs modules

rel=$(cat "$WORK/linux-out/include/config/kernel.release")
zimage=$WORK/linux-out/arch/arm/boot/zImage
size=$(stat -c %s "$zimage")
if [ "$size" -gt "$ZIMAGE_MAX" ]; then
	echo "zImage is $size bytes; boot.efi accepts at most $ZIMAGE_MAX" >&2
	exit 1
fi
cp "$zimage" "$OUT/zImage"
cp "$WORK/linux-out/arch/arm/boot/dts/qcom/qcom-msm8974-nokia-rx113.dtb" "$OUT/rx113.dtb"
cp "$WORK/linux-out/.config" "$OUT/kernel-config"

rm -rf "$WORK/modroot"
"${MAKE[@]}" INSTALL_MOD_PATH="$WORK/modroot" INSTALL_MOD_STRIP=1 modules_install
rm -f "$WORK/modroot/lib/modules/$rel/build" "$WORK/modroot/lib/modules/$rel/source"
# Ship as usr/lib/modules: Debian is usrmerged (/lib -> usr/lib), and a tarball
# rooted at lib/ replaces that symlink with a real directory when extracted onto /
# (hides the dynamic loader; the SD root then fails to boot).
tar -C "$WORK/modroot" --owner=0 --group=0 --numeric-owner --transform 's,^lib,usr/lib,' -cf - lib | zstd -q -19 -T0 -o "$OUT/modules-$rel.tar.zst" -f

{
	echo "kernel: $rel"
	echo "patched-tree: $tree"
	echo "zImage-bytes: $size"
	echo "built: $(date -u +%FT%TZ)"
} > "$OUT/BUILD-INFO"
( cd "$OUT" && sha256sum zImage rx113.dtb "modules-$rel.tar.zst" ) | tee -a "$OUT/BUILD-INFO"
