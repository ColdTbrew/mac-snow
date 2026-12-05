#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
DMGBUILD_VERSION="1.6.5"
VENV="build/deps/dmgbuild"
if [ -x "$VENV/bin/dmgbuild" ] && [ "$(cat "$VENV/.version" 2>/dev/null)" = "$DMGBUILD_VERSION" ]; then
  exit 0
fi
rm -rf "$VENV"
mkdir -p build/deps
/usr/bin/python3 -m venv "$VENV"
"$VENV/bin/python" -m pip install --quiet --disable-pip-version-check "dmgbuild==$DMGBUILD_VERSION"
echo "$DMGBUILD_VERSION" > "$VENV/.version"
echo "Installed dmgbuild $DMGBUILD_VERSION at $VENV"
