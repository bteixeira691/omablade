#!/usr/bin/env bash
# Build Omablade and install it for Omarchy: binary, live Omarchy menu extension pack,
# Alt+Space binding + autostart, and the Omarchy shell plugin (bar widget + service).
set -euo pipefail

if [[ -z ${HOME:-} || $HOME != /* || $HOME == *$'\n'* || $HOME == *$'\r'* ]]; then
  echo "install-omarchy.sh: HOME must be an absolute path without control characters" >&2
  exit 1
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

BIN_DIR="$HOME/.local/bin"
BIN="$BIN_DIR/omablade"
EXT_DIR="$HOME/.config/switchblade/extensions/omarchy"
PLUGIN_ID="io.github.bteixeira691.omablade"
PLUGIN_DIR="$HOME/.config/omarchy/plugins/$PLUGIN_ID"
BINDINGS="$HOME/.config/hypr/bindings.lua"
AUTOSTART="$HOME/.config/hypr/autostart.lua"
WGPU_DIR="$HOME/.local/wgpu-native"
WGPU_URL="https://github.com/gfx-rs/wgpu-native/releases/download/v29.0.1.1/wgpu-linux-x86_64-release.zip"
WGPU_SHA="95a4d90c071005a98d03eab348beaa6b07e16eb00d1dcdb9f8348f75eb97ec5a"

FORCE_BUILD=0
NO_BIND=0
NO_PLUGIN=0
FORCE_PLUGIN=0
while (( $# > 0 )); do
  case "$1" in
    --build) FORCE_BUILD=1 ;;
    --no-bind) NO_BIND=1 ;;
    --no-plugin) NO_PLUGIN=1 ;;
    --force-plugin) FORCE_PLUGIN=1 ;;
    -h|--help)
      cat <<'USAGE'
Usage: scripts/install-omarchy.sh [--build] [--no-bind] [--no-plugin] [--force-plugin]

  --build         rebuild the binary even when .build/switchblade already exists
  --no-bind       do not add Alt+Space / autostart entries to ~/.config/hypr
  --no-plugin     do not install/enable the Omarchy shell plugin
  --force-plugin  overwrite a git-managed Omarchy plugin directory with these files
USAGE
      exit 0
      ;;
    *) echo "install-omarchy.sh: unknown argument $1" >&2; exit 2 ;;
  esac
  shift
done

if [[ "$(uname -s)" != Linux ]]; then
  echo "install-omarchy.sh: this installer is for Linux/Omarchy x86_64." >&2
  exit 1
fi

CLEANUP=""
cleanup() {
  if [[ -n $CLEANUP ]]; then rm -rf "$CLEANUP"; fi
}
trap cleanup EXIT

shell_quote_single() {
  local s="$1"
  s=${s//\'/\'\\\'\'}
  printf "'%s'" "$s"
}

lua_quote() {
  local s="$1"
  s=${s//\\/\\\\}
  s=${s//\"/\\\"}
  s=${s//$'\n'/\\n}
  s=${s//$'\r'/\\r}
  printf '"%s"' "$s"
}

ensure_wgpu() {
  if [[ -n ${WGPU_NATIVE_PREFIX:-} ]]; then
    if [[ ! -f "$WGPU_NATIVE_PREFIX/include/webgpu/webgpu.h" || ! -f "$WGPU_NATIVE_PREFIX/lib/libwgpu_native.a" ]]; then
      echo "install-omarchy.sh: WGPU_NATIVE_PREFIX=$WGPU_NATIVE_PREFIX lacks include/webgpu/webgpu.h or lib/libwgpu_native.a" >&2
      exit 1
    fi
    return 0
  fi
  if [[ -f /usr/local/include/webgpu/webgpu.h && -f /usr/local/lib/libwgpu_native.a ]]; then return 0; fi
  if [[ -f "$WGPU_DIR/include/webgpu/webgpu.h" && -f "$WGPU_DIR/lib/libwgpu_native.a" ]]; then return 0; fi
  command -v curl >/dev/null 2>&1 || { echo "install-omarchy.sh: curl is required to fetch wgpu-native" >&2; exit 1; }
  command -v unzip >/dev/null 2>&1 || { echo "install-omarchy.sh: unzip is required to fetch wgpu-native" >&2; exit 1; }
  echo "==> downloading pinned wgpu-native SDK into $WGPU_DIR"
  CLEANUP="$(mktemp -d)"
  curl -fsSL "$WGPU_URL" -o "$CLEANUP/wgpu.zip"
  echo "$WGPU_SHA  $CLEANUP/wgpu.zip" | sha256sum -c -
  unzip -qo "$CLEANUP/wgpu.zip" -d "$CLEANUP/wgpu"
  mkdir -p "$WGPU_DIR/include/webgpu" "$WGPU_DIR/lib"
  cp -R "$CLEANUP/wgpu/include/webgpu/." "$WGPU_DIR/include/webgpu/"
  cp "$CLEANUP/wgpu/lib/libwgpu_native.a" "$WGPU_DIR/lib/libwgpu_native.a"
  rm -rf "$CLEANUP"
  CLEANUP=""
}

strip_block() {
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

append_block() {
  local file="$1" block="$2"
  printf '\n%s\n' "$block" >> "$file"
}

has_alt_space_binding() {
  if command -v omarchy >/dev/null 2>&1; then
    omarchy menu keybindings --print 2>/dev/null | grep -Eq '^ALT \+ SPACE[[:space:]]' && return 0
    return 1
  fi
  if grep -R -E --include='*.lua' -n "(o|hl)\.bind[[:space:]]*\([[:space:]]*['\"]ALT \+ SPACE['\"]" \
      "$HOME/.config/hypr" /usr/share/omarchy/default/hypr 2>/dev/null | grep -vq ':[[:space:]]*--'; then
    return 0
  fi
  return 1
}

# 1. Build if needed.
if [[ $FORCE_BUILD == 1 || ! -x "$ROOT/.build/switchblade" ]]; then
  ensure_wgpu
  if [[ ! -x "$ROOT/.toolchain/0.0.26/blood" ]]; then
    echo "==> installing pinned Blood toolchain"
    "$ROOT/scripts/install-toolchain.sh"
  fi
  echo "==> building Omablade"
  SWITCHBLADE_RUN_TESTS=0 "$ROOT/scripts/build-linux.sh"
fi

daemon_running() {
  "$1" ctl status 2>/dev/null | grep -q '"running":true'
}

# 2. Install the executable as `omablade`, replacing any running old daemon afterwards.
install -d -m 0755 "$BIN_DIR"
install -m 0755 "$ROOT/.build/switchblade" "$BIN"
echo "==> installed $BIN"
if daemon_running "$BIN"; then
  "$BIN" ctl quit >/dev/null 2>&1 || true
  sleep 0.3
fi

# 3. Install the live Omarchy menu extension pack (submenus, guards, live state).
echo "==> installing Omarchy extension pack"
install -d -m 0755 "$EXT_DIR"
install -m 0755 \
  "$ROOT/packaging/omarchy/extensions/omarchy/sync.js" \
  "$ROOT/packaging/omarchy/extensions/omarchy/watch.js" \
  "$ROOT/packaging/omarchy/extensions/omarchy/watch.sh" \
  "$ROOT/packaging/omarchy/extensions/omarchy/run-action" \
  "$EXT_DIR/"

NODE="$(command -v node 2>/dev/null || true)"
if [[ -z $NODE && -x "$HOME/.local/share/mise/installs/node/latest/bin/node" ]]; then
  NODE="$HOME/.local/share/mise/installs/node/latest/bin/node"
fi
if [[ -n $NODE ]]; then
  ( cd "$EXT_DIR" && "$NODE" "$EXT_DIR/sync.js" )
  echo "==> generated Omarchy menu commands"
else
  echo "warning: Node.js not found; the live Omarchy menu pack was copied but not generated." >&2
  echo "         Install Node (e.g. 'omarchy pkg add nodejs') and run: node $EXT_DIR/sync.js" >&2
fi

# 4. Install the Omarchy shell plugin (bar widget + service; Super+Space entry).
if [[ $NO_PLUGIN == 0 ]] && [[ -d "$HOME/.config/omarchy" ]]; then
  if [[ -d "$PLUGIN_DIR/.git" && $FORCE_PLUGIN == 0 ]]; then
    echo "==> plugin $PLUGIN_ID is git-managed; updating with omarchy plugin update"
    if command -v omarchy >/dev/null 2>&1; then
      omarchy plugin update "$PLUGIN_ID" --yes || echo "warning: omarchy plugin update failed; run it manually after pushing/pulling." >&2
    else
      echo "warning: omarchy CLI missing; update $PLUGIN_DIR manually." >&2
    fi
  else
    echo "==> installing Omarchy plugin $PLUGIN_ID"
    PLUGIN_PARENT="$(dirname "$PLUGIN_DIR")"
    mkdir -p "$PLUGIN_PARENT"
    STAGE="$(mktemp -d "$PLUGIN_PARENT/.omablade-stage.XXXXXX")"
    CLEANUP="$STAGE"
    cp "$ROOT/manifest.json" "$ROOT/BarWidget.qml" "$ROOT/Service.qml" \
       "$ROOT/icon.png" "$ROOT/preview.png" "$ROOT/LICENSE" "$ROOT/README.md" "$STAGE/"
    mkdir -p "$STAGE/bin"
    cp "$ROOT/bin/omablade-ctl" "$STAGE/bin/"
    chmod 0755 "$STAGE" "$STAGE/bin" "$STAGE/bin/omablade-ctl"
    chmod 0644 "$STAGE/manifest.json" "$STAGE/BarWidget.qml" "$STAGE/Service.qml" \
      "$STAGE/icon.png" "$STAGE/preview.png" "$STAGE/LICENSE" "$STAGE/README.md"
    omarchy plugin validate "$STAGE" || { rm -rf "$STAGE"; CLEANUP=""; exit 1; }

    OLD=""
    if [[ -e $PLUGIN_DIR ]]; then
      OLD="${PLUGIN_DIR}.old.$$"
      mv "$PLUGIN_DIR" "$OLD" || { rm -rf "$STAGE"; CLEANUP=""; exit 1; }
    fi
    if mv "$STAGE" "$PLUGIN_DIR"; then
      CLEANUP=""
      if [[ -n $OLD ]]; then rm -rf "$OLD"; fi
    else
      rm -rf "$STAGE"
      CLEANUP=""
      if [[ -n $OLD ]]; then mv "$OLD" "$PLUGIN_DIR" || true; fi
      echo "install-omarchy.sh: failed to install plugin into $PLUGIN_DIR" >&2
      exit 1
    fi
  fi

  if command -v omarchy-shell >/dev/null 2>&1; then
    omarchy-shell shell rescanPlugins >/dev/null 2>&1 || true
  fi
  if command -v omarchy >/dev/null 2>&1; then
    FOUND=0
    for _ in {1..20}; do
      if omarchy plugin list --json 2>/dev/null | grep -q "\"id\"[[:space:]]*:[[:space:]]*\"$PLUGIN_ID\""; then
        FOUND=1
        break
      fi
      sleep 0.1
    done
    if (( FOUND )); then
      omarchy plugin enable "$PLUGIN_ID" --section right >/dev/null 2>&1 \
        || echo "warning: could not enable $PLUGIN_ID; run: omarchy plugin enable $PLUGIN_ID --section right" >&2
    elif command -v omarchy-shell >/dev/null 2>&1; then
      echo "warning: omarchy-shell has not discovered $PLUGIN_ID yet; run: omarchy plugin enable $PLUGIN_ID --section right" >&2
    else
      echo "warning: omarchy-shell is not running; after login run: omarchy plugin enable $PLUGIN_ID --section right" >&2
    fi
  else
    echo "warning: omarchy CLI not found; after installing Omarchy run: omarchy plugin enable $PLUGIN_ID --section right" >&2
  fi
fi

# 5. Hyprland: managed Alt+Space binding and daemon autostart (refresh in place).
if [[ $NO_BIND == 0 ]]; then
  install -d -m 0755 "$(dirname "$BINDINGS")" "$(dirname "$AUTOSTART")"
  touch "$BINDINGS" "$AUTOSTART"

  TOGGLE_CMD="$(lua_quote "$(shell_quote_single "$BIN") --toggle")"
  BACKGROUND_CMD="$(lua_quote "$(shell_quote_single "$BIN") --background")"
  WATCH_CMD="$(lua_quote "$(shell_quote_single "$EXT_DIR/watch.sh")")"

  if grep -q -- '-- omablade: begin' "$BINDINGS"; then
    strip_block "$BINDINGS"
    append_block "$BINDINGS" "-- omablade: begin
o.bind(\"ALT + SPACE\", \"Omablade\", $TOGGLE_CMD)
-- omablade: end"
    echo "==> refreshed Alt+Space binding for Omablade"
  elif has_alt_space_binding; then
    echo "warning: Alt+Space is already bound; leaving it alone." >&2
    echo "         Add manually: o.bind(\"ALT + SPACE\", \"Omablade\", $(shell_quote_single "$BIN") --toggle)" >&2
  else
    append_block "$BINDINGS" "-- omablade: begin
o.bind(\"ALT + SPACE\", \"Omablade\", $TOGGLE_CMD)
-- omablade: end"
    echo "==> bound Alt+Space to Omablade"
  fi

  if grep -q -- '-- omablade: begin' "$AUTOSTART"; then strip_block "$AUTOSTART"; fi
  append_block "$AUTOSTART" "-- omablade: begin
o.exec_on_start($BACKGROUND_CMD)
o.exec_on_start($WATCH_CMD)
-- omablade: end"

  if command -v hyprctl >/dev/null 2>&1; then
    hyprctl reload >/dev/null 2>&1 || true
  fi
fi

# 6. Start the daemon now (after any old daemon was stopped in step 2).
if ! daemon_running "$BIN"; then
  if command -v setsid >/dev/null 2>&1; then
    setsid -f "$BIN" --background </dev/null >/dev/null 2>&1 || true
  else
    nohup "$BIN" --background </dev/null >/dev/null 2>&1 &
  fi
  for _ in {1..20}; do
    daemon_running "$BIN" && break
    sleep 0.1
  done
fi

echo "==> Omablade is ready. Press Alt+Space to open it."
