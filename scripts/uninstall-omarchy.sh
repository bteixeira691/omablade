#!/usr/bin/env bash
# Remove the Omarchy integration installed by scripts/install-omarchy.sh.
# User data under ~/.config/switchblade is left intact except the Omarchy extension pack.
set -euo pipefail

if [[ -z ${HOME:-} || $HOME != /* ]]; then
  echo "uninstall-omarchy.sh: HOME must be an absolute path" >&2
  exit 1
fi

BIN="$HOME/.local/bin/omablade"
EXT_DIR="$HOME/.config/switchblade/extensions/omarchy"
PLUGIN_ID="io.github.bteixeira691.omablade"
PLUGIN_DIR="$HOME/.config/omarchy/plugins/$PLUGIN_ID"
BINDINGS="$HOME/.config/hypr/bindings.lua"
AUTOSTART="$HOME/.config/hypr/autostart.lua"
DESKTOP="$HOME/.local/share/applications/omablade.desktop"

if [[ -x $BIN ]]; then
  "$BIN" ctl quit >/dev/null 2>&1 || true
  sleep 0.3
fi

# Stop the watcher started by watch.sh. Prefer its PID file; verify the process command line.
if [[ -n ${XDG_RUNTIME_DIR:-} && -d $XDG_RUNTIME_DIR && -O $XDG_RUNTIME_DIR ]]; then
  RUNTIME="$XDG_RUNTIME_DIR/omablade"
else
  RUNTIME="${TMPDIR:-/tmp}/omablade-$(id -u)"
fi
PIDFILE="$RUNTIME/omarchy-watch.pid"
if [[ -r $PIDFILE ]]; then
  pid="$(head -n 1 "$PIDFILE" 2>/dev/null || true)"
  if [[ $pid =~ ^[0-9]+$ ]] && [[ -r /proc/$pid/cmdline ]]; then
    mapfile -d '' -t args < "/proc/$pid/cmdline" || true
    if [[ ${args[0]##*/} == node && ${args[1]:-} == "$EXT_DIR/watch.js" ]]; then
      kill "$pid" 2>/dev/null || true
    fi
  fi
  rm -f "$PIDFILE"
fi
for pid in $(pgrep -f 'extensions/omarchy/watch\.js' 2>/dev/null || true); do
  [[ -r /proc/$pid/cmdline ]] || continue
  mapfile -d '' -t args < "/proc/$pid/cmdline" || true
  if [[ ${args[0]##*/} == node && ${args[1]:-} == "$EXT_DIR/watch.js" ]]; then
    kill "$pid" 2>/dev/null || true
  fi
done

if command -v omarchy >/dev/null 2>&1; then
  omarchy plugin remove "$PLUGIN_ID" --yes >/dev/null 2>&1 || true
fi
rm -rf "$PLUGIN_DIR"
# Non-git script-installed plugins are renamed to hidden backups by omarchy-plugin-remove.
rm -rf -- "$HOME/.config/omarchy/plugins/.${PLUGIN_ID}".bak.*
rm -rf "$EXT_DIR"

if [[ -f $DESKTOP ]] && grep -q '^X-Omablade-Managed=true$' "$DESKTOP"; then
  rm -f "$DESKTOP"
fi

remove_block() {
  local file="$1"
  [[ -f $file ]] || return 0
  local tmp
  tmp="$(mktemp "${file}.omablade.XXXXXX")"
  awk '
    /-- omablade: begin/ { skip = 1; next }
    /-- omablade: end/ { skip = 0; next }
    !skip { print }
  ' "$file" > "$tmp"
  cat "$tmp" > "$file"
  rm -f "$tmp"
}

remove_block "$BINDINGS"
remove_block "$AUTOSTART"
rm -f "$BIN"

if command -v hyprctl >/dev/null 2>&1; then
  hyprctl reload >/dev/null 2>&1 || true
fi

echo "Omablade removed from Omarchy. Your ~/.config/switchblade data was kept."
