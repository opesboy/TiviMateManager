#!/bin/sh
# TiviMate Manager Universal Installer
# Python 2.7 / Python 3
# IPK / DEB

set -e

BASE='https://raw.githubusercontent.com/opesboy/TiviMateManager/main'

fail() {
    echo "[ERROR] $*" >&2
    exit 1
}

echo "======================================"
echo "       TiviMate Manager Installer"
echo "       Python 2.7 / Python 3"
echo "======================================"

[ "$(id -u)" = 0 ] || fail 'Run as root.'

# Detect package manager (opkg first: some opkg images also ship dpkg tools)
if command -v opkg >/dev/null 2>&1; then
    PM=opkg
    EXT=ipk
elif command -v dpkg >/dev/null 2>&1; then
    PM=dpkg
    EXT=deb
else
    fail 'Unsupported package manager.'
fi

# Detect Python
PY=''

for p in python3 python2.7 python2 python; do
    if command -v "$p" >/dev/null 2>&1 && \
       "$p" -c 'import json, hashlib' >/dev/null 2>&1; then
        PY=$p
        break
    fi
done

[ -n "$PY" ] || fail 'Python 2.7 or 3 is required.'

echo "[OK] Package manager: $PM"
echo "[OK] Python: $PY"

# Temporary directory
TMP=$(mktemp -d /tmp/tivimatemanager.XXXXXX) || \
    fail 'Cannot create temporary directory.'

trap 'rm -rf "$TMP"' EXIT
trap 'exit 1' HUP INT TERM

# Download function
# 1. verified wget / curl
# 2. old images (outdated CA certificates): unverified fallback.
#    The package is still checked against the SHA256 from update.json.
fetch() {
    rm -f "$2"
    if command -v wget >/dev/null 2>&1 && \
       wget -q -T 30 -O "$2" "$1" 2>/dev/null && [ -s "$2" ]; then
        return 0
    fi

    if command -v curl >/dev/null 2>&1 && \
       curl -fsSL --connect-timeout 15 -o "$2" "$1" 2>/dev/null && [ -s "$2" ]; then
        return 0
    fi

    echo "[WARN] Certificate check failed (old CA certificates?), retrying without it..."

    rm -f "$2"
    if command -v wget >/dev/null 2>&1 && \
       wget -q -T 30 --no-check-certificate -O "$2" "$1" && [ -s "$2" ]; then
        return 0
    fi

    if command -v curl >/dev/null 2>&1 && \
       curl -kfsSL --connect-timeout 15 -o "$2" "$1" && [ -s "$2" ]; then
        return 0
    fi

    fail "Download failed: $1 (check internet connection and receiver date/time)"
}

# Download update information
echo "[INFO] Checking latest version..."

fetch "$BASE/update.json" "$TMP/update.json"

# Read package information
"$PY" - "$TMP/update.json" "$EXT" "$BASE" > "$TMP/meta" <<'PYCODE'
import sys
import json
import re

with open(sys.argv[1]) as f:
    data = json.load(f)

packages = data['packages']
version = data['version']

if not re.match(r'^[0-9][A-Za-z0-9.+~-]{0,63}$', version):
    sys.exit('Invalid version')

p = packages.get(sys.argv[2])

if not p:
    sys.exit('No compatible package available')

url = p['url']
sha = p['sha256'].lower()

expected = (sys.argv[3] + '/enigma2-plugin-extensions-tivimatemanager_'
            + version + '_all.' + sys.argv[2])
if url != expected:
    sys.exit('Invalid package URL')

if not re.match(r'^[0-9a-f]{64}$', sha):
    sys.exit('Invalid SHA256')

sys.stdout.write(version + '\n')
sys.stdout.write(url + '\n')
sys.stdout.write(sha + '\n')
PYCODE

{
    IFS= read -r VERSION
    IFS= read -r URL
    IFS= read -r SHA
} < "$TMP/meta"

echo "[OK] Latest version: $VERSION"

PKG="$TMP/tivimatemanager.$EXT"

# Download package
echo "[INFO] Downloading package..."

fetch "$URL" "$PKG"

# Verify SHA256
echo "[INFO] Verifying package..."

"$PY" - "$PKG" "$SHA" <<'PYCODE'
import sys
import hashlib

h = hashlib.sha256()
with open(sys.argv[1], 'rb') as f:
    for chunk in iter(lambda: f.read(65536), b''):
        h.update(chunk)

if h.hexdigest() != sys.argv[2]:
    sys.exit('SHA256 verification failed')

print('[OK] SHA256 verified')
PYCODE

# Install or reinstall package
echo "[INFO] Installing TiviMate Manager..."

if [ "$PM" = dpkg ]; then
    if ! dpkg -i "$PKG"; then
        echo "[INFO] Resolving dependencies..."
        apt-get update >/dev/null 2>&1 || true
        apt-get -y -f install || fail 'Dependency installation failed.'
    fi
else
    opkg install --force-reinstall "$PKG"
fi

echo "======================================"
echo "[OK] Installation successful"
echo "[OK] TiviMate Manager $VERSION"
echo "[INFO] Restart Enigma2 GUI manually"
echo "======================================"

exit 0
