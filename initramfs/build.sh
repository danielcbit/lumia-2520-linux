#!/bin/bash
# Assemble the rescue initramfs that is embedded in the kernel (out/initramfs).
#
# Contents: the scripts in initramfs/rootfs, BusyBox (Debian busybox-static),
# Dropbear and its library closure (Debian armhf), a static minimal
# wpa_supplicant/wpa_cli built here from wpa_supplicant 2.10, the wireless
# regulatory database, and - only if present in firmware/out - the AR6004
# WLAN firmware. Optional: AUTHORIZED_KEYS=<file> enables SSH (key only).
#
# Runs inside the builder container (see ../build.sh).
set -euo pipefail
REPO=${REPO:-/src}
OUT=${OUT:-$REPO/out}
WORK=${WORK:-$REPO/work}
ROOT=$OUT/initramfs
DEBS=$WORK/initramfs-debs
WPA_VER=2.10
WPA_SHA256=20df7ae5154b3830355f8ab4269123a87affdea59fe74fe9292a91d0d7e17b2f
FW=$REPO/firmware/out

mkdir -p "$WORK" "$DEBS"
rm -rf "$ROOT"
cp -a "$REPO/initramfs/rootfs" "$ROOT"
mkdir -p "$ROOT"/{bin,sbin,dev,proc,sys,run,tmp,newroot,root,lib/firmware} "$ROOT/lib/arm-linux-gnueabihf"
chmod 700 "$ROOT/root"

# --- Debian armhf packages (bookworm, as in the published rescue image) ---
cd "$DEBS"
apt-get update -qq
apt-get download -q busybox-static:armhf dropbear-bin:armhf libtomcrypt1:armhf \
	libtommath1:armhf libgmp10:armhf libcrypt1:armhf zlib1g:armhf libc6:armhf wireless-regdb >/dev/null
for d in *.deb; do dpkg-deb -x "$d" "$DEBS/x"; done
cp "$DEBS/x/bin/busybox" "$ROOT/bin/busybox"
ln -sf busybox "$ROOT/bin/sh"
cp "$DEBS/x/usr/sbin/dropbear" "$ROOT/sbin/dropbear"
cp "$DEBS/x/usr/bin/dropbearkey" "$ROOT/sbin/dropbearkey"
for l in libtomcrypt.so.1 libtommath.so.1 libgmp.so.10 libz.so.1 libcrypt.so.1 \
	 libc.so.6 libnss_files.so.2 libnss_dns.so.2; do
	src=$(find "$DEBS/x" -name "$l" | head -n1)
	[ -n "$src" ] || { echo "missing $l" >&2; exit 1; }
	cp -L "$src" "$ROOT/lib/arm-linux-gnueabihf/$l"
done
cp -L "$(find "$DEBS/x" -name ld-linux-armhf.so.3 | head -n1)" "$ROOT/lib/ld-linux-armhf.so.3"
# Debian ships both signatures behind update-alternatives; a mainline kernel
# trusts the upstream (wireless-regdb maintainer) key.
REGDB=$(dirname "$(find "$DEBS/x" -name regulatory.db-upstream | head -n1)")
cp "$REGDB/regulatory.db-upstream" "$ROOT/lib/firmware/regulatory.db"
cp "$REGDB/regulatory.db.p7s-upstream" "$ROOT/lib/firmware/regulatory.db.p7s"
dpkg-deb -f "$(ls busybox-static_*.deb)" Package Version Architecture > "$ROOT/etc/busybox-package.txt"

# --- static minimal wpa_supplicant (WPA2-PSK, nl80211, internal crypto) ---
WPA=$WORK/wpa_supplicant-$WPA_VER
if [ ! -x "$WPA/wpa_supplicant/wpa_supplicant" ]; then
	[ -f "$WORK/wpa_supplicant-$WPA_VER.tar.gz" ] || \
		curl -fL --retry 3 -o "$WORK/wpa_supplicant-$WPA_VER.tar.gz" "https://w1.fi/releases/wpa_supplicant-$WPA_VER.tar.gz"
	echo "$WPA_SHA256  $WORK/wpa_supplicant-$WPA_VER.tar.gz" | sha256sum -c -
	rm -rf "$WPA" && tar -xzf "$WORK/wpa_supplicant-$WPA_VER.tar.gz" -C "$WORK"
	cp "$REPO/initramfs/wpa_supplicant.config" "$WPA/wpa_supplicant/.config"
	PKG_CONFIG_LIBDIR=/usr/lib/arm-linux-gnueabihf/pkgconfig:/usr/share/pkgconfig \
		make -C "$WPA/wpa_supplicant" -j"$(nproc)" wpa_supplicant wpa_cli >/dev/null
fi
install -m 0755 "$WPA/wpa_supplicant/wpa_supplicant" "$WPA/wpa_supplicant/wpa_cli" "$ROOT/sbin/"
arm-linux-gnueabihf-strip "$ROOT/sbin/wpa_supplicant" "$ROOT/sbin/wpa_cli"

# --- identity and access ---
printf 'NAME="Lumia 2520 rescue (Debian-packaged BusyBox)"\nID=lumia-rescue\nPRETTY_NAME="Lumia 2520 armhf RAM rescue"\n' > "$ROOT/etc/os-release"
echo 'root:*:0:0:99999:7:::' > "$ROOT/etc/shadow"; chmod 600 "$ROOT/etc/shadow"
if [ -n "${AUTHORIZED_KEYS:-}" ]; then
	mkdir -p "$ROOT/root/.ssh" && chmod 700 "$ROOT/root/.ssh"
	install -m 0600 "$AUTHORIZED_KEYS" "$ROOT/root/.ssh/authorized_keys"
	echo "SSH enabled with $(grep -c . "$AUTHORIZED_KEYS") key(s)"
else
	echo "no AUTHORIZED_KEYS: rescue SSH stays disabled (console only)"
fi

# --- WLAN firmware (never part of this repository; see firmware/README.md) ---
if [ -f "$FW/ath6k/AR6004/hw3.0/fw-5.bin" ]; then
	mkdir -p "$ROOT/lib/firmware/ath6k/AR6004"
	cp -a "$FW/ath6k/AR6004/hw3.0" "$ROOT/lib/firmware/ath6k/AR6004/"
	[ -d "$FW/ath6k/AR6004/hw1.3" ] && cp -a "$FW/ath6k/AR6004/hw1.3" "$ROOT/lib/firmware/ath6k/AR6004/"
	echo "AR6004 firmware included"
else
	echo "WARNING: firmware/out has no AR6004 firmware; the rescue system will have no WLAN" >&2
fi

chmod 755 "$ROOT/init" "$ROOT"/sbin/*
echo "initramfs root: $ROOT ($(du -sh "$ROOT" | cut -f1))"
