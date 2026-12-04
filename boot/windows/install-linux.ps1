# install-linux.ps1 - install or update the Linux boot files on the Lumia 2520
# ESP and add a "Linux" Windows Boot Manager entry. Windows stays the default.
#
# Run from an elevated PowerShell on the tablet, in a folder that holds
# bootproof.efi (signed), boot.efi, zImage, rx113.dtb and SHA256SUMS:
#   powershell -ExecutionPolicy Bypass -File install-linux.ps1
# Prerequisite: test signing enabled in {bootmgr} (see docs/INSTALL.md).
# Works in Windows RT's Constrained Language Mode (cmdlets and bcdedit only).
# Requires English bcdedit output.
$ErrorActionPreference = 'Stop'
$g = '{a1b2c3d4-e5f6-7890-abcd-ef1234567890}'
$files = @('bootproof.efi', 'boot.efi', 'zImage', 'rx113.dtb')
$here = Split-Path -Parent $MyInvocation.MyCommand.Path

# 1. preconditions
$mgr = bcdedit /enum '{bootmgr}' | Out-String
if ($LASTEXITCODE -ne 0) { throw 'bcdedit failed (run elevated)' }
if ($mgr -notmatch '(?m)^testsigning\s+Yes') { throw 'Test signing is not enabled in {bootmgr}; see docs/INSTALL.md' }
if ($mgr -notmatch '(?m)^default\s+(\{[^}]+\})') { throw 'Cannot read the default boot entry' }
$default = $Matches[1]
if ($default -eq $g) { throw 'Linux is the default entry; make Windows the default first' }
$sums = @{}
foreach ($line in Get-Content (Join-Path $here 'SHA256SUMS')) {
    if ($line -match '^([0-9a-fA-F]{64})\s+\*?(\S+)$') { $sums[$Matches[2]] = $Matches[1] }
}
foreach ($f in $files) {
    $p = Join-Path $here $f
    if (-not (Test-Path $p)) { throw "missing $f" }
    if (-not $sums[$f]) { throw "SHA256SUMS has no entry for $f" }
    if ((Get-FileHash $p -Algorithm SHA256).Hash -ne $sums[$f]) { throw "hash mismatch: $f" }
}
if ((Get-Item (Join-Path $here 'zImage')).Length -gt 7340032) { throw 'zImage is larger than 7 MiB; boot.efi cannot load it' }

# 2. mount the ESP
mountvol S: /S
if (-not (Test-Path 'S:\EFI')) { throw 'ESP mount failed' }
try {
    $need = 0; foreach ($f in $files) { $need += (Get-Item (Join-Path $here $f)).Length }
    $free = (Get-PSDrive S).Free
    if ($free -lt $need + 1048576) { throw "ESP has $free bytes free, $need needed" }

    # 3. back up what is there, then replace and read back
    $backup = 'C:\LumiaLinuxBootBackups\backup-' + (Get-Date -Format 'yyyyMMdd-HHmmss')
    New-Item -ItemType Directory -Path $backup | Out-Null
    foreach ($f in $files) {
        if (Test-Path "S:\$f") {
            Copy-Item "S:\$f" "$backup\$f"
            if ((Get-FileHash "S:\$f" -Algorithm SHA256).Hash -ne (Get-FileHash "$backup\$f" -Algorithm SHA256).Hash) { throw "backup of $f failed" }
        }
    }
    foreach ($f in $files) {
        Copy-Item (Join-Path $here $f) "S:\$f.new" -Force
        if ((Get-FileHash "S:\$f.new" -Algorithm SHA256).Hash -ne $sums[$f]) { throw "copy of $f failed" }
        Move-Item "S:\$f.new" "S:\$f" -Force
        if ((Get-FileHash "S:\$f" -Algorithm SHA256).Hash -ne $sums[$f]) { throw "readback of $f failed" }
        Write-Output "installed $f"
    }
    Write-Output "previous files saved in $backup"

    # 4. boot entry (created once; Windows remains default)
    # bcdedit errors on a missing entry; keep that from becoming a terminating error
    $ErrorActionPreference = 'Continue'
    $entry = cmd /c "bcdedit /enum $g 2>&1" | Out-String
    $present = ($LASTEXITCODE -eq 0 -and $entry -match 'bootproof\.efi')
    $ErrorActionPreference = 'Stop'
    if (-not $present) {
        bcdedit /create $g /d 'Linux' /application osloader | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'bcdedit /create failed' }
        bcdedit /set $g device partition=S: | Out-Null
        bcdedit /set $g path \bootproof.efi | Out-Null
        bcdedit /set $g testsigning Yes | Out-Null
        bcdedit /set $g nointegritychecks Yes | Out-Null
        bcdedit /set $g isolatedcontext Yes | Out-Null
        bcdedit /set '{bootmgr}' displayorder $g /addlast | Out-Null
        bcdedit /set '{bootmgr}' default $default | Out-Null
        Write-Output 'created boot entry "Linux"'
    }
    bcdedit /set '{bootmgr}' timeout 30 | Out-Null
    $check = bcdedit /enum '{bootmgr}' | Out-String
    if ($check -notlike "*default*$default*") { Write-Warning 'verify that Windows is still the default entry' }
} finally {
    mountvol S: /D
}
Write-Output 'done. Pick "Linux" in the boot menu, or run boot-linux-once.ps1.'
