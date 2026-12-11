#!/bin/bash
# fetch-firmware.sh - collect the proprietary firmware the Lumia 2520 needs
# into firmware/out. Nothing collected here may be committed to this
# repository: the modem firmware is Microsoft/Nokia property and must come
# from your own device.
#
#   firmware/fetch-firmware.sh --esd install.esd   # Windows recovery image (WIM)
#   firmware/fetch-firmware.sh --dir DIR           # DIR has qcdsp1v28974.mbn + qcdsp28974.mbn
#   firmware/fetch-firmware.sh --wlan-only         # AR6004 WLAN firmware only
#   ... --adsp qcadsp8974.mbn                        # also the audio DSP (ADSP)
#   ... --venus qcvss8974.mbn                        # also the video decoder (Venus)
#
# Where install.esd comes from: the tablet's NTFS recovery partition,
# \RecoveryImage\install.esd (readable from Linux or WinRE even when C: is
# BitLocker-encrypted). Needs: bash, curl, python3, and wimlib-imagex for --esd
# (Debian: wimtools, Homebrew: wimlib).
#
# The audio DSP firmware must be the UPDATED qcadsp8974.mbn (Q6 build of
# 2013-09-24) that Windows Update installs, from your running Windows:
# C:\Windows\System32\DriverStore\FileRepository\qcadsp8974.inf_arm_*\qcadsp8974.mbn
# The recovery image's factory copy (2013-08-22) is rejected by TrustZone
# (remoteproc: "can't start rproc adsp: -5"). Pass it with --adsp, or put it
# in --dir.
#
# The Venus firmware (qcvss8974.mbn, VIDEO.VE.1.2-00025) is in the graphics
# driver package, \\Windows\\System32\\DriverStore\\FileRepository\\qcdx8974.inf_arm_*\\.
# With --esd or --dir it is picked up automatically when present.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=$HERE/out
ESD="" DIR="" ADSP="" VENUS="" WLAN_ONLY=0
while [ $# -gt 0 ]; do
	case "$1" in
	--esd) ESD=$2; shift 2 ;;
	--dir) DIR=$2; shift 2 ;;
	--out) OUT=$2; shift 2 ;;
	--adsp) ADSP=$2; shift 2 ;;
	--venus) VENUS=$2; shift 2 ;;
	--wlan-only) WLAN_ONLY=1; shift ;;
	*) sed -n '2,16p' "$0"; exit 1 ;;
	esac
done
[ $WLAN_ONLY = 1 ] || [ -n "$ESD$DIR" ] || { sed -n '2,16p' "$0"; exit 1; }

