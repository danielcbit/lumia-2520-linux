#!/usr/bin/env python3
"""mkmemdisk.py OUT.tar AUTOBOOT.cfg - build GRUB's embedded memdisk exactly
as the tested boot.efi was built (USTAR, mtime 0, files only, this order)."""
import io
import sys
import tarfile

FALLBACK = b'echo "EARLYFIX: ERROR unexpected normal-mode fallback"\nhalt\n'
with tarfile.open(sys.argv[1], "w", format=tarfile.USTAR_FORMAT) as t:
    for name, data in [("boot/grub/grub.cfg", FALLBACK),
                       ("boot/grub/autoboot.cfg", open(sys.argv[2], "rb").read())]:
        info = tarfile.TarInfo(name)
        info.size = len(data)
        info.mtime = 0
        t.addfile(info, io.BytesIO(data))
