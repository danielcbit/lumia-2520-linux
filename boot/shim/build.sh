#!/bin/bash
# Build bootproof.efi: imbushuo's boot-shim (GPL-2.0) at fa123f7 plus the
# Lumia 2520 patches in this directory. Windows Boot Manager loads it as a
# test-signed boot application; it then loads boot.efi (GRUB) from the ESP
# itself, because the firmware's LoadImage refuses test-signed images.
#
# Runs inside the builder container (see ../../build.sh). Outputs:
#   out/bootproof-unsigned.efi
#   out/bootproof.efi   only when boot/signing/shim.crt + shim.key exist
#                       (create them with boot/make-test-cert.sh)
set -euo pipefail
REPO=${REPO:-/src}
OUT=${OUT:-$REPO/out}
WORK=${WORK:-$REPO/work}
SHIM_URL=https://github.com/imbushuo/boot-shim.git
SHIM_BASE=fa123f79dbc98723f312510081e9db4e00f12a2b
GNUEFI_URL=https://git.code.sf.net/p/gnu-efi/code
S=$WORK/boot-shim

mkdir -p "$WORK" "$OUT"
if [ ! -f "$S/.patched" ]; then
	rm -rf "$S"
	git clone -q "$SHIM_URL" "$S"
	git -C "$S" checkout -q "$SHIM_BASE"
	git -C "$S" config submodule.gnu-efi.url "$GNUEFI_URL"
	git -C "$S" submodule -q update --init
	git -C "$S" am -q "$REPO"/boot/shim/*.patch
	touch "$S/.patched"
fi
( cd "$S" && CC=clang-23 LD=lld-link-23 bash build-2520.sh )
cp "$S/build-2520/BootShim2520.efi" "$OUT/bootproof-unsigned.efi"
sha256sum "$OUT/bootproof-unsigned.efi"
# Compare with the hardware-tested shim, ignoring the PE TimeDateStamp (0x80)
# and CheckSum (0xd0), which differ per link and per signature.
TESTED=3a23a5b8887ebc5c76736b75845ea1b796cfddfa7697afd99e74338ab9641d94
norm=$(python3 -c 'import hashlib,sys; d=bytearray(open(sys.argv[1],"rb").read()); d[0x80:0x84]=bytes(4); d[0xd0:0xd4]=bytes(4); print(hashlib.sha256(d).hexdigest())' "$OUT/bootproof-unsigned.efi")
[ "$norm" = "$TESTED" ] && echo "code-identical to the tested bootproof.efi" || echo "note: differs from the tested shim (normalized sha256 $norm)"

K=$REPO/boot/signing
if [ -f "$K/shim.crt" ] && [ -f "$K/shim.key" ]; then
	rm -f "$OUT/bootproof.efi"
	osslsigncode sign -certs "$K/shim.crt" -key "$K/shim.key" -h sha256 \
		-n "Lumia 2520 boot shim" -in "$OUT/bootproof-unsigned.efi" -out "$OUT/bootproof.efi" >/dev/null
	osslsigncode verify -CAfile "$K/shim.crt" -in "$OUT/bootproof.efi" >/dev/null 2>&1 \
		&& echo "signed: out/bootproof.efi" || { echo "signature verification failed" >&2; exit 1; }
else
	echo "no boot/signing/shim.{crt,key}: run boot/make-test-cert.sh, then rebuild to sign"
fi
