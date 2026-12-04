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
#   ./build.sh all            initramfs kernel grub shim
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

step() {
	case "$1" in
	firmware)  shift; firmware/fetch-firmware.sh "$@" ;;
	initramfs) builder bash /src/initramfs/build.sh ;;
	kernel)    builder bash /src/kernel/build.sh ;;
	grub)      builder bash /src/boot/grub/build.sh ;;
	shim)      builder bash /src/boot/shim/build.sh ;;
	all)       for s in initramfs kernel grub shim; do step "$s"; done ;;
	*)         awk 'NR>1 && !/^#/{exit} NR>1{sub(/^# ?/,""); print}' "$0"; exit 1 ;;
	esac
}
step "${1:-help}" "${@:2}"
