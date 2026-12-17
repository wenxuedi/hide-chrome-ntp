# Windows: hide the Google logo and the search box on Chrome's own New Tab page
# by patching resources.pak in Chrome's install folder.
#
# Run PowerShell as Administrator, then:
#   powershell -ExecutionPolicy Bypass -File .\hide-chrome-ntp-logo-search-windows.ps1
#   powershell -ExecutionPolicy Bypass -File .\hide-chrome-ntp-logo-search-windows.ps1 -Restore
#
# Chrome updates install a new version folder, so run it again after each update.
param([switch]$Restore)
$ErrorActionPreference = 'Stop'

function Fail([string]$msg) { Write-Host $msg -ForegroundColor Red; exit 1 }

# Find the newest installed version folder that holds resources.pak.
$roots = @(
  (Join-Path $env:ProgramFiles 'Google\Chrome\Application'),
  (Join-Path ${env:ProgramFiles(x86)} 'Google\Chrome\Application'),
  (Join-Path $env:LOCALAPPDATA 'Google\Chrome\Application')
) | Where-Object { $_ -and (Test-Path $_) }
$dir = $roots | ForEach-Object { Get-ChildItem $_ -Directory } |
  Where-Object { $_.Name -match '^\d+(\.\d+){3}$' -and (Test-Path (Join-Path $_.FullName 'resources.pak')) } |
  Sort-Object { [version]$_.Name } -Descending | Select-Object -First 1
if (-not $dir) { Fail 'Chrome install folder not found.' }

$pak = Join-Path $dir.FullName 'resources.pak'
$backup = "$pak.orig"
if (Get-Process chrome -ErrorAction SilentlyContinue) {
  Fail 'Close Chrome completely first (check the tray icon too), then run again.'
}

if ($Restore) {
  if (-not (Test-Path $backup)) { Fail "No backup for Chrome $($dir.Name) ($backup)." }
  Copy-Item $backup $pak -Force
  Write-Host "Restored the original resources.pak for Chrome $($dir.Name)."
  exit 0
}

try {
  if (-not (Test-Path $backup)) { Copy-Item $pak $backup }
} catch {
  Fail "Cannot write to $($dir.FullName). Run PowerShell as Administrator."
}

function Gunzip([byte[]]$bytes) {
  $in = New-Object IO.MemoryStream(, $bytes)
  $gz = New-Object IO.Compression.GZipStream($in, [IO.Compression.CompressionMode]::Decompress)
  $out = New-Object IO.MemoryStream
  $gz.CopyTo($out)
  $gz.Dispose()
  return , $out.ToArray()
}

function Gzip([byte[]]$bytes) {
  $out = New-Object IO.MemoryStream
  $gz = New-Object IO.Compression.GZipStream($out, [IO.Compression.CompressionMode]::Compress, $true)
  $gz.Write($bytes, 0, $bytes.Length)
  $gz.Dispose()
  return , $out.ToArray()
}

# Latin-1 maps every byte to one char and back, so text edits keep other bytes unchanged.
$latin1 = [Text.Encoding]::GetEncoding(28591)
$data = [IO.File]::ReadAllBytes($pak)

$version = [BitConverter]::ToUInt32($data, 0)
if ($version -ne 5) { Fail "Unsupported pak format version $version; nothing changed." }
$count = [BitConverter]::ToUInt16($data, 8)
$aliasCount = [BitConverter]::ToUInt16($data, 10)
$ids = New-Object 'int[]' ($count + 1)
$offs = New-Object 'long[]' ($count + 1)
for ($i = 0; $i -le $count; $i++) {
  $ids[$i] = [BitConverter]::ToUInt16($data, 12 + 6 * $i)
  $offs[$i] = [BitConverter]::ToUInt32($data, 14 + 6 * $i)
}
$aliasStart = 12 + 6 * ($count + 1)

$LOGO = '<ntp-logo id="logo"'
$SEARCH = '<div id="searchboxContainer"'
$HIDE = ' style="display:none !important"'

$target = -1
$text = $null
for ($i = 0; $i -lt $count; $i++) {
  $start = $offs[$i]
  $len = $offs[$i + 1] - $start
  if ($len -lt 2 -or $data[$start] -ne 0x1f -or $data[$start + 1] -ne 0x8b) { continue }
  $blob = New-Object byte[] $len
  [Array]::Copy($data, $start, $blob, 0, $len)
  $body = $latin1.GetString((Gunzip $blob))
  if ($body.Contains($LOGO) -and $body.Contains($SEARCH)) { $target = $i; $text = $body; break }
}
if ($target -lt 0) { Fail 'New Tab page template not found (Chrome changed it?); nothing changed.' }
if ($text.Contains($LOGO + $HIDE)) { Write-Host 'Already patched; nothing to do.'; exit 0 }
foreach ($tag in @($LOGO, $SEARCH)) {
  $n = ([regex]::Matches($text, [regex]::Escape($tag))).Count
  if ($n -ne 1) { Fail "Unexpected template ($tag found $n times); nothing changed." }
  $text = $text.Replace($tag, $tag + $HIDE)
}
$gz = Gzip ($latin1.GetBytes($text))

# Rebuild the pak: header, entry table (with new offsets), alias table, data.
$out = New-Object IO.MemoryStream
$out.Write($data, 0, 12)
$offset = [long]$aliasStart + 4 * $aliasCount
for ($i = 0; $i -lt $count; $i++) {
  $out.Write([BitConverter]::GetBytes([uint16]$ids[$i]), 0, 2)
  $out.Write([BitConverter]::GetBytes([uint32]$offset), 0, 4)
  if ($i -eq $target) { $offset += $gz.Length } else { $offset += $offs[$i + 1] - $offs[$i] }
}
$out.Write([BitConverter]::GetBytes([uint16]$ids[$count]), 0, 2)
$out.Write([BitConverter]::GetBytes([uint32]$offset), 0, 4)
$out.Write($data, $aliasStart, 4 * $aliasCount)
for ($i = 0; $i -lt $count; $i++) {
  if ($i -eq $target) { $out.Write($gz, 0, $gz.Length) }
  else { $out.Write($data, $offs[$i], $offs[$i + 1] - $offs[$i]) }
}

$tmp = "$pak.tmp"
[IO.File]::WriteAllBytes($tmp, $out.ToArray())
Move-Item $tmp $pak -Force
Write-Host "Patched New Tab page (resource id $($ids[$target]))."
Write-Host "Done. Backup: $backup"
Write-Host 'Open Chrome and a new tab. To undo, run this script again with -Restore.'
