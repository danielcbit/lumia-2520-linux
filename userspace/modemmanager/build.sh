#!/bin/bash
# Build the patched ModemManager .debs for the root filesystem.
#
# Debian 13's modemmanager 1.24.0 plus 0001-rx113-qmi-ctl-data-format-and-sio-bind.patch,
# rebuilt as an armhf package inside an arm/v7 Debian container (slow under
# emulation: expect 30-90 minutes). Output: out/debs/{modemmanager,libmm-glib0}_*+rx113.2_armhf.deb
#
# The patch adds three opt-in udev properties used by rootfs/tools/mm/78-rx113-mm.rules:
#   ID_MM_QMI_CTL_DATA_FORMAT  set the link layer only via QMI CTL (not WDA)
#   ID_MM_QMI_SIO_PORT         WDS Bind Data Port to this SIO port (0x0E04)
#   ID_MM_QMI_DIRECT_OPEN      open the QMI port directly (no qmi-proxy) and CTL-sync it
set -euo pipefail
cd "$(dirname "$0")/../.."
REPO=$PWD
MM_VERSION=${MM_VERSION:-1.24.0-1+deb13u1}
mkdir -p out/debs
docker run --rm --platform linux/arm/v7 -v "$REPO:/src" -e MM_VERSION="$MM_VERSION" debian:trixie bash -euc '
	export DEBIAN_FRONTEND=noninteractive
	sed -i "s/^Types: deb$/Types: deb deb-src/" /etc/apt/sources.list.d/debian.sources
	apt-get update -qq
	apt-get install -y -qq --no-install-recommends build-essential devscripts fakeroot dpkg-dev quilt ca-certificates >/dev/null
	mkdir -p /b && cd /b
	apt-get source -qq "modemmanager=$MM_VERSION"
	apt-get build-dep -y -qq "modemmanager=$MM_VERSION" >/dev/null
	cd modemmanager-*/
	cp /src/userspace/modemmanager/0001-rx113-qmi-ctl-data-format-and-sio-bind.patch debian/patches/rx113-qmi-ctl-data-format-and-sio-bind.patch
	echo rx113-qmi-ctl-data-format-and-sio-bind.patch >> debian/patches/series
	QUILT_PATCHES=debian/patches quilt push -a -q
	DEBFULLNAME="lumia-2520-linux" DEBEMAIL="build@localhost" \
		dch -v "${MM_VERSION}+rx113.2" -D trixie "RX-113: QMI CTL data format, SIO data-port bind, direct QMI open (udev opt-in)."
	DEB_BUILD_OPTIONS="nocheck parallel=$(nproc)" dpkg-buildpackage -b -uc -us >/b/build.log 2>&1 || { tail -40 /b/build.log; exit 1; }
	cp ../modemmanager_*+rx113.2_armhf.deb ../libmm-glib0_*+rx113.2_armhf.deb /src/out/debs/
'
ls -la out/debs/
