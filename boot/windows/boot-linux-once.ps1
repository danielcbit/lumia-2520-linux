# boot-linux-once.ps1 - boot Linux once; the next reboot returns to Windows.
# Run elevated:  powershell -ExecutionPolicy Bypass -File boot-linux-once.ps1
# Refuses to arm anything unless the Linux entry exists and Windows is the
# default, so a hung Linux boot is recovered by a plain reset.
$ErrorActionPreference = 'Stop'
$g = '{a1b2c3d4-e5f6-7890-abcd-ef1234567890}'
$entry = bcdedit /enum $g | Out-String
if ($LASTEXITCODE -ne 0 -or $entry -notmatch 'bootproof\.efi') { throw 'Linux boot entry missing; run install-linux.ps1' }
$mgr = bcdedit /enum '{bootmgr}' | Out-String
if ($LASTEXITCODE -ne 0 -or $mgr -notmatch '(?m)^default\s+(\{[^}]+\})') { throw 'Cannot read the default boot entry' }
$default = $Matches[1]
if ($default -eq $g) { throw 'Linux must not be the default entry' }
$windows = bcdedit /enum $default | Out-String
if ($LASTEXITCODE -ne 0 -or $windows -notmatch 'winload\.efi') { throw 'The default entry is not Windows' }
bcdedit /bootsequence $g | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'bcdedit /bootsequence failed' }
$armed = bcdedit /enum '{bootmgr}' | Out-String
if ($armed -notmatch '(?m)^bootsequence\s+\{a1b2c3d4-e5f6-7890-abcd-ef1234567890\}') { throw 'bootsequence readback failed' }
Write-Output 'Linux armed for the next boot only; restarting in 8 s'
shutdown /r /t 8
