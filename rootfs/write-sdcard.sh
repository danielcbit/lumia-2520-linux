#!/bin/bash
# write-sdcard.sh DEVICE ROOTFS.tar.zst - partition a microSD card for the
# Lumia 2520 and unpack the root filesystem onto it (run on a Linux PC, as root).
#
#   p1  FAT32 "LUMIA-DATA" 1 GiB   boot flags (lumia/boot-default, boot-once,
#                                   sd-tries) and boot logs, read by the rescue initramfs
#   p2  ext4  "lumia-root"  rest    Debian root filesystem
#
# ERASES THE WHOLE DEVICE. Alternatively, lumia-sd-install in the rescue
# system does the same on the tablet itself, streaming from an HTTP server.
set -euo pipefail
DEV=${1:?usage: write-sdcard.sh /dev/sdX rootfs.tar.zst}
TARBALL=${2:?usage: write-sdcard.sh /dev/sdX rootfs.tar.zst}
[ "$(id -u)" = 0 ] || { echo "run as root" >&2; exit 1; }
[ -b "$DEV" ] || { echo "$DEV is not a block device" >&2; exit 1; }
[ -f "$TARBALL" ] || { echo "$TARBALL not found" >&2; exit 1; }
if grep -q "^$DEV" /proc/mounts; then echo "$DEV is mounted" >&2; exit 1; fi
lsblk -o NAME,SIZE,MODEL,TRAN,RM "$DEV"
read -r -p "Erase $DEV and install? Type the device name again: " again
[ "$again" = "$DEV" ] || { echo "aborted"; exit 1; }

part() { case "$DEV" in *[0-9]) echo "${DEV}p$1" ;; *) echo "$DEV$1" ;; esac; }
sfdisk --wipe always --wipe-partitions always "$DEV" <<EOF
label: gpt
size=1GiB, type=EBD0A0A2-B9E5-4433-87C0-68B6B72699C7, name="LUMIA-DATA"
type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="lumia-root"
EOF
partprobe "$DEV" 2>/dev/null || blockdev --rereadpt "$DEV"; udevadm settle 2>/dev/null || true
for _ in $(seq 50); do [ -b "$(part 1)" ] && [ -b "$(part 2)" ] && break; sleep 0.2; done
[ -b "$(part 2)" ] || { echo "partitions $(part 1) $(part 2) did not appear" >&2; exit 1; }
mkfs.fat -F 32 -n LUMIA-DATA "$(part 1)"
mkfs.ext4 -F -q -L lumia-root "$(part 2)"

M=$(mktemp -d); trap 'umount "$M" 2>/dev/null || true; rmdir "$M"' EXIT
mount "$(part 2)" "$M"
zstd -dc "$TARBALL" | tar -x -p --numeric-owner --keep-directory-symlink -C "$M"
rm -f "$M/etc/resolv.conf"; ln -s ../run/systemd/resolve/stub-resolv.conf "$M/etc/resolv.conf"
# docker manages hostname/hosts during the build, so the exported files are empty
echo lumia2520 > "$M/etc/hostname"
printf '127.0.0.1\tlocalhost\n127.0.1.1\tlumia2520\n' > "$M/etc/hosts"
: > "$M/etc/machine-id"
ls "$M/usr/lib/modules"
umount "$M"
mount "$(part 1)" "$M"
mkdir -p "$M/lumia"
echo sd > "$M/lumia/boot-default"; echo 0 > "$M/lumia/sd-tries"
umount "$M"
sync
echo "done: $DEV"
