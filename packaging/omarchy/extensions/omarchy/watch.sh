#!/usr/bin/env bash
# Single-instance watcher for the live Omarchy extension manifest.
DIR="$(cd "$(dirname "$0")" && pwd)"
if [[ -n ${XDG_RUNTIME_DIR:-} && -d $XDG_RUNTIME_DIR && -O $XDG_RUNTIME_DIR && ! -L $XDG_RUNTIME_DIR ]]; then
  RUNTIME="$XDG_RUNTIME_DIR/omablade"
else
  RUNTIME="${TMPDIR:-/tmp}/omablade-$(id -u)"
fi
(umask 077 && mkdir -p "$RUNTIME") || exit 0
[[ -d $RUNTIME && -O $RUNTIME && ! -L $RUNTIME ]] || exit 0
LOCK="$RUNTIME/omarchy-watch.lock"
exec 9>>"$LOCK" || exit 0
flock -n 9 || exit 0
NODE="$(command -v node 2>/dev/null || true)"
[[ -x $NODE ]] || NODE="$HOME/.local/share/mise/installs/node/latest/bin/node"
[[ -x $NODE ]] || exit 0
"$NODE" "$DIR/watch.js" &
child=$!
PIDFILE="$RUNTIME/omarchy-watch.pid"
printf '%s\n' "$child" > "$PIDFILE"
trap 'rm -f "$PIDFILE"; kill "$child" 2>/dev/null || true' EXIT HUP INT TERM
wait "$child"
