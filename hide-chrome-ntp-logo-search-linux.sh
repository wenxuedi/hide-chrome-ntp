#!/usr/bin/env bash
# Hide the Google logo and the search box on the New Tab page of Google Chrome
# (/opt/google/chrome) and/or Fedora's Chromium (/usr/lib64/chromium-browser)
# by patching their resources.pak. Every browser found is handled.
#
#   sudo bash hide-chrome-ntp-logo-search-linux.sh            # patch
#   sudo bash hide-chrome-ntp-logo-search-linux.sh --restore  # put the original files back
#
# Browser updates replace resources.pak, so run it again after each update.
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
  echo "Run with sudo: sudo bash $0 ${1:-}" >&2
  exit 1
fi

# Rewrites the New Tab page template inside the given resources.pak.
patch_pak() {
python3 -I - "$1" <<'PY'
import gzip, os, struct, sys

pak = sys.argv[1]
data = open(pak, 'rb').read()

version, encoding = struct.unpack_from('<IB', data, 0)
if version != 5:
    sys.exit(f'Unsupported pak format version {version}; nothing changed.')
count, alias_count = struct.unpack_from('<HH', data, 8)
table = [struct.unpack_from('<HI', data, 12 + 6 * i) for i in range(count + 1)]
aliases = data[12 + 6 * (count + 1): 12 + 6 * (count + 1) + 4 * alias_count]
blobs = [data[table[i][1]:table[i + 1][1]] for i in range(count)]

LOGO = b'<ntp-logo id="logo"'
# The search box was renamed over time: newest first, older Chrome/Chromium after.
SEARCH_TAGS = [b'<div id="searchboxContainer"', b'<div id="realboxContainer"', b'<ntp-realbox id="realbox"']
HIDE = b' style="display:none !important"'

target = None
for i, blob in enumerate(blobs):
    if blob[:2] != b'\x1f\x8b':
        continue
    body = gzip.decompress(blob)
    search = next((t for t in SEARCH_TAGS if t in body), None)
    if LOGO in body and search:
        target, text, SEARCH = i, body, search
        break
if target is None:
    sys.exit('New Tab page template not found (Chrome changed it?); nothing changed.')
if LOGO + HIDE in text:
    print('Already patched; nothing to do.')
    sys.exit(0)
for tag in (LOGO, SEARCH):
    if text.count(tag) != 1:
        sys.exit(f'Unexpected template ({tag.decode()} found {text.count(tag)} times); nothing changed.')
    text = text.replace(tag, tag + HIDE)
blobs[target] = gzip.compress(text, mtime=0)

# Rebuild the pak: header, entry table (with new offsets), alias table, data.
offset = 12 + 6 * (count + 1) + 4 * alias_count
out = bytearray(data[:12])
for i in range(count):
    out += struct.pack('<HI', table[i][0], offset)
    offset += len(blobs[i])
out += struct.pack('<HI', table[count][0], offset)
out += aliases
for blob in blobs:
    out += blob

tmp = pak + '.tmp'
with open(tmp, 'wb') as f:
    f.write(out)
st = os.stat(pak)
os.chmod(tmp, st.st_mode)
os.chown(tmp, st.st_uid, st.st_gid)
os.replace(tmp, pak)
print(f'Patched New Tab page (resource id {table[target][0]}).')
PY
}

# name|install dir|version
TARGETS=()
if [ -f /opt/google/chrome/resources.pak ]; then
  TARGETS+=("Google Chrome|/opt/google/chrome|$(/opt/google/chrome/chrome --version 2>/dev/null | awk '{print $3}')")
fi
if [ -f /usr/lib64/chromium-browser/resources.pak ]; then
  TARGETS+=("Chromium|/usr/lib64/chromium-browser|$(rpm -q --qf '%{VERSION}' chromium 2>/dev/null || echo unknown)")
fi
if [ ${#TARGETS[@]} -eq 0 ]; then
  echo "Neither Google Chrome nor Chromium (dnf) is installed." >&2
  exit 1
fi

STATUS=0
for target in "${TARGETS[@]}"; do
  IFS='|' read -r NAME DIR VERSION <<<"$target"
  PAK="$DIR/resources.pak"
  BACKUP="$PAK.orig-$VERSION"
  echo "== $NAME $VERSION"

  if pgrep -f "^$DIR/" >/dev/null; then
    echo "Close $NAME completely first (check the tray icon too), then run again." >&2
    STATUS=1
    continue
  fi

  if [ "${1:-}" = "--restore" ]; then
    if [ -f "$BACKUP" ]; then
      cp -p "$BACKUP" "$PAK"
      echo "Restored the original resources.pak."
    else
      echo "No backup for this version ($BACKUP)." >&2
      STATUS=1
    fi
    continue
  fi

  [ -f "$BACKUP" ] || cp -p "$PAK" "$BACKUP"
  if patch_pak "$PAK"; then
    echo "Backup: $BACKUP"
  else
    STATUS=1
  fi
done

if [ "${1:-}" != "--restore" ]; then
  echo "Open the browser and a new tab. To undo: sudo bash $0 --restore"
fi
exit $STATUS
