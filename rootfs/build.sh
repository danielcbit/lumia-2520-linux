#!/bin/bash
# Build the SD-card root filesystem tarball (Debian 13 armhf).
# Needs: out/modules-*.tar.zst (./build.sh kernel), out/debs/*.deb
# (./build.sh mm) and optionally firmware/out (./build.sh firmware ...).
# Output: out/rootfs-<date>.tar.zst (+ .sha256). The tarball contains the
# firmware you collected: it is for your own device, do not redistribute it.
set -euo pipefail
cd "$(dirname "$0")/.."
REPO=$PWD
CTX=$REPO/work/rootfs-ctx
TAG=lumia-2520-rootfs:latest
OUTF=$REPO/out/rootfs-$(date +%Y%m%d-%H%M).tar.zst

MOD=$(ls -t out/modules-*.tar.zst 2>/dev/null | head -n1)
[ -n "$MOD" ] || { echo "no out/modules-*.tar.zst: run ./build.sh kernel" >&2; exit 1; }
ls out/debs/modemmanager_*rx113*_armhf.deb >/dev/null 2>&1 || { echo "no out/debs: run ./build.sh mm" >&2; exit 1; }

rm -rf "$CTX" && mkdir -p "$CTX"/{firmware,modules,keys,debs}
cp -a rootfs/overlay rootfs/tools rootfs/Dockerfile "$CTX/"
cp out/debs/*.deb "$CTX/debs/"
zstd -dc "$MOD" | tar -xf - -C "$CTX/modules" --strip-components=3 usr/lib/modules
if [ -d firmware/out/ath6k ]; then cp -a firmware/out/ath6k "$CTX/firmware/"; else echo "WARNING: no WLAN firmware (firmware/out/ath6k)"; fi
if [ -d firmware/out/qcom ]; then cp -a firmware/out/qcom "$CTX/firmware/"; else echo "WARNING: no modem firmware (firmware/out/qcom)"; fi
if [ -f firmware/out/adsp/adsp.mdt ]; then cp -a firmware/out/adsp/adsp.* "$CTX/firmware/"; else echo "WARNING: no audio DSP firmware (firmware/out/adsp)"; fi
[ -n "${AUTHORIZED_KEYS:-}" ] && install -m 600 "$AUTHORIZED_KEYS" "$CTX/keys/authorized_keys"

# rx113-qmi-call: static armhf binary, built with the cross compiler
docker image inspect lumia-2520-builder >/dev/null 2>&1 || docker build --pull -t lumia-2520-builder -f docker/builder.Dockerfile docker
docker run --rm -v "$CTX/tools/rx113-qmi-call:/q" lumia-2520-builder \
	arm-linux-gnueabihf-gcc -O2 -static -Wall -o /q/rx113-qmi-call /q/rx113-qmi-call.c

docker build --platform linux/arm/v7 -t "$TAG" "$CTX"
CID=$(docker create --platform linux/arm/v7 "$TAG" /bin/true)
trap 'docker rm -f "$CID" >/dev/null' EXIT
# docker export leaves /.dockerenv, which makes systemd-detect-virt report
# "docker" on the tablet and skips ConditionVirtualization=!container units.
docker export "$CID" | python3 "$REPO/rootfs/strip-dockerenv.py" | zstd -T0 -10 -q -o "$OUTF"
( cd out && sha256sum "$(basename "$OUTF")" 2>/dev/null || shasum -a 256 "$(basename "$OUTF")" ) | tee "$OUTF.sha256"
ls -la "$OUTF"
