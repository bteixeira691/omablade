#!/usr/bin/env bash
# Package a Linux x86_64 Omablade release executable as a tarball.
#
#   scripts/package-omablade-linux.sh <executable> <output-dir>
#
# Reads SWITCHBLADE_VERSION (default: VERSION) and SWITCHBLADE_BUILD_CHANNEL
# (expected: omablade when set). Writes into <output-dir>:
#   omablade-<version>-linux-x64.tar.gz
#   omablade-<version>-linux-x64.tar.gz.sha256
set -euo pipefail

if [ $# -ne 2 ]; then
  echo "usage: scripts/package-omablade-linux.sh <executable> <output-dir>" >&2
  exit 2
fi

bin=$(realpath "$1")
mkdir -p "$2"
out=$(realpath "$2")
repo_root=$(realpath "$(dirname "$0")/..")

default_ver="0.1.1"
if [ -f "$repo_root/VERSION" ]; then
  default_ver=$(tr -d '[:space:]' < "$repo_root/VERSION")
fi
version="${SWITCHBLADE_VERSION:-$default_ver}"
channel="${SWITCHBLADE_BUILD_CHANNEL:-}"
if [ -n "$channel" ] && [ "$channel" != "omablade" ]; then
  echo "package-omablade-linux.sh: unsupported SWITCHBLADE_BUILD_CHANNEL: $channel (expected omablade)" >&2
  exit 1
fi

for cmd in sha256sum tar gzip; do
  command -v "$cmd" >/dev/null 2>&1 || {
    echo "package-omablade-linux.sh: missing required tool: $cmd" >&2
    exit 1
  }
done

[ -f "$bin" ] && [ -x "$bin" ] || {
  echo "package-omablade-linux.sh: executable not found or not executable: $bin" >&2
  exit 1
}
[ "$(head -c 4 "$bin" | od -An -tx1 | tr -d ' \n')" = "7f454c46" ] || {
  echo "package-omablade-linux.sh: $bin is not an ELF binary" >&2
  exit 1
}

actual=$("$bin" --version)
if [ -n "$channel" ]; then
  expected="switchblade $version ($channel)"
  if [ "$actual" != "$expected" ]; then
    echo "package-omablade-linux.sh: version mismatch: got '$actual', expected '$expected'" >&2
    exit 1
  fi
else
  case "$actual" in
    "switchblade $version ("*) ;;
    *)
      echo "package-omablade-linux.sh: version mismatch: got '$actual', expected 'switchblade $version (<channel>)'" >&2
      exit 1
      ;;
  esac
fi

for f in LICENSE README.md; do
  [ -f "$repo_root/$f" ] || {
    echo "package-omablade-linux.sh: missing required file: $repo_root/$f" >&2
    exit 1
  }
done

asset="omablade-$version-linux-x64.tar.gz"
work=$(mktemp -d "$out/.omablade-package.XXXXXXXX")
trap 'rm -rf "$work"' EXIT

stage="$work/stage"
mkdir -p "$stage"
install -m 0755 "$bin" "$stage/omablade"
install -m 0644 "$repo_root/LICENSE" "$stage/LICENSE"
install -m 0644 "$repo_root/README.md" "$stage/README.md"

tar -czf "$work/$asset" -C "$stage" omablade LICENSE README.md
mv "$work/$asset" "$out/$asset"
(cd "$out" && sha256sum "$asset") > "$out/$asset.sha256"

ls -lh "$out/$asset" "$out/$asset.sha256"
