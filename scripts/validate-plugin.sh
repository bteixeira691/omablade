#!/usr/bin/env bash
# Validate the Omarchy plugin surface in a clean staging directory before publishing.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

OMARCHY="${OMARCHY_PATH:-/usr/share/omarchy}"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

bash -n bin/omablade-ctl scripts/install-omarchy.sh scripts/uninstall-omarchy.sh \
  packaging/omarchy/extensions/omarchy/watch.sh packaging/omarchy/extensions/omarchy/run-action
node --check packaging/omarchy/extensions/omarchy/sync.js
node --check packaging/omarchy/extensions/omarchy/watch.js

for f in manifest.json BarWidget.qml Service.qml icon.png preview.png LICENSE README.md bin/omablade-ctl; do
  [[ -e $f ]] || { echo "validate-plugin: missing $f" >&2; exit 1; }
done
if [[ -L bin/omablade-ctl ]]; then
  echo "validate-plugin: plugin files must not be symlinks" >&2
  exit 1
fi

cp manifest.json BarWidget.qml Service.qml icon.png preview.png LICENSE README.md "$STAGE/"
mkdir -p "$STAGE/bin"
cp bin/omablade-ctl "$STAGE/bin/"

if command -v qmllint >/dev/null 2>&1 && [[ -d "$OMARCHY/shell" ]]; then
  qmllint -I "$OMARCHY/shell" BarWidget.qml Service.qml
fi
if command -v omarchy >/dev/null 2>&1; then
  omarchy plugin validate "$STAGE"
else
  echo "validate-plugin: omarchy CLI not found; skipped 'omarchy plugin validate'" >&2
fi
echo "validate-plugin: OK"
