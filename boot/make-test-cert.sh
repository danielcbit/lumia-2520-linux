#!/bin/bash
# Create a self-signed code-signing certificate for bootproof.efi.
# Windows Boot Manager only checks the signature format when test signing is
# enabled ({bootmgr} testsigning Yes, possible on Windows RT once the Secure
# Boot debug policy, the "Golden Key", is installed), so any local
# certificate works. Keep the key private; boot/signing/ is gitignored.
set -euo pipefail
D=$(cd "$(dirname "$0")" && pwd)/signing
mkdir -p "$D" && chmod 700 "$D"
[ -f "$D/shim.key" ] && { echo "$D/shim.key already exists"; exit 0; }
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -sha256 \
	-subj "/CN=Lumia 2520 Linux test signing" \
	-addext "keyUsage=digitalSignature" -addext "extendedKeyUsage=codeSigning" \
	-keyout "$D/shim.key" -out "$D/shim.crt" 2>/dev/null
chmod 600 "$D/shim.key"
echo "created $D/shim.crt and shim.key"
