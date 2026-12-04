#!/bin/bash
# Build the Lumia 2520 Linux images. Requires Docker (with arm/v7 emulation
# for the root filesystem: Docker Desktop has it, on Linux install
# qemu-user-static / binfmt).
#
#   ./build.sh firmware SRC   collect firmware into firmware/out (see firmware/README.md)
#   ./build.sh initramfs      rescue initramfs root   -> out/initramfs/
#   ./build.sh kernel         zImage, DTB, modules    -> out/
#   ./build.sh grub           GRUB arm-efi loader     -> out/boot.efi
#   ./build.sh shim           Windows boot shim       -> out/bootproof-unsigned.efi
#   ./build.sh mm             patched ModemManager    -> out/debs/
#   ./build.sh rootfs         Debian 13 armhf rootfs  -> out/rootfs-*.tar.zst
#   ./build.sh esp            files to copy to the tablet -> out/esp/
#   ./build.sh all            initramfs kernel grub shim mm rootfs esp
#
# Environment: AUTHORIZED_KEYS=<file> enables key-only SSH in the rescue
# system and for root on the SD system. JOBS=<n> limits parallelism.
# Container build trees live in the Docker volume "lumia-2520-work"
# (a bind mount is too slow, and on macOS runs out of file handles);
# remove it with: docker volume rm lumia-2520-work
set -euo pipefail
cd "$(dirname "$0")"
REPO=$PWD
IMG=lumia-2520-builder
mkdir -p out work

builder() {
	docker image inspect "$IMG" >/dev/null 2>&1 || docker build --pull -t "$IMG" -f docker/builder.Dockerfile docker
	local keys=()
	if [ -n "${AUTHORIZED_KEYS:-}" ]; then
		keys=(-v "$(cd "$(dirname "$AUTHORIZED_KEYS")" && pwd)/$(basename "$AUTHORIZED_KEYS"):/keys:ro" -e AUTHORIZED_KEYS=/keys)
	fi
	docker run --rm -v "$REPO:/src" -v lumia-2520-work:/src/work ${keys[@]+"${keys[@]}"} -e JOBS="${JOBS:-}" "$IMG" "$@"
}

esp() {
	local f
	for f in bootproof.efi boot.efi zImage rx113.dtb; do
		[ -f "out/$f" ] || { echo "missing out/$f (bootproof.efi needs boot/make-test-cert.sh + ./build.sh shim)" >&2; exit 1; }
	done
	rm -rf out/esp && mkdir -p out/esp
	cp out/bootproof.efi out/boot.efi out/zImage out/rx113.dtb boot/windows/*.ps1 out/esp/
	( cd out/esp && python3 -c 'import hashlib,sys
for f in sys.argv[1:]: print(hashlib.sha256(open(f,"rb").read()).hexdigest()+"  "+f)' bootproof.efi boot.efi zImage rx113.dtb > SHA256SUMS )
	echo "copy out/esp/ to the tablet and run install-linux.ps1 (docs/INSTALL.md)"; cat out/esp/SHA256SUMS
}

step() {
	case "$1" in
	firmware)  shift; firmware/fetch-firmware.sh "$@" ;;
	initramfs) builder bash /src/initramfs/build.sh ;;
	kernel)    builder bash /src/kernel/build.sh ;;
	grub)      builder bash /src/boot/grub/build.sh ;;
	shim)      builder bash /src/boot/shim/build.sh ;;
	mm)        userspace/modemmanager/build.sh ;;
	rootfs)    rootfs/build.sh ;;
	esp)       esp ;;
	all)       for s in initramfs kernel grub shim mm rootfs esp; do step "$s"; done ;;
	*)         awk 'NR>1 && !/^#/{exit} NR>1{sub(/^# ?/,""); print}' "$0"; exit 1 ;;
	esac
}
step "${1:-help}" "${@:2}"
