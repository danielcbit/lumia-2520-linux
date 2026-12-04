#!/usr/bin/env python3
"""Copy a tar stream from stdin to stdout without /.dockerenv (portable
replacement for `bsdtar --exclude`, which GNU tar on Linux lacks)."""
import sys
import tarfile

src = tarfile.open(fileobj=sys.stdin.buffer, mode="r|")
dst = tarfile.open(fileobj=sys.stdout.buffer, mode="w|", format=tarfile.PAX_FORMAT)
for m in src:
    if m.name.lstrip("./") == ".dockerenv":
        continue
    dst.addfile(m, src.extractfile(m) if m.isreg() else None)
dst.close()