sha256() { python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$1"; }
check() { # check <dir> <sums-file>: report every file whose hash differs
	local dir=$1 sums=$2 bad=0 h f
	while read -r h f; do
		[ -f "$dir/$f" ] || { echo "  missing $f"; bad=1; continue; }
		[ "$(sha256 "$dir/$f")" = "$h" ] || { echo "  differs: $f"; bad=1; }
	done < "$sums"
	return $bad
}

# --- AR6004 WLAN (Qualcomm Atheros, redistributable binary licence) ---------
ATH6KL_COMMIT=2e02576c1dab6fd35118eea1004f50aaaed3794f
ATH6KL_URL=https://raw.githubusercontent.com/qca/ath6kl-firmware/$ATH6KL_COMMIT
echo "== AR6004 WLAN firmware (qca/ath6kl-firmware @ ${ATH6KL_COMMIT:0:7})"
for f in hw3.0/fw-5.bin hw3.0/bdata.bin hw1.3/fw-5.bin hw1.3/bdata.bin; do
	mkdir -p "$OUT/ath6k/AR6004/${f%/*}"
	curl -fsSL --retry 3 -o "$OUT/ath6k/AR6004/$f" "$ATH6KL_URL/ath6k/AR6004/$f"
done
curl -fsSL --retry 3 -o "$OUT/ath6k/LICENSE.qca_firmware" "$ATH6KL_URL/LICENSE.qca_firmware"
check "$OUT/ath6k/AR6004" "$HERE/SHA256SUMS.ath6k" || { echo "AR6004 firmware hash mismatch" >&2; exit 1; }
echo "   ok"

# --- audio DSP (ADSP) -------------------------------------------------------
ADSP_FACTORY=e6165a5911fe4e5827c1f7b997c5725c49c1f45084329496213d2dc95332552b
[ -n "$ADSP" ] || { [ -n "$DIR" ] && ADSP=$(find "$DIR" -name qcadsp8974.mbn | head -n1); } || true
if [ -n "$ADSP" ]; then
	[ "$(sha256 "$ADSP")" != "$ADSP_FACTORY" ] || {
		echo "$ADSP is the factory ADSP image, which TrustZone rejects;" \
		     "use the updated one from your running Windows (see the header)" >&2; exit 1; }
	A=$OUT/adsp
	rm -rf "$A" && mkdir -p "$A"
	echo "== splitting audio DSP firmware into $A"
	python3 "$HERE/pil-split.py" "$ADSP" "$A" adsp
	if check "$A" "$HERE/SHA256SUMS.rx113-adsp"; then
		echo "   matches the tested firmware (Q6 build 2013-09-24)"
	else
		echo "   WARNING: differs from the tested ADSP firmware; it may still work" >&2
	fi
else
	echo "== no qcadsp8974.mbn given (--adsp): internal audio will stay off"
fi
[ $WLAN_ONLY = 1 ] && exit 0

# --- modem (MBA + MPSS) from the device's own Windows image ----------------
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
if [ -n "$ESD" ]; then
	command -v wimlib-imagex >/dev/null || { echo "wimlib-imagex not found (wimtools/wimlib)" >&2; exit 1; }
	echo "== extracting modem images from $ESD"
	wimlib-imagex extract "$ESD" 1 --no-acls --dest-dir="$TMP" \
		'/Windows/System32/DriverStore/FileRepository/qcamss8974.inf_*/qcdsp1v28974.mbn' \
		'/Windows/System32/DriverStore/FileRepository/qcamss8974.inf_*/qcdsp28974.mbn' >/dev/null
	wimlib-imagex extract "$ESD" 1 --no-acls --nullglob --dest-dir="$TMP" \
		'/Windows/System32/DriverStore/FileRepository/qcdx8974.inf_arm_*/qcvss8974.mbn' >/dev/null || true
	DIR=$TMP
fi
MBA=$(find "$DIR" -name qcdsp1v28974.mbn | head -n1)
MPSS=$(find "$DIR" -name qcdsp28974.mbn | head -n1)
[ -n "$MBA" ] && [ -n "$MPSS" ] || { echo "qcdsp1v28974.mbn / qcdsp28974.mbn not found" >&2; exit 1; }

M=$OUT/qcom/msm8974/nokia/rx113
rm -rf "$M" && mkdir -p "$M"
echo "== splitting modem firmware into $M"
python3 "$HERE/pil-split.py" "$MPSS" "$M" modem
python3 - "$MBA" "$M/mba.b00" <<'EOF'
# The MBA is a one-segment ELF; the kernel wants that segment as mba.b00.
import struct, sys
d = open(sys.argv[1], "rb").read()
assert d[:4] == b"\x7fELF", "MBA: not an ELF"
phoff, = struct.unpack("<I", d[0x1c:0x20])
phentsize, phnum = struct.unpack("<HH", d[0x2a:0x2e])
for i in range(phnum):
    p_type, p_offset, _va, p_paddr, p_filesz = struct.unpack("<5I", d[phoff + i*phentsize:][:20])
    if p_type == 1 and p_filesz:          # first PT_LOAD with data
        open(sys.argv[2], "wb").write(d[p_offset:p_offset + p_filesz])
        print(f"   mba.b00: segment {i} paddr {p_paddr:#x} {p_filesz} bytes")
        break
else:
    sys.exit("MBA: no loadable segment")
EOF
( cd "$M" && for f in *; do echo "$(sha256 "$f")  $f"; done ) > "$M/SHA256SUMS"
if check "$M" "$HERE/SHA256SUMS.rx113-modem"; then
	echo "   matches the tested firmware (M8974A-AAAANAZM-1.0.26020)"
else
	echo "   WARNING: differs from the tested firmware build; it may still work" >&2
fi

# --- video decoder (Venus): one signed ELF, loaded as a whole ----------------
[ -n "$VENUS" ] || VENUS=$(find "$DIR" -name qcvss8974.mbn 2>/dev/null | head -n1) || true
if [ -n "$VENUS" ]; then
	echo "== installing Venus firmware"
	cp "$VENUS" "$M/venus.mbn"
	if [ "$(sha256 "$M/venus.mbn")" = "$(cut -d' ' -f1 "$HERE/SHA256SUMS.rx113-venus")" ]; then
		echo "   matches the tested firmware (VIDEO.VE.1.2-00025)"
	else
		echo "   WARNING: differs from the tested Venus firmware; it may still work" >&2
	fi
else
	echo "== no qcvss8974.mbn found (--venus): hardware video decode will stay off"
fi
echo "done: $OUT"
