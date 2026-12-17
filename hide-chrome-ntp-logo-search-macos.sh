#!/bin/bash
# macOS: hide the Google logo and the search box on Chrome's own New Tab page
# by patching resources.pak inside Google Chrome.app.
#
#   bash hide-chrome-ntp-logo-search-macos.sh            # patch
#   bash hide-chrome-ntp-logo-search-macos.sh --restore  # put the original file back
#
# Chrome updates replace resources.pak, so run it again after each update.
# If you get "Operation not permitted": System Settings > Privacy & Security >
# App Management (and Full Disk Access) > allow Terminal, then run again.
set -euo pipefail

APP="/Applications/Google Chrome.app"
FW="$APP/Contents/Frameworks/Google Chrome Framework.framework"
VERSION=$(readlink "$FW/Versions/Current" || true)
PAK="$FW/Versions/Current/Resources/resources.pak"
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
BACKUP="$SCRIPT_DIR/chrome-ntp-backup/resources.pak.orig-$VERSION"

if [ ! -f "$PAK" ]; then
  echo "Chrome not found at $APP" >&2
  exit 1
fi
if pgrep -x "Google Chrome" >/dev/null; then
  echo "Quit Chrome completely first (Cmd+Q), then run again." >&2
  exit 1
fi

if [ "${1:-}" = "--restore" ]; then
  if [ ! -f "$BACKUP" ]; then
    echo "No backup for Chrome $VERSION ($BACKUP)." >&2
    exit 1
  fi
  cp -p "$BACKUP" "$PAK"
  echo "Restored the original resources.pak for Chrome $VERSION."
  exit 0
fi

# The backup is kept next to this script, not inside Chrome.app.
mkdir -p "$(dirname "$BACKUP")"
[ -f "$BACKUP" ] || cp -p "$PAK" "$BACKUP"

perl - "$PAK" <<'PL'
use strict;
use warnings;
use IO::Uncompress::Gunzip qw(gunzip $GunzipError);
use IO::Compress::Gzip qw(gzip $GzipError);

my $pak = shift;
open(my $fh, '<:raw', $pak) or die "Cannot read $pak: $!\n";
my $data = do { local $/; <$fh> };
close($fh);

my $version = unpack('V', substr($data, 0, 4));
die "Unsupported pak format version $version; nothing changed.\n" unless $version == 5;
my ($count, $alias_count) = unpack('v v', substr($data, 8, 4));
my (@ids, @offs);
for my $i (0 .. $count) {
  my ($id, $off) = unpack('v V', substr($data, 12 + 6 * $i, 6));
  push @ids, $id;
  push @offs, $off;
}
my $aliases = substr($data, 12 + 6 * ($count + 1), 4 * $alias_count);

my $LOGO   = '<ntp-logo id="logo"';
my $SEARCH = '<div id="searchboxContainer"';
my $HIDE   = ' style="display:none !important"';

my ($target, $text);
for my $i (0 .. $count - 1) {
  my $blob = substr($data, $offs[$i], $offs[$i + 1] - $offs[$i]);
  next unless substr($blob, 0, 2) eq "\x1f\x8b";
  my $body;
  gunzip(\$blob => \$body) or die "gunzip failed: $GunzipError\n";
  if (index($body, $LOGO) >= 0 && index($body, $SEARCH) >= 0) {
    ($target, $text) = ($i, $body);
    last;
  }
}
die "New Tab page template not found (Chrome changed it?); nothing changed.\n" unless defined $target;
if (index($text, $LOGO . $HIDE) >= 0) {
  print "Already patched; nothing to do.\n";
  exit 0;
}
for my $tag ($LOGO, $SEARCH) {
  my $n = () = $text =~ /\Q$tag\E/g;
  die "Unexpected template ($tag found $n times); nothing changed.\n" unless $n == 1;
  $text =~ s/\Q$tag\E/$tag$HIDE/;
}
my $gz;
gzip(\$text => \$gz, Minimal => 1) or die "gzip failed: $GzipError\n";

# Rebuild the pak: header, entry table (with new offsets), alias table, data.
my $offset = 12 + 6 * ($count + 1) + 4 * $alias_count;
my $out = substr($data, 0, 12);
my @blobs;
for my $i (0 .. $count - 1) {
  my $blob = $i == $target ? $gz : substr($data, $offs[$i], $offs[$i + 1] - $offs[$i]);
  push @blobs, $blob;
  $out .= pack('v V', $ids[$i], $offset);
  $offset += length($blob);
}
$out .= pack('v V', $ids[$count], $offset);
$out .= $aliases;
$out .= $_ for @blobs;

my $tmp = "$pak.tmp";
open(my $oh, '>:raw', $tmp) or die "Cannot write $tmp: $!\n";
print $oh $out;
close($oh) or die "Cannot write $tmp: $!\n";
chmod((stat($pak))[2] & 07777, $tmp);
rename($tmp, $pak) or die "Cannot replace $pak: $!\n";
print "Patched New Tab page (resource id $ids[$target]).\n";
PL

echo "Done. Backup: $BACKUP"
echo "Open Chrome and a new tab. To undo: bash $0 --restore"
