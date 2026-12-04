# Third-party code and licences

| Component | Where | Upstream | Licence |
|---|---|---|---|
| Linux kernel patches | `kernel/patches/` | Linux v7.3.7 | GPL-2.0 (DT files: as marked in each file, BSD-3-Clause for the Korelis Labs dtsi) |
| IOMMU and mmcc patches 1-13 | `kernel/patches/0001`-`0013` | Dmitry Baryshkov | GPL-2.0 |
| Patches 14, 16, 22 | `kernel/patches/` | [Korelis Labs, lumia-1520-mainline](https://github.com/KorelisLabs/lumia-1520-mainline) | GPL-2.0 as kernel contributions (repository: MIT, © 2026 Korelis Labs LLC) |
| `pil-split.py` | `firmware/` | Korelis Labs, lumia-1520-mainline `tools/pil-split.py` | MIT, © 2026 Korelis Labs LLC (text below) |
| boot-shim patches | `boot/shim/` | [imbushuo/boot-shim](https://github.com/imbushuo/boot-shim) @ `fa123f7`, with gnu-efi as a submodule | GPL-2.0 |
| GRUB patch | `boot/grub/` | GNU GRUB 2.12 | GPL-3.0-or-later |
| ModemManager patch | `userspace/modemmanager/` | ModemManager 1.24.0 (Debian 1.24.0-1+deb13u1) | GPL-2.0-or-later |
| wpa_supplicant build config | `initramfs/wpa_supplicant.config` | wpa_supplicant 2.10 (downloaded at build time) | BSD-3-Clause |
| Everything else (scripts, docs, configs) | | this project | GPL-2.0-only (`LICENSE`) |

Built images additionally contain Debian packages (their own licences) and
the firmware listed in `firmware/README.md`. Images that contain the modem
firmware must not be redistributed.

## MIT licence (pil-split.py)

```
Copyright (c) 2026 Korelis Labs LLC

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
