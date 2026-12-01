#!/bin/sh
# TiviMate Manager Universal Installer (Python 2.7 / 3)
set -e
BASE='https://raw.githubusercontent.com/opesboy/TiviMateManager/main'
fail() { echo "[ERROR] $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || fail 'Run as root.'

if command -v opkg >/dev/null 2>&1; then
    PM=opkg; EXT=ipk
elif command -v dpkg >/dev/null 2>&1; then
    PM=dpkg; EXT=deb
else
    fail 'Unsupported package manager.'
fi

PY=''
for p in python3 python2.7 python2 python; do
    if command -v "$p" >/dev/null 2>&1 && "$p" -c 'import json, hashlib' >/dev/null 2>&1; then
        PY=$p; break
    fi
done
[ -n "$PY" ] || fail 'Python 2.7 or 3 is required.'

TMP=$(mktemp -d /tmp/tivimatemanager.XXXXXX) || fail 'Cannot create temporary directory.'
trap 'rm -rf "$TMP"' EXIT
trap 'exit 1' HUP INT TERM
fetch() {
    if command -v wget >/dev/null 2>&1 && wget -O "$2" "$1"; then return 0; fi
    if command -v curl >/dev/null 2>&1 && curl -fL -o "$2" "$1"; then return 0; fi
    fail 'Download failed.'
}

fetch "$BASE/update.json" "$TMP/update.json"
"$PY" - "$TMP/update.json" "$EXT" "$BASE" > "$TMP/meta" <<'PYCODE'
import sys, json, re
with open(sys.argv[1]) as f:
    packages = json.load(f)['packages']
p = packages.get(sys.argv[2]) or packages['ipk']
url, sha = p['url'], p['sha256'].lower()
if not url.startswith(sys.argv[3] + '/') or not re.match(r'^[0-9a-f]{64}$', sha):
    sys.exit('Invalid package metadata')
sys.stdout.write(url + '\n' + sha + '\n')
PYCODE
{ IFS= read -r URL; IFS= read -r SHA; } < "$TMP/meta"
PKG="$TMP/tivimatemanager.$EXT"
fetch "$URL" "$PKG"
"$PY" - "$PKG" "$SHA" <<'PYCODE'
import sys, hashlib
with open(sys.argv[1], 'rb') as f:
    actual = hashlib.sha256(f.read()).hexdigest()
if actual != sys.argv[2]:
    sys.exit('SHA256 verification failed')
print('SHA256 OK')
PYCODE

if [ "$PM" = opkg ]; then
    opkg install "$PKG"
else
    dpkg -i "$PKG"
fi
echo '[OK] TiviMate Manager installed. Restart Enigma2 GUI manually.'
