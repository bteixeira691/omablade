#!/usr/bin/env bash
# Deterministic regression tests for omablade-ctl binary/extension ownership.
# Everything runs against temporary HOME/XDG trees and a throwaway repo copy.
set -euo pipefail
umask 022

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
REAL_NODE="$(command -v node)"
TMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/omablade-ctl-test.XXXXXX")"
BASE_PATH="$PATH"
PIDS=()
unset SWITCHBLADE_HOME

cleanup() {
  local pid
  if (( ${#PIDS[@]} > 0 )); then
    for pid in "${PIDS[@]}"; do
      kill "$pid" 2>/dev/null || true
    done
  fi
  rm -rf "$TMP_ROOT"
}
trap cleanup EXIT

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

assert_eq() {
  local expected=$1 actual=$2 msg=$3
  [[ $expected == "$actual" ]] || fail "$msg: expected [$expected], got [$actual]"
}

assert_contains() {
  local file=$1 needle=$2 msg=$3
  if ! grep -qF -- "$needle" "$file"; then
    echo "--- $file ---" >&2
    cat "$file" >&2
    fail "$msg: missing [$needle]"
  fi
}

assert_str_contains() {
  local hay=$1 needle=$2 msg=$3
  [[ $hay == *"$needle"* ]] || fail "$msg: missing [$needle] in [$hay]"
}

sha256() {
  sha256sum "$1" | awk '{print $1}'
}

mode_of() {
  stat -c '%a' "$1"
}

receipt_field() {
  local file=$1 field=$2
  awk -F= -v key="$field" '$1 == key { print substr($0, length(key) + 2); exit }' "$file"
}

tsv_field() {
  local file=$1 tag=$2
  awk -F'\t' -v want="$tag" '
    { sub(/\r$/, "") }
    $1 == want { print $2; exit }
  ' "$file"
}

# No-op tools so uninstall/install never talk to the real desktop stack.
STUB_BIN="$TMP_ROOT/stubbin"
mkdir -p "$STUB_BIN"
cat > "$STUB_BIN/node" <<'SH'
#!/usr/bin/env bash
for arg in "$@"; do
  case "$arg" in
    */watch.js) exit 0 ;;
    */sync.js) exec "$REAL_NODE_BIN" "$@" ;;
  esac
done
exit 0
SH
cat > "$STUB_BIN/omarchy" <<'SH'
#!/usr/bin/env bash
if [[ ${1:-} == plugin && ${2:-} == list ]]; then
  enabled=true
  [[ -f $HOME/.config/omarchy/stub-plugin-disabled ]] && enabled=false
  printf '[{"id":"io.github.bteixeira691.omablade","enabled":%s}]\n' "$enabled"
  exit 0
fi
if [[ ${1:-} == menu && ${2:-} == keybindings && ${3:-} == --print ]]; then
  [[ -f $HOME/.config/omarchy/stub-keybindings-fail ]] && exit 1
  if [[ -f $HOME/.config/omarchy/stub-keybindings.txt ]]; then
    cat "$HOME/.config/omarchy/stub-keybindings.txt"
  fi
  exit 0
fi
exit 0
SH
cat > "$STUB_BIN/omarchy-shell" <<'SH'
#!/usr/bin/env bash
exit 0
SH
cat > "$STUB_BIN/omarchy-launch-tui" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$HOME/terminal-launch.log"
exit 0
SH
cat > "$STUB_BIN/hyprctl" <<'SH'
#!/usr/bin/env bash
exit 0
SH
cat > "$STUB_BIN/gh" <<'SH'
#!/usr/bin/env bash
if [[ -n ${OMABLADE_GH_LOG:-} ]]; then
  printf '%s\n' "$*" >> "$OMABLADE_GH_LOG"
fi
if [[ ${1:-} == attestation && ${2:-} == verify ]]; then
  [[ -n ${OMABLADE_TEST_FAIL_ATTEST:-} && -f ${OMABLADE_TEST_FAIL_ATTEST:-} ]] && exit 1
  exit 0
fi
exit 0
SH
cat > "$STUB_BIN/opencode" <<'SH'
#!/usr/bin/env bash
state="$HOME/.test-opencode"
mkdir -p "$state"
if [[ ${1:-} == service ]]; then
  if [[ -f "$state/no-service" ]]; then
    exit 1
  fi
  case "${2:-}" in
    --help)
      printf 'SUBCOMMANDS\n  start      Start the background server\n  stop       Stop the background server\n  status     Show background server status\n'
      ;;
    status)
      if [[ -f "$state/running" ]]; then
        printf 'http://127.0.0.1:49374\n'
      else
        printf 'stopped\n'
      fi
      ;;
    start)
      if [[ -f "$state/fail-start" ]]; then
        printf 'port 49374 already in use\n' >&2
        exit 1
      fi
      : > "$state/running"
      printf 'http://127.0.0.1:49374\n'
      ;;
    stop)
      rm -f "$state/running"
      ;;
    *)
      exit 1
      ;;
  esac
  exit 0
fi
if [[ ${1:-} == serve ]]; then
  if [[ ${2:-} == --help ]]; then
    printf 'FLAGS\n  --service\n'
    exit 0
  fi
  printf '%s\n' "$*" >> "$state/serve.log"
  trap 'exit 0' TERM INT
  while :; do sleep 0.2; done
fi
exit 1
SH
chmod 0755 "$STUB_BIN"/*

# Emulate `omablade config set <key> <value>` for stub binaries in install tests.
STUB_CONFIG_HELPER="$TMP_ROOT/stub-config-set"
cat > "$STUB_CONFIG_HELPER" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
[[ ${1:-} == config && ${2:-} == set && $# -eq 4 ]] || exit 2
key=$3 value=$4
case "$key" in
  corner_radius) tag=CR ;;
  font_family) tag=FN ;;
  *) exit 2 ;;
esac
if [[ -n ${SWITCHBLADE_HOME:-} ]]; then
  cfg_dir="${SWITCHBLADE_HOME%/}/config"
else
  cfg_dir="$HOME/.config/switchblade"
fi
mkdir -p "$cfg_dir"
chmod 0700 "$cfg_dir"
overrides="$cfg_dir/overrides.tsv"
tmp="$(mktemp "$cfg_dir/.overrides.XXXXXX")"
{
  printf '# switchblade-overrides v2\n'
  if [[ -r $overrides ]]; then
    while IFS= read -r line || [[ -n $line ]]; do
      [[ -z $line || $line == '#'* ]] && continue
      [[ ${line%%$'\t'*} == "$tag" ]] && continue
      printf '%s\n' "$line"
    done < "$overrides"
  fi
  printf '%s\t%s\n' "$tag" "$value"
} > "$tmp"
chmod 0600 "$tmp"
mv -f "$tmp" "$overrides"
SH
chmod 0755 "$STUB_CONFIG_HELPER"
STUB_PATH="$STUB_BIN:$BASE_PATH"
TEST_PATH="$STUB_PATH"

# Toolchain without Node so find_node/command -v node fail deterministically.
NO_NODE_BIN="$TMP_ROOT/nonodebin"
mkdir -p "$NO_NODE_BIN"
link_tool() {
  local tool=$1 path
  path="$(type -P "$tool" 2>/dev/null || true)"
  if [[ -n $path && $path == /* ]]; then
    ln -sf "$path" "$NO_NODE_BIN/$tool"
  fi
}
for tool in \
  bash sh env awk sed grep egrep cat cp mv rm rmdir mkdir ln chmod install \
  cmp mktemp stat sha256sum realpath readlink dirname basename tr wc cut head tail \
  sort find date sleep setsid uname id kill pgrep pkill ps flock tar gzip curl \
  xargs test true false touch dd seq mkfifo; do
  link_tool "$tool"
done
NO_NODE_PATH="$NO_NODE_BIN"

write_prebuilt_binary() {
  local path=$1 version=$2 tag=${3:-}
  mkdir -p "${path%/*}"
  cat > "$path" <<SH
#!/usr/bin/env bash
if [[ \${1:-} == config && \${2:-} == set ]]; then
  "$STUB_CONFIG_HELPER" "\$@"
  exit \$?
fi
if [[ \${1:-} == --version ]]; then
  printf 'switchblade $version (omablade)\n'
  exit 0
fi
if [[ \${1:-} == ctl && \${2:-} == status ]]; then
  printf '{"running":true}\n'
  exit 0
fi
exit 0
SH
  if [[ -n $tag ]]; then printf '# %s\n' "$tag" >> "$path"; fi
  chmod 0755 "$path"
}

# Replace scripts/build-linux.sh with a deterministic local source-build stub.
install_source_build_stub() {
  local repo=$1 version blood_tag
  version="$(tr -d '[:space:]' < "$repo/VERSION")"
  blood_tag="$(sed -n 's/^BLOOD_TAG="\([^"]*\)".*/\1/p' "$repo/scripts/toolchain.sh" | head -n 1)"
  [[ -n $blood_tag ]] || fail "cannot read pinned Blood version from $repo/scripts/toolchain.sh"
  mkdir -p "$repo/.toolchain/$blood_tag"
  printf '#!/usr/bin/env bash\nexit 0\n' > "$repo/.toolchain/$blood_tag/blood"
  chmod 0755 "$repo/.toolchain/$blood_tag/blood"
  cat > "$repo/scripts/build-linux.sh" <<SH
#!/usr/bin/env bash
set -euo pipefail
repo="\$(cd "\$(dirname "\$0")/.." && pwd)"
mkdir -p "\$repo/.build"
cat > "\$repo/.build/switchblade" <<'BIN'
#!/usr/bin/env bash
if [[ \${1:-} == config && \${2:-} == set ]]; then
  "$STUB_CONFIG_HELPER" "\$@"
  exit \$?
fi
if [[ \${1:-} == --version ]]; then
  printf 'switchblade $version (omablade)\n'
  exit 0
fi
if [[ \${1:-} == ctl && \${2:-} == status ]]; then
  printf '{"running":true}\n'
  exit 0
fi
exit 0
BIN
printf '# source-build-stub\n' >> "\$repo/.build/switchblade"
chmod 0755 "\$repo/.build/switchblade"
SH
  chmod 0755 "$repo/scripts/build-linux.sh"
}

make_release_asset() {
  local base=$1 version=$2 bin=$3
  local asset="omablade-$version-linux-x64.tar.gz"
  local tag_dir="$base/omablade-v$version"
  local stage
  mkdir -p "$tag_dir"
  stage="$(mktemp -d "$CASE_DIR/release-stage.XXXXXX")"
  install -m 0755 "$bin" "$stage/omablade"
  tar -czf "$tag_dir/$asset" -C "$stage" omablade
  rm -rf "$stage"
  (cd "$tag_dir" && sha256sum "$asset") > "$tag_dir/$asset.sha256"
}

write_stub_binary() {
  local path=$1 version=${2:-v1}
  mkdir -p "${path%/*}"
  cat > "$path" <<STUB
#!/usr/bin/env bash
if [[ -n \${OMABLADE_STUB_MARKER:-} ]]; then
  printf '%s\n' "\$*" >> "\$OMABLADE_STUB_MARKER"
fi
if [[ \${1:-} == config && \${2:-} == set ]]; then
  "$STUB_CONFIG_HELPER" "\$@"
  exit \$?
fi
if [[ \${1:-} == ctl && \${2:-} == status ]]; then
  printf '{"running":true}\n'
  exit 0
fi
exit 0
STUB
  printf '# stub %s\n' "$version" >> "$path"
  chmod 0755 "$path"
}

write_persistent_stub_binary() {
  local path=$1 rundir=$2
  mkdir -p "${path%/*}"
  cat > "$path" <<STUB
#!/usr/bin/env bash
if [[ \${1:-} == ctl && \${2:-} == status ]]; then
  if [[ -f "$rundir/running" ]]; then
    printf '{"running":true}\n'
  else
    printf '{"running":false}\n'
  fi
  exit 0
fi
if [[ \${1:-} == --background ]]; then
  mkdir -p "$rundir"
  printf '%s\n' "\$\$" > "$rundir/pid"
  : > "$rundir/running"
  while true; do sleep 1; done
fi
if [[ \${1:-} == ctl && \${2:-} == quit ]]; then
  if [[ -f "$rundir/pid" ]]; then kill "\$(cat "$rundir/pid")" 2>/dev/null || true; fi
  rm -f "$rundir/running" "$rundir/pid"
  exit 0
fi
exit 0
STUB
  chmod 0755 "$path"
}

write_stateful_stub_binary() {
  local path=$1 rundir=$2
  mkdir -p "${path%/*}"
  cat > "$path" <<STUB
#!/usr/bin/env bash
if [[ \${1:-} == ctl && \${2:-} == status ]]; then
  if [[ -f "$rundir/running" ]]; then
    printf '{"running":true}\n'
  else
    printf '{"running":false}\n'
  fi
  exit 0
fi
if [[ \${1:-} == --background ]]; then
  mkdir -p "$rundir"
  : > "$rundir/running"
  exit 0
fi
if [[ \${1:-} == ctl && \${2:-} == quit ]]; then
  rm -f "$rundir/running"
  exit 0
fi
exit 0
STUB
  chmod 0755 "$path"
}

make_omarchy() {
  local dir=$1 label=${2:-About}
  mkdir -p "$dir/shell/plugins/menu" "$dir/default/omarchy"
  cat > "$dir/shell/plugins/menu/MenuModel.js" <<'JS'
'use strict';
module.exports = {
  parseMenuJsonc(text) { return JSON.parse(text); },
  mergeMenuSources(defItems) {
    const items = {
      root: {
        id: 'root', parent: '', label: 'Omarchy', kind: 'menu',
        when: '', checked: '', disabled: '',
        aliases: [], searchTerms: [], description: '',
      },
    };
    const itemOrder = ['root'];
    for (const def of defItems) {
      const id = String(def.id);
      items[id] = {
        id,
        parent: def.parent || 'root',
        kind: def.kind || 'action',
        label: def.label || id,
        action: def.action || '',
        icon: def.icon || '',
        target: '',
        aliases: [],
        searchTerms: [],
        description: '',
        when: '',
        checked: '',
        disabled: '',
      };
      itemOrder.push(id);
    }
    return { items, itemOrder };
  },
  guardScript() { return ''; },
  isVisible() { return true; },
  swapProviderRows(items, itemOrder) { return { items, itemOrder }; },
  isDisabled() { return false; },
  labelFor(entry) { return entry.label || entry.id; },
  parentPathFor() { return 'Omarchy'; },
};
JS
  printf '[{"id":"about","label":"%s","kind":"action"}]\n' "$label" \
    > "$dir/default/omarchy/omarchy-menu.jsonc"
}

make_fake_repo() {
  local dest=$1
  mkdir -p "$dest/bin" "$dest/.build" \
    "$dest/packaging/omarchy/extensions/omarchy" "$dest/scripts"
  cp "$ROOT/bin/omablade-ctl" "$dest/bin/omablade-ctl"
  cp "$ROOT/manifest.json" "$dest/manifest.json"
  if [[ -f $ROOT/icon.png ]]; then
    cp "$ROOT/icon.png" "$dest/icon.png"
  fi
  cp "$ROOT/scripts/build-linux.sh" "$dest/scripts/build-linux.sh"
  cp "$ROOT/scripts/toolchain.sh" "$dest/scripts/toolchain.sh"
  cp "$ROOT/VERSION" "$dest/VERSION"
  cp "$ROOT/packaging/omarchy/extensions/omarchy/fallback.toml.in" \
    "$dest/packaging/omarchy/extensions/omarchy/fallback.toml.in"
  local f
  for f in sync.js watch.js watch.sh run-action; do
    cp "$ROOT/packaging/omarchy/extensions/omarchy/$f" \
      "$dest/packaging/omarchy/extensions/omarchy/$f"
  done
  write_stub_binary "$dest/.build/switchblade" v1
}

CASE_DIR=""
CASE_REPO=""
CASE_OMARCHY=""
CASE_HOME=""
CASE_WGPU=""
LAST_OUT=""
LAST_ERR=""
LAST_DOCTOR_RC=0

new_case() {
  local name=$1
  CASE_DIR="$TMP_ROOT/$name"
  mkdir -p "$CASE_DIR"
  CASE_REPO="$CASE_DIR/repo"
  make_fake_repo "$CASE_REPO"
  CASE_OMARCHY="$CASE_DIR/omarchy"
  make_omarchy "$CASE_OMARCHY" "About"
  CASE_WGPU="$CASE_DIR/wgpu"
  mkdir -p "$CASE_WGPU/include/webgpu" "$CASE_WGPU/lib"
  : > "$CASE_WGPU/include/webgpu/webgpu.h"
  : > "$CASE_WGPU/lib/libwgpu_native.a"
}

new_home() {
  local name=$1
  CASE_HOME="$CASE_DIR/$name"
  rm -rf "$CASE_HOME"
  mkdir -p "$CASE_HOME/.config" "$CASE_HOME/.local/state" \
    "$CASE_HOME/.local/share" "$CASE_HOME/.cache" \
    "$CASE_HOME/.run" "$CASE_HOME/.tmp"
  chmod 0700 "$CASE_HOME/.run"
}

run_ctl() {
  local home=$1
  shift
  env HOME="$home" \
    XDG_CONFIG_HOME="$home/.config" \
    XDG_STATE_HOME="$home/.local/state" \
    XDG_DATA_HOME="$home/.local/share" \
    XDG_CACHE_HOME="$home/.cache" \
    XDG_RUNTIME_DIR="$home/.run" \
    TMPDIR="$home/.tmp" \
    PATH="$TEST_PATH" \
    OMARCHY_PATH="$CASE_OMARCHY" \
    REAL_NODE_BIN="$REAL_NODE" \
    WGPU_NATIVE_PREFIX="$CASE_WGPU" \
    "$CASE_REPO/bin/omablade-ctl" "$@"
}

ctl_ok() {
  local home=$1
  shift
  if ! run_ctl "$home" "$@" >"$CASE_DIR/ctl.out" 2>"$CASE_DIR/ctl.err"; then
    echo "unexpected failure: $*" >&2
    cat "$CASE_DIR/ctl.out" >&2
    cat "$CASE_DIR/ctl.err" >&2
    exit 1
  fi
  LAST_OUT="$(<"$CASE_DIR/ctl.out")"
  LAST_ERR="$(<"$CASE_DIR/ctl.err")"
}

ctl_fail() {
  local home=$1
  shift
  if run_ctl "$home" "$@" >"$CASE_DIR/ctl.out" 2>"$CASE_DIR/ctl.err"; then
    echo "unexpected success: $*" >&2
    cat "$CASE_DIR/ctl.out" >&2
    cat "$CASE_DIR/ctl.err" >&2
    exit 1
  fi
  LAST_OUT="$(<"$CASE_DIR/ctl.out")"
  LAST_ERR="$(<"$CASE_DIR/ctl.err")"
}

write_extension_receipt() {
  local state_dir=$1 ext_dir=$2 manifest_hash=${3:-}
  mkdir -p "$state_dir"
  chmod 0700 "$state_dir"
  {
    printf 'version=1\n'
    printf 'directory=%s\n' "$(realpath -m -- "$ext_dir")"
    if [[ -n $manifest_hash ]]; then
      printf 'switchblade.toml=%s\n' "$manifest_hash"
    fi
  } > "$state_dir/extensions.state"
  chmod 0600 "$state_dir/extensions.state"
}

run_sync_child() {
  local home=$1 ext_dir=$2
  env HOME="$home" \
    XDG_CONFIG_HOME="$home/.config" \
    XDG_STATE_HOME="$home/.local/state" \
    OMARCHY_PATH="$CASE_OMARCHY" \
    "$REAL_NODE" "$ext_dir/sync.js" \
    >"$CASE_DIR/sync.out" 2>"$CASE_DIR/sync.err"
}

run_doctor() {
  local home=$1
  if run_ctl "$home" doctor >"$CASE_DIR/doctor.out" 2>"$CASE_DIR/doctor.err"; then
    LAST_DOCTOR_RC=0
  else
    LAST_DOCTOR_RC=$?
  fi
  LAST_OUT="$(<"$CASE_DIR/doctor.out")"
  LAST_ERR="$(<"$CASE_DIR/doctor.err")"
}

status_field() {
  receipt_field "$1" "$2"
}

# 1. Fresh install writes static files, receipt, modes; preserves unrelated file.
test_fresh_install() {
  echo "== test 1: fresh install"
  new_case test1
  local h ext state receipt
  new_home fresh
  h=$CASE_HOME
  ext="$h/.config/switchblade/extensions/omarchy"
  state="$h/.local/state/omablade"
  receipt="$state/extensions.state"
  mkdir -p "$ext"
  printf 'keep me\n' > "$ext/unrelated.txt"

  ctl_ok "$h" install --no-plugin

  assert_eq "keep me" "$(<"$ext/unrelated.txt")" "unrelated file changed"
  local f
  for f in sync.js watch.js watch.sh run-action; do
    [[ -f $ext/$f ]] || fail "missing installed $f"
    [[ -x $ext/$f ]] || fail "installed $f is not executable"
    assert_eq "$(sha256 "$CASE_REPO/packaging/omarchy/extensions/omarchy/$f")" \
      "$(sha256 "$ext/$f")" "installed $f differs from source"
  done
  [[ -f $ext/switchblade.toml ]] || fail "manifest was not generated"
  [[ -f $receipt ]] || fail "extension receipt missing"
  assert_eq 600 "$(mode_of "$receipt")" "extension receipt mode"
  assert_eq 700 "$(mode_of "$state")" "state directory mode"
  assert_eq 1 "$(receipt_field "$receipt" version)" "receipt version"
  assert_eq "$(realpath -m -- "$ext")" "$(receipt_field "$receipt" directory)" \
    "receipt directory"
  for f in sync.js watch.js watch.sh run-action; do
    assert_eq "$(sha256 "$ext/$f")" "$(receipt_field "$receipt" "$f")" \
      "receipt hash for $f"
  done
  assert_eq "$(sha256 "$ext/switchblade.toml")" \
    "$(receipt_field "$receipt" switchblade.toml)" "receipt manifest hash"
  local status="$state/menu-sync.status"
  [[ -f $status ]] || fail "menu sync status missing after install"
  assert_eq 600 "$(mode_of "$status")" "menu sync status mode"
  assert_eq 1 "$(status_field "$status" version)" "menu sync status version"
  assert_eq ok "$(status_field "$status" status)" "menu sync status value"
  assert_eq install "$(status_field "$status" source)" "menu sync status source"
  assert_eq "$ext/switchblade.toml" "$(status_field "$status" manifest)" \
    "menu sync status manifest path"
  assert_eq "$(sha256 "$ext/switchblade.toml")" \
    "$(status_field "$status" manifest_sha256)" "menu sync status manifest hash"
  assert_eq "$(wc -c < "$ext/switchblade.toml" | tr -d '[:space:]')" \
    "$(status_field "$status" manifest_bytes)" "menu sync status manifest bytes"
  assert_eq 0 "$(status_field "$status" trimmed)" "menu sync status trimmed"
  [[ -x $h/.local/bin/omablade ]] || fail "native binary not installed"
  [[ -L $h/.local/bin/omablade-ctl ]] || fail "CLI not linked"
  [[ -f $h/.local/share/applications/omablade.desktop ]] || fail "desktop entry missing"
  echo "  ok"
}

# 2. Pre-existing foreign extension files without a receipt are refused untouched.
test_preexisting_foreign() {
  echo "== test 2: pre-existing foreign extension files"
  new_case test2
  local h ext receipt f
  for f in sync.js switchblade.toml; do
    new_home "foreign-${f//./-}"
    h=$CASE_HOME
    ext="$h/.config/switchblade/extensions/omarchy"
    receipt="$h/.local/state/omablade/extensions.state"
    mkdir -p "$ext"
    printf 'foreign %s\n' "$f" > "$ext/$f"
    chmod 0755 "$ext/$f"
    local before
    before="$(sha256 "$ext/$f")"

    ctl_fail "$h" install --no-plugin
    assert_str_contains "$LAST_ERR" "found existing extension files" \
      "expected legacy-file refusal for $f"
    assert_eq "$before" "$(sha256 "$ext/$f")" "foreign $f changed"
    [[ ! -e $ext/watch.js ]] || fail "static files copied despite refusal"
    [[ ! -e $receipt ]] || fail "receipt created despite refusal"
    [[ ! -e $h/.local/bin/omablade ]] || fail "binary installed despite refusal"
  done
  echo "  ok"
}

# 3. Modified tracked files/manifests are refused on install and preserved on uninstall.
test_modified_refusal() {
  echo "== test 3: modified tracked file and manifest"
  new_case test3
  local h ext state receipt receipt_before tampered

  new_home modified-static
  h=$CASE_HOME
  ext="$h/.config/switchblade/extensions/omarchy"
  state="$h/.local/state/omablade"
  receipt="$state/extensions.state"
  ctl_ok "$h" install --no-plugin
  receipt_before="$(sha256 "$receipt")"
  printf '\n// tampered static\n' >> "$ext/sync.js"
  tampered="$(sha256 "$ext/sync.js")"

  ctl_fail "$h" install --no-plugin
  assert_str_contains "$LAST_ERR" "refusing to overwrite modified" \
    "modified static refusal"
  assert_str_contains "$LAST_ERR" "sync.js" "modified static filename"
  assert_eq "$tampered" "$(sha256 "$ext/sync.js")" "tampered static overwritten"
  assert_eq "$receipt_before" "$(sha256 "$receipt")" "receipt changed on refusal"

  ctl_ok "$h" uninstall --yes
  [[ -d $ext ]] || fail "ext_dir removed while modified file remained"
  assert_eq "$tampered" "$(sha256 "$ext/sync.js")" "modified static not preserved on uninstall"
  [[ ! -e $ext/watch.js && ! -e $ext/watch.sh && ! -e $ext/run-action ]] \
    || fail "owned static files not removed by uninstall"
  [[ ! -e $ext/switchblade.toml ]] || fail "manifest not removed by uninstall"
  [[ ! -e $receipt ]] || fail "receipt not removed after uninstall"

  new_home modified-manifest
  h=$CASE_HOME
  ext="$h/.config/switchblade/extensions/omarchy"
  state="$h/.local/state/omablade"
  receipt="$state/extensions.state"
  ctl_ok "$h" install --no-plugin
  receipt_before="$(sha256 "$receipt")"
  printf '\n# tampered manifest\n' >> "$ext/switchblade.toml"
  tampered="$(sha256 "$ext/switchblade.toml")"

  ctl_fail "$h" install --no-plugin
  assert_str_contains "$LAST_ERR" "refusing to overwrite modified" \
    "modified manifest refusal"
  assert_str_contains "$LAST_ERR" "switchblade.toml" "modified manifest filename"
  assert_eq "$tampered" "$(sha256 "$ext/switchblade.toml")" \
    "tampered manifest overwritten"
  assert_eq "$receipt_before" "$(sha256 "$receipt")" "receipt changed on manifest refusal"

  ctl_ok "$h" uninstall --yes
  [[ -d $ext ]] || fail "ext_dir removed while modified manifest remained"
  assert_eq "$tampered" "$(sha256 "$ext/switchblade.toml")" \
    "modified manifest not preserved on uninstall"
  [[ ! -e $ext/sync.js && ! -e $ext/watch.js && ! -e $ext/watch.sh \
    && ! -e $ext/run-action ]] || fail "owned static files not removed"
  [[ ! -e $receipt ]] || fail "receipt not removed after manifest uninstall"
  [[ ! -e $state/menu-sync.status ]] \
    || fail "menu sync status not removed after manifest uninstall"
  echo "  ok"
}

# 4. Managed upgrade replaces owned files, updates receipt, keeps previous binary.
test_upgrade() {
  echo "== test 4: managed upgrade"
  new_case test4
  local h ext state receipt
  new_home upgrade
  h=$CASE_HOME
  ext="$h/.config/switchblade/extensions/omarchy"
  state="$h/.local/state/omablade"
  receipt="$state/extensions.state"
  ctl_ok "$h" install --no-plugin

  local old_manifest_sha
  old_manifest_sha="$(sha256 "$ext/switchblade.toml")"
  write_stub_binary "$CASE_REPO/.build/switchblade" v2
  printf '\n# upgraded run-action\n' >> "$CASE_REPO/packaging/omarchy/extensions/omarchy/run-action"
  local new_run_sha
  new_run_sha="$(sha256 "$CASE_REPO/packaging/omarchy/extensions/omarchy/run-action")"
  make_omarchy "$CASE_OMARCHY" "About Upgraded"

  ctl_ok "$h" install --no-plugin

  assert_eq "$(sha256 "$CASE_REPO/.build/switchblade")" \
    "$(sha256 "$h/.local/bin/omablade")" "native binary not upgraded"
  [[ -f $state/previous-omablade ]] || fail "previous binary backup missing"
  assert_contains "$state/previous-omablade" "# stub v1" "previous backup content"
  assert_contains "$h/.local/bin/omablade" "# stub v2" "upgraded binary content"
  assert_eq "$(sha256 "$h/.local/bin/omablade")" \
    "$(receipt_field "$state/install.state" sha256)" "install state binary hash"

  assert_eq "$new_run_sha" "$(sha256 "$ext/run-action")" "run-action not upgraded"
  assert_eq "$new_run_sha" "$(receipt_field "$receipt" run-action)" \
    "receipt run-action hash not updated"
  assert_eq "$(sha256 "$ext/sync.js")" "$(receipt_field "$receipt" sync.js)" \
    "unchanged sync.js hash mismatch after upgrade"

  local new_manifest_sha
  new_manifest_sha="$(sha256 "$ext/switchblade.toml")"
  [[ $new_manifest_sha != "$old_manifest_sha" ]] || fail "manifest was not refreshed"
  assert_contains "$ext/switchblade.toml" "About Upgraded" "upgraded manifest content"
  assert_eq "$new_manifest_sha" "$(receipt_field "$receipt" switchblade.toml)" \
    "receipt manifest hash not updated"
  [[ -z "$(find "$state" -maxdepth 1 -name '.ext-backup.*' -print -quit)" ]] \
    || fail "extension backup staging left behind"
  [[ -z "$(find "$ext" -maxdepth 1 -name '.omablade-stage.*' -print -quit)" ]] \
    || fail "extension stage dir left behind"
  echo "  ok"
}

# 18. First install seeds Omarchy corner/font defaults without overwriting user config.
test_install_omarchy_defaults() {
  echo "== test 18: install seeds Omarchy defaults"
  new_case test18
  local h overrides seeded_sha custom_sha sb

  # 18a clean install seeds both Omarchy defaults through the installed binary.
  new_home defaults-fresh
  h=$CASE_HOME
  overrides="$h/.config/switchblade/overrides.tsv"
  ctl_ok "$h" install --no-plugin
  [[ -f $overrides ]] || fail "install did not seed overrides.tsv"
  assert_eq 600 "$(mode_of "$overrides")" "seeded overrides mode"
  assert_contains "$overrides" '# switchblade-overrides v2' "seeded overrides header"
  assert_eq omarchy "$(tsv_field "$overrides" CR)" "seeded corner_radius"
  assert_eq omarchy "$(tsv_field "$overrides" FN)" "seeded font_family"

  # 18b reinstall/upgrade leaves the seeded config untouched.
  printf '# user note\n' >> "$overrides"
  seeded_sha="$(sha256 "$overrides")"
  write_stub_binary "$CASE_REPO/.build/switchblade" v2
  ctl_ok "$h" install --no-plugin
  assert_eq "$seeded_sha" "$(sha256 "$overrides")" "reinstall rewrote seeded overrides"
  assert_eq omarchy "$(tsv_field "$overrides" CR)" "reinstall changed corner_radius"
  assert_eq omarchy "$(tsv_field "$overrides" FN)" "reinstall changed font_family"

  # 18c explicitly configured values and unrelated rows are preserved.
  new_home defaults-existing
  h=$CASE_HOME
  overrides="$h/.config/switchblade/overrides.tsv"
  mkdir -p "${overrides%/*}"
  printf '# switchblade-overrides v2\nP\tSafari\t$0\nA\tgh\thttps://github.com\nCR\t12\nFN\tJetBrains Mono\n' > "$overrides"
  custom_sha="$(sha256 "$overrides")"
  ctl_ok "$h" install --no-plugin
  assert_eq "$custom_sha" "$(sha256 "$overrides")" "install changed existing overrides"
  assert_eq 12 "$(tsv_field "$overrides" CR)" "existing corner_radius overwritten"
  assert_eq "JetBrains Mono" "$(tsv_field "$overrides" FN)" "existing font_family overwritten"
  assert_contains "$overrides" $'P\tSafari\t$0' "existing pin row lost"
  assert_contains "$overrides" $'A\tgh\thttps://github.com' "existing alias row lost"

  # 18d only the absent key is seeded.
  new_home defaults-partial
  h=$CASE_HOME
  overrides="$h/.config/switchblade/overrides.tsv"
  mkdir -p "${overrides%/*}"
  printf '# switchblade-overrides v2\nCR\t4\n' > "$overrides"
  ctl_ok "$h" install --no-plugin
  assert_eq 4 "$(tsv_field "$overrides" CR)" "configured corner_radius overwritten"
  assert_eq omarchy "$(tsv_field "$overrides" FN)" "missing font_family not seeded"

  # 18e SWITCHBLADE_HOME config root is honored for lookup and seeding.
  new_home defaults-switchblade-home
  h=$CASE_HOME
  sb="$CASE_DIR/switchblade-home"
  mkdir -p "$sb/config"
  printf '# switchblade-overrides v2\nCR\t8\n' > "$sb/config/overrides.tsv"
  export SWITCHBLADE_HOME="$sb"
  ctl_ok "$h" install --no-plugin
  unset SWITCHBLADE_HOME
  [[ ! -e $h/.config/switchblade/overrides.tsv ]] \
    || fail "install seeded overrides outside SWITCHBLADE_HOME"
  assert_eq 8 "$(tsv_field "$sb/config/overrides.tsv" CR)" "SWITCHBLADE_HOME corner_radius overwritten"
  assert_eq omarchy "$(tsv_field "$sb/config/overrides.tsv" FN)" "missing SWITCHBLADE_HOME font_family not seeded"
  echo "  ok"
}

# 5. Mixed uninstall removes only unchanged owned files; clean uninstall removes dir.
test_uninstall() {
  echo "== test 5: uninstall mixed and clean"
  new_case test5
  local h ext state receipt

  new_home mixed
  h=$CASE_HOME
  ext="$h/.config/switchblade/extensions/omarchy"
  state="$h/.local/state/omablade"
  receipt="$state/extensions.state"
  ctl_ok "$h" install --no-plugin
  [[ -f $state/menu-sync.status ]] || fail "menu sync status missing before uninstall"
  printf 'unrelated\n' > "$ext/notes.txt"
  printf '\n// modified sync\n' >> "$ext/sync.js"
  local modified_sync
  modified_sync="$(sha256 "$ext/sync.js")"
  local outside="$CASE_DIR/outside-manifest.toml"
  printf 'outside manifest\n' > "$outside"
  rm -f "$ext/switchblade.toml"
  ln -s "$outside" "$ext/switchblade.toml"

  ctl_ok "$h" uninstall --yes

  assert_eq "unrelated" "$(<"$ext/notes.txt")" "unrelated file lost on uninstall"
  assert_eq "$modified_sync" "$(sha256 "$ext/sync.js")" \
    "modified owned file lost on uninstall"
  [[ -L $ext/switchblade.toml ]] || fail "symlink manifest not preserved"
  assert_eq "$outside" "$(readlink "$ext/switchblade.toml")" \
    "symlink manifest retargeted"
  [[ -f $outside ]] || fail "symlink target removed"
  [[ ! -e $ext/watch.js && ! -e $ext/watch.sh && ! -e $ext/run-action ]] \
    || fail "unchanged owned files not removed"
  [[ ! -e $receipt ]] || fail "receipt not removed"
  [[ ! -e $state/menu-sync.status ]] \
    || fail "menu sync status not removed on mixed uninstall"
  [[ -d $ext ]] || fail "non-empty ext_dir removed"
  [[ ! -e $h/.local/bin/omablade ]] || fail "managed binary not removed"
  [[ ! -L $h/.local/bin/omablade-ctl && ! -e $h/.local/bin/omablade-ctl ]] \
    || fail "CLI link not removed"
  [[ ! -e $h/.local/share/applications/omablade.desktop ]] \
    || fail "desktop entry not removed"

  new_home clean
  h=$CASE_HOME
  ext="$h/.config/switchblade/extensions/omarchy"
  state="$h/.local/state/omablade"
  receipt="$state/extensions.state"
  ctl_ok "$h" install --no-plugin
  [[ -f $state/menu-sync.status ]] || fail "menu sync status missing before clean uninstall"
  ctl_ok "$h" uninstall --yes
  [[ ! -e $ext ]] || fail "empty ext_dir not removed"
  [[ ! -e $state/menu-sync.status ]] \
    || fail "menu sync status not removed on clean uninstall"
  [[ ! -e $receipt ]] || fail "receipt not removed on clean uninstall"
  [[ ! -e $state ]] || fail "empty state_dir not removed on clean uninstall"
  [[ ! -e $h/.local/bin/omablade ]] || fail "managed binary not removed on clean uninstall"
  [[ ! -L $h/.local/bin/omablade-ctl && ! -e $h/.local/bin/omablade-ctl ]] \
    || fail "CLI link not removed on clean uninstall"
  echo "  ok"
}

# 6. No valid receipt leaves ext_dir and an independent watcher untouched.
test_uninstall_no_receipt() {
  echo "== test 6: uninstall without valid receipt"
  new_case test6
  local mode h ext state receipt
  for mode in missing mismatched; do
    new_home "no-receipt-$mode"
    h=$CASE_HOME
    ext="$h/.config/switchblade/extensions/omarchy"
    state="$h/.local/state/omablade"
    receipt="$state/extensions.state"
    mkdir -p "$ext"
    # Busy shell loop keeps the process cmdline as "node <ext>/watch.js".
    printf 'while :; do :; done\n' > "$ext/watch.js"
    chmod 0755 "$ext/watch.js"
    printf 'foreign sync\n' > "$ext/sync.js"
    printf 'keep\n' > "$ext/unrelated.txt"

    if [[ $mode == mismatched ]]; then
      mkdir -p "$state"
      chmod 0700 "$state"
      {
        printf 'version=1\n'
        printf 'directory=%s\n' "$CASE_DIR/not-this-extension-dir"
      } > "$receipt"
      chmod 0600 "$receipt"
    fi

    local runtime="$h/.run/omablade"
    mkdir -p "$runtime"
    /bin/sh -c 'exec -a node /bin/sh "$1"' sh "$ext/watch.js" &
    local pid=$!
    PIDS+=("$pid")
    sleep 0.2
    kill -0 "$pid" 2>/dev/null || fail "watcher stub failed to start"
    printf '%s\n' "$pid" > "$runtime/omarchy-watch.pid"
    local sync_before
    sync_before="$(sha256 "$ext/sync.js")"

    ctl_ok "$h" uninstall --yes

    assert_str_contains "$LAST_ERR" "no valid extension receipt matches it" \
      "expected no-receipt warning ($mode)"
    [[ -d $ext ]] || fail "ext_dir removed without receipt ($mode)"
    assert_eq "$sync_before" "$(sha256 "$ext/sync.js")" \
      "foreign sync.js changed ($mode)"
    [[ -f $ext/watch.js && -f $ext/unrelated.txt ]] \
      || fail "extension files removed without receipt ($mode)"
    kill -0 "$pid" 2>/dev/null || fail "uninstall killed independent watcher ($mode)"
    [[ -f $runtime/omarchy-watch.pid ]] || fail "pidfile removed ($mode)"
    assert_eq "$pid" "$(<"$runtime/omarchy-watch.pid")" "pidfile changed ($mode)"
    if [[ $mode == missing ]]; then
      [[ ! -e $receipt ]] || fail "receipt unexpectedly created ($mode)"
    else
      [[ -f $receipt ]] || fail "invalid receipt removed ($mode)"
    fi
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
  done
  echo "  ok"
}

# 7. sync.js receipt/manifest guards, valid sync, and receipt-write rollback.
test_sync_js() {
  echo "== test 7: sync.js guards and rollback"
  new_case test7
  local h ext state receipt sync_src="$ROOT/packaging/omarchy/extensions/omarchy/sync.js"

  # 7a missing receipt creates no state/lock dirs and no manifest
  new_home sync-missing
  h=$CASE_HOME
  ext="$h/.config/switchblade/extensions/omarchy"
  state="$h/.local/state/omablade"
  mkdir -p "$ext"
  cp "$sync_src" "$ext/sync.js"
  if run_sync_child "$h" "$ext"; then
    cat "$CASE_DIR/sync.err" >&2
    fail "sync.js succeeded with missing receipt"
  fi
  assert_contains "$CASE_DIR/sync.err" "is missing" "missing receipt error"
  [[ ! -e $ext/switchblade.toml ]] || fail "manifest created without receipt"
  [[ ! -e $state ]] || fail "state dir created on missing receipt"
  [[ ! -e $state/extensions.lock ]] || fail "lock dir created on missing receipt"
  [[ ! -e $state/menu-sync.status ]] || fail "status created on missing receipt"

  # 7b mismatched receipt is refused without creating a lock or manifest
  new_home sync-mismatch
  h=$CASE_HOME
  ext="$h/.config/switchblade/extensions/omarchy"
  state="$h/.local/state/omablade"
  receipt="$state/extensions.state"
  mkdir -p "$ext" "$state"
  chmod 0700 "$state"
  cp "$sync_src" "$ext/sync.js"
  {
    printf 'version=1\n'
    printf 'directory=%s\n' "$CASE_DIR/some-other-dir"
  } > "$receipt"
  chmod 0600 "$receipt"
  local mismatched_receipt_sha
  mismatched_receipt_sha="$(sha256 "$receipt")"
  if run_sync_child "$h" "$ext"; then
    cat "$CASE_DIR/sync.err" >&2
    fail "sync.js succeeded with mismatched receipt"
  fi
  assert_contains "$CASE_DIR/sync.err" "directory does not match" \
    "mismatched receipt error"
  [[ ! -e $ext/switchblade.toml ]] || fail "manifest created with mismatched receipt"
  assert_eq "$mismatched_receipt_sha" "$(sha256 "$receipt")" \
    "mismatched receipt modified"
  [[ ! -e $state/extensions.lock ]] || fail "lock dir left after mismatch refusal"
  [[ ! -e $state/menu-sync.status ]] || fail "status created on mismatched receipt"

  # 7c modified manifest is refused and preserved
  new_home sync-modified
  h=$CASE_HOME
  ext="$h/.config/switchblade/extensions/omarchy"
  state="$h/.local/state/omablade"
  receipt="$state/extensions.state"
  mkdir -p "$ext" "$state"
  cp "$sync_src" "$ext/sync.js"
  printf 'old manifest\n' > "$ext/switchblade.toml"
  local old_manifest_sha
  old_manifest_sha="$(sha256 "$ext/switchblade.toml")"
  write_extension_receipt "$state" "$ext" "$old_manifest_sha"
  printf 'tampered manifest\n' > "$ext/switchblade.toml"
  local tampered_manifest_sha
  tampered_manifest_sha="$(sha256 "$ext/switchblade.toml")"
  local receipt_before
  receipt_before="$(sha256 "$receipt")"
  if run_sync_child "$h" "$ext"; then
    cat "$CASE_DIR/sync.err" >&2
    fail "sync.js overwrote a modified manifest"
  fi
  assert_contains "$CASE_DIR/sync.err" "does not match the recorded extension receipt" \
    "modified manifest error"
  assert_eq "$tampered_manifest_sha" "$(sha256 "$ext/switchblade.toml")" \
    "modified manifest overwritten"
  assert_eq "$receipt_before" "$(sha256 "$receipt")" "receipt changed on manifest refusal"
  [[ ! -e $state/extensions.lock ]] || fail "lock dir left after manifest refusal"
  local status="$state/menu-sync.status"
  [[ -f $status ]] || fail "error status not written on manifest refusal"
  assert_eq 600 "$(mode_of "$status")" "error status mode"
  assert_eq 1 "$(status_field "$status" version)" "error status version"
  assert_eq error "$(status_field "$status" status)" "error status value"
  assert_eq manual "$(status_field "$status" source)" "error status source"
  assert_eq "$ext/switchblade.toml" "$(status_field "$status" manifest)" \
    "error status manifest path"
  assert_eq "$tampered_manifest_sha" "$(status_field "$status" manifest_sha256)" \
    "error status manifest hash"
  assert_eq "$(wc -c < "$ext/switchblade.toml" | tr -d '[:space:]')" \
    "$(status_field "$status" manifest_bytes)" "error status manifest bytes"
  assert_eq 0 "$(status_field "$status" trimmed)" "error status trimmed"
  assert_str_contains "$(status_field "$status" message)" \
    "does not match the recorded extension receipt" "error status message"

  # 7d valid sync writes manifest 0600 and records its hash
  new_home sync-valid
  h=$CASE_HOME
  ext="$h/.config/switchblade/extensions/omarchy"
  state="$h/.local/state/omablade"
  receipt="$state/extensions.state"
  mkdir -p "$ext" "$state"
  cp "$sync_src" "$ext/sync.js"
  write_extension_receipt "$state" "$ext"
  run_sync_child "$h" "$ext" || {
    cat "$CASE_DIR/sync.err" >&2
    fail "valid sync.js run failed"
  }
  [[ -f $ext/switchblade.toml ]] || fail "valid sync did not write manifest"
  assert_contains "$ext/switchblade.toml" 'title = "About"' "manifest content"
  assert_eq 600 "$(mode_of "$ext/switchblade.toml")" "manifest mode"
  local manifest_sha
  manifest_sha="$(sha256 "$ext/switchblade.toml")"
  assert_eq "$manifest_sha" "$(receipt_field "$receipt" switchblade.toml)" \
    "receipt did not record manifest hash"
  assert_eq 600 "$(mode_of "$receipt")" "updated receipt mode"
  assert_eq 700 "$(mode_of "$state")" "state dir mode after sync"
  assert_eq 1 "$(receipt_field "$receipt" version)" "receipt version preserved"
  [[ ! -e $state/extensions.lock ]] || fail "lock dir left after valid sync"
  local status="$state/menu-sync.status"
  [[ -f $status ]] || fail "ok status not written by valid sync"
  assert_eq 600 "$(mode_of "$status")" "ok status mode"
  assert_eq 1 "$(status_field "$status" version)" "ok status version"
  assert_eq ok "$(status_field "$status" status)" "ok status value"
  assert_eq manual "$(status_field "$status" source)" "ok status source"
  assert_eq "$ext/switchblade.toml" "$(status_field "$status" manifest)" \
    "ok status manifest path"
  assert_eq "$manifest_sha" "$(status_field "$status" manifest_sha256)" \
    "ok status manifest hash"
  assert_eq "$(wc -c < "$ext/switchblade.toml" | tr -d '[:space:]')" \
    "$(status_field "$status" manifest_bytes)" "ok status manifest bytes"
  assert_eq 0 "$(status_field "$status" trimmed)" "ok status trimmed"
  assert_eq "" "$(status_field "$status" message)" "ok status message empty"
  [[ $(status_field "$status" updated_at) =~ ^[0-9]+$ ]] \
    || fail "ok status updated_at is not numeric"

  # 7e receipt write failure rolls back a newly written manifest
  new_home sync-rollback
  h=$CASE_HOME
  ext="$h/.config/switchblade/extensions/omarchy"
  state="$h/.local/state/omablade"
  receipt="$state/extensions.state"
  mkdir -p "$ext" "$state"
  cp "$sync_src" "$ext/sync.js"
  printf 'old manifest\n' > "$ext/switchblade.toml"
  old_manifest_sha="$(sha256 "$ext/switchblade.toml")"
  write_extension_receipt "$state" "$ext" "$old_manifest_sha"
  receipt_before="$(sha256 "$receipt")"
  if ! env HOME="$h" XDG_CONFIG_HOME="$h/.config" \
      XDG_STATE_HOME="$h/.local/state" SYNC_JS_PATH="$ext/sync.js" \
      "$REAL_NODE" -e '
        const fs = require("fs");
        const sync = require(process.env.SYNC_JS_PATH);
        const origRename = fs.renameSync;
        let receiptWriteFailed = false;
        fs.renameSync = function (from, to) {
          if (to === sync.RECEIPT_PATH) {
            receiptWriteFailed = true;
            const err = new Error("simulated receipt write failure");
            err.code = "EACCES";
            throw err;
          }
          return origRename.call(fs, from, to);
        };
        let threw = false;
        try {
          sync.syncManifest("new manifest\n", sync.OUTDIR);
        } catch (e) {
          threw = true;
          if (!/simulated receipt write failure/.test(e.message)) {
            console.error(e.stack);
            process.exit(3);
          }
        }
        fs.renameSync = origRename;
        if (!threw || !receiptWriteFailed) {
          console.error("expected receipt write failure");
          process.exit(4);
        }
      ' >"$CASE_DIR/sync.out" 2>"$CASE_DIR/sync.err"; then
    cat "$CASE_DIR/sync.err" >&2
    fail "rollback helper failed"
  fi
  assert_eq "$old_manifest_sha" "$(sha256 "$ext/switchblade.toml")" \
    "manifest not restored after receipt write failure"
  assert_eq "$receipt_before" "$(sha256 "$receipt")" \
    "receipt changed despite simulated failure"
  [[ ! -e $state/extensions.lock ]] || fail "lock dir left after rollback"
  [[ -z "$(find "$state" -maxdepth 1 -name '.sync-*' -print -quit)" ]] \
    || fail "temp dir left in state after rollback"
  [[ -z "$(find "$ext" -maxdepth 1 -name '.sync-*' -print -quit)" ]] \
    || fail "temp dir left in ext dir after rollback"

  # 7f receipt write failure removes a brand-new manifest
  new_home sync-rollback-new
  h=$CASE_HOME
  ext="$h/.config/switchblade/extensions/omarchy"
  state="$h/.local/state/omablade"
  receipt="$state/extensions.state"
  mkdir -p "$ext" "$state"
  cp "$sync_src" "$ext/sync.js"
  write_extension_receipt "$state" "$ext"
  receipt_before="$(sha256 "$receipt")"
  if ! env HOME="$h" XDG_CONFIG_HOME="$h/.config" \
      XDG_STATE_HOME="$h/.local/state" SYNC_JS_PATH="$ext/sync.js" \
      "$REAL_NODE" -e '
        const fs = require("fs");
        const sync = require(process.env.SYNC_JS_PATH);
        const origRename = fs.renameSync;
        let receiptWriteFailed = false;
        fs.renameSync = function (from, to) {
          if (to === sync.RECEIPT_PATH) {
            receiptWriteFailed = true;
            const err = new Error("simulated receipt write failure");
            err.code = "EACCES";
            throw err;
          }
          return origRename.call(fs, from, to);
        };
        let threw = false;
        try {
          sync.syncManifest("brand new manifest\n", sync.OUTDIR);
        } catch (e) {
          threw = true;
          if (!/simulated receipt write failure/.test(e.message)) {
            console.error(e.stack);
            process.exit(3);
          }
        }
        fs.renameSync = origRename;
        if (!threw || !receiptWriteFailed) {
          console.error("expected receipt write failure");
          process.exit(4);
        }
      ' >"$CASE_DIR/sync.out" 2>"$CASE_DIR/sync.err"; then
    cat "$CASE_DIR/sync.err" >&2
    fail "new-manifest rollback helper failed"
  fi
  [[ ! -e $ext/switchblade.toml ]] || fail "new manifest left after receipt write failure"
  assert_eq "$receipt_before" "$(sha256 "$receipt")" \
    "receipt changed in new-manifest rollback"
  [[ ! -e $state/extensions.lock ]] || fail "lock dir left after new-manifest rollback"
  echo "  ok"
}

# 8. Unmanaged binary is never executed; matching removed; modified kept.
test_binary_ownership() {
  echo "== test 8: binary ownership"
  new_case test8
  local h marker mbin

  new_home unmanaged
  h=$CASE_HOME
  mkdir -p "$h/.local/bin"
  marker="$CASE_DIR/unmanaged-marker"
  cat > "$h/.local/bin/omablade" <<EOF
#!/usr/bin/env bash
printf 'executed\n' >> "$marker"
exit 0
EOF
  chmod 0755 "$h/.local/bin/omablade"
  local unmanaged_sha
  unmanaged_sha="$(sha256 "$h/.local/bin/omablade")"
  ctl_ok "$h" uninstall --yes
  [[ ! -e $marker ]] || fail "uninstall executed unmanaged native binary"
  assert_eq "$unmanaged_sha" "$(sha256 "$h/.local/bin/omablade")" \
    "unmanaged native binary modified"
  assert_str_contains "$LAST_ERR" "kept $h/.local/bin/omablade" \
    "expected kept-unmanaged warning"

  new_home matching
  h=$CASE_HOME
  ctl_ok "$h" install --no-plugin
  mbin="$h/.local/bin/omablade"
  [[ -x $mbin ]] || fail "managed binary not installed"
  ctl_ok "$h" uninstall --yes
  [[ ! -e $mbin ]] || fail "matching managed binary not removed"

  new_home modified
  h=$CASE_HOME
  ctl_ok "$h" install --no-plugin
  mbin="$h/.local/bin/omablade"
  marker="$CASE_DIR/modified-marker"
  cat > "$mbin" <<EOF
#!/usr/bin/env bash
printf 'executed\n' >> "$marker"
exit 0
EOF
  chmod 0755 "$mbin"
  local modified_sha
  modified_sha="$(sha256 "$mbin")"
  ctl_ok "$h" uninstall --yes
  [[ ! -e $marker ]] || fail "uninstall executed modified native binary"
  [[ -f $mbin ]] || fail "modified native binary removed"
  assert_eq "$modified_sha" "$(sha256 "$mbin")" "modified native binary changed"
  echo "  ok"
}

# 9. Foreign CLI symlink preserved; symlink ext_dir refused.
test_symlinks() {
  echo "== test 9: symlink handling"
  new_case test9
  local h ext

  new_home foreign-cli
  h=$CASE_HOME
  mkdir -p "$h/.local/bin"
  local foreign="$CASE_DIR/foreign-ctl"
  printf '#!/usr/bin/env bash\nexit 0\n' > "$foreign"
  chmod 0755 "$foreign"
  ln -s "$foreign" "$h/.local/bin/omablade-ctl"

  ctl_ok "$h" install --no-plugin
  [[ -L $h/.local/bin/omablade-ctl ]] || fail "foreign CLI symlink removed"
  assert_eq "$foreign" "$(readlink "$h/.local/bin/omablade-ctl")" \
    "foreign CLI symlink retargeted"
  [[ -f $foreign ]] || fail "foreign CLI target removed"
  [[ -f $h/.local/state/omablade/extensions.state ]] || fail "install refused over foreign CLI link"
  assert_contains "$CASE_DIR/ctl.err" "left foreign symlink" "foreign symlink warning"

  new_home symlink-ext
  h=$CASE_HOME
  ext="$h/.config/switchblade/extensions/omarchy"
  local real_ext="$CASE_DIR/real-ext"
  mkdir -p "$real_ext" "$h/.config/switchblade/extensions"
  ln -s "$real_ext" "$ext"

  ctl_fail "$h" install --no-plugin
  assert_str_contains "$LAST_ERR" "not a real directory" "symlink ext_dir refusal"
  [[ -L $ext ]] || fail "symlink ext_dir replaced"
  [[ -z "$(ls -A "$real_ext")" ]] || fail "files written through symlink ext_dir"
  [[ ! -e $h/.local/state/omablade/extensions.state ]] \
    || fail "receipt created for symlink ext_dir"
  [[ ! -e $h/.local/bin/omablade ]] || fail "binary installed despite symlink ext_dir"
  echo "  ok"
}

test_run_action_detach() {
  echo "== test 19: run-action detaches menu actions"
  new_case test19
  new_home run-action
  local h=$CASE_HOME marker="$CASE_DIR/marker" action="$CASE_DIR/action.sh"
  cat > "$action" <<'SH'
#!/bin/sh
sleep 0.5
printf '%s' "${MALLOC_CONF:-unset}" > "$TEST_MARKER"
SH
  chmod +x "$action"
  local start_ns end_ns elapsed_ms
  start_ns=$(date +%s%N)
  env HOME="$h" PATH="$STUB_BIN:/usr/bin:/bin" REAL_NODE_BIN="$REAL_NODE" \
    MALLOC_CONF=leak TEST_MARKER="$marker" \
    "$CASE_REPO/packaging/omarchy/extensions/omarchy/run-action" "$action"
  end_ns=$(date +%s%N)
  elapsed_ms=$(( (end_ns - start_ns) / 1000000 ))
  (( elapsed_ms < 400 )) || fail "run-action waited ${elapsed_ms}ms for action"
  for _ in {1..30}; do [[ -f $marker ]] && break; sleep 0.1; done
  [[ -f $marker ]] || fail "detached action did not finish"
  assert_eq unset "$(<"$marker")" "run-action did not scrub MALLOC_CONF"
  echo "  ok"
}

# 10. Omarchy menu entries use Omarchy glyph icons with a catalog fallback.
test_development_icons() {
  echo "== test 10: Omarchy menu glyph icons"
  new_case test10
  local h ext state m py
  py="py""thon"
  new_home icons
  h=$CASE_HOME
  ext="$h/.config/switchblade/extensions/omarchy"
  state="$h/.local/state/omablade"
  mkdir -p "$ext" "$state"
  cp "$ROOT/packaging/omarchy/extensions/omarchy/sync.js" "$ext/sync.js"
  write_extension_receipt "$state" "$ext"
  cat > "$CASE_OMARCHY/default/omarchy/omarchy-menu.jsonc" <<JSON
[
  {"id":"install","label":"Install","kind":"menu"},
  {"id":"system","label":"System","kind":"menu","icon":""},
  {"id":"system.reboot","label":"Reboot","parent":"system","icon":"󰜉"},
  {"id":"appearance","label":"Appearance","kind":"menu","icon":"󰏘"},
  {"id":"appearance.theme","label":"Theme","parent":"appearance","icon":"󰸌"},
  {"id":"install.development","label":"Development","kind":"menu","parent":"install","icon":"󰵮"},
  {"id":"install.development.$py","label":"Python","parent":"install.development","icon":""},
  {"id":"install.development.rust","label":"Rust","parent":"install.development","icon":""},
  {"id":"install.development.javascript","label":"JavaScript","kind":"menu","parent":"install.development","icon":""},
  {"id":"install.development.javascript.node","label":"Node.js","parent":"install.development.javascript","icon":""},
  {"id":"install.development.future-lang","label":"Future","parent":"install.development"},
  {"id":"remove","label":"Remove","kind":"menu"},
  {"id":"remove.development","label":"Development","kind":"menu","parent":"remove","icon":"󰵮"},
  {"id":"remove.development.rust","label":"Rust","parent":"remove.development","icon":""}
]
JSON
  run_sync_child "$h" "$ext" || {
    cat "$CASE_DIR/sync.err" >&2
    fail "development icon sync failed"
  }
  m="$ext/switchblade.toml"
  dev_icon() {
    awk -v want="name = \"$1\"" '
      $0 == want { found = 1; next }
      found && /^icon = / { print; exit }
    ' "$m"
  }
  cmd_mode() {
    awk -v want="name = \"$1\"" '
      $0 == want { found = 1; next }
      found && /^mode = / { print; exit }
      found && /^\[\[commands\]\]/ { print "none"; exit }
    ' "$m"
  }
  assert_eq 'mode = "silent"' "$(cmd_mode system-reboot)" "executable command hides launcher"
  assert_eq 'none' "$(cmd_mode system)" "menu container has no mode"
  assert_eq 'icon = "󰵮"' "$(dev_icon install-development)" "development root icon"
  assert_eq 'icon = ""' "$(awk 'NR==1 { f=1 } f && /^icon = / { print; exit }' "$m")" "manifest root icon"
  assert_eq 'icon = ""' "$(dev_icon system)" "system icon"
  assert_eq 'icon = "󰜉"' "$(dev_icon system-reboot)" "system reboot icon"
  assert_eq 'icon = "󰸌"' "$(dev_icon appearance-theme)" "appearance theme icon"
  assert_eq 'icon = ""' "$(dev_icon "install-development-$py")" "$py icon"
  assert_eq 'icon = ""' "$(dev_icon install-development-rust)" "rust icon"
  assert_eq 'icon = ""' \
    "$(dev_icon install-development-javascript)" "javascript icon"
  assert_eq 'icon = ""' "$(dev_icon install-development-javascript-node)" "node icon"
  assert_eq 'icon = "chevron.left.forwardslash.chevron.right"' \
    "$(dev_icon install-development-future-lang)" "unknown development language fallback"
  assert_eq 'icon = "󰵮"' "$(dev_icon remove-development)" "remove development root icon"
  assert_eq 'icon = ""' "$(dev_icon remove-development-rust)" "remove development rust icon"
  echo "  ok"
}

# 11. Node.js-missing install uses the bundled fallback manifest and status rules.
test_node_missing_fallback() {
  echo "== test 11: Node.js missing fallback"
  new_case test11
  local saved_path=$TEST_PATH
  local h ext state receipt status fallback_sha fallback_bytes

  # 11a fresh install without Node writes fallback manifest, receipt, and status.
  new_home node-fallback
  h=$CASE_HOME
  ext="$h/.config/switchblade/extensions/omarchy"
  state="$h/.local/state/omablade"
  receipt="$state/extensions.state"
  status="$state/menu-sync.status"
  fallback_sha="$(sha256 "$CASE_REPO/packaging/omarchy/extensions/omarchy/fallback.toml.in")"
  fallback_bytes="$(wc -c < "$CASE_REPO/packaging/omarchy/extensions/omarchy/fallback.toml.in" | tr -d '[:space:]')"

  TEST_PATH="$NO_NODE_PATH"
  ctl_ok "$h" install --no-plugin
  TEST_PATH=$saved_path

  assert_str_contains "$LAST_ERR" \
    "Node.js not found; installed the bundled fallback Omarchy menu manifest" \
    "fallback install warning"
  [[ -f $ext/switchblade.toml ]] || fail "fallback manifest not installed"
  assert_eq "$fallback_sha" "$(sha256 "$ext/switchblade.toml")" \
    "fallback manifest content differs from fallback.toml.in"
  assert_eq 600 "$(mode_of "$ext/switchblade.toml")" "fallback manifest mode"
  assert_eq "$fallback_sha" "$(receipt_field "$receipt" switchblade.toml)" \
    "receipt did not record fallback manifest hash"
  [[ -f $status ]] || fail "fallback menu sync status missing"
  assert_eq 600 "$(mode_of "$status")" "fallback status mode"
  assert_eq 1 "$(status_field "$status" version)" "fallback status version"
  assert_eq ok "$(status_field "$status" status)" "fallback status value"
  assert_eq fallback "$(status_field "$status" source)" "fallback status source"
  assert_eq "$ext/switchblade.toml" "$(status_field "$status" manifest)" \
    "fallback status manifest path"
  assert_eq "$fallback_sha" "$(status_field "$status" manifest_sha256)" \
    "fallback status manifest hash"
  assert_eq "$fallback_bytes" "$(status_field "$status" manifest_bytes)" \
    "fallback status manifest bytes"
  assert_eq 0 "$(status_field "$status" trimmed)" "fallback status trimmed"
  assert_str_contains "$(status_field "$status" message)" \
    "using the bundled fallback Omarchy menu manifest" \
    "fallback status message"
  [[ $(status_field "$status" updated_at) =~ ^[0-9]+$ ]] \
    || fail "fallback status updated_at is not numeric"

  run_doctor "$h"
  assert_contains "$CASE_DIR/doctor.out" \
    "ok    menu sync status ok (source=fallback" "doctor fallback status"
  assert_contains "$CASE_DIR/doctor.out" \
    "info  menu sync: Node.js is unavailable; using the bundled fallback Omarchy menu manifest" \
    "doctor fallback message"

  # 11b an existing verified managed manifest is preserved when Node is missing.
  new_home node-preserve
  h=$CASE_HOME
  ext="$h/.config/switchblade/extensions/omarchy"
  state="$h/.local/state/omablade"
  receipt="$state/extensions.state"
  status="$state/menu-sync.status"
  ctl_ok "$h" install --no-plugin
  local preserved_sha preserved_bytes
  preserved_sha="$(sha256 "$ext/switchblade.toml")"
  preserved_bytes="$(wc -c < "$ext/switchblade.toml" | tr -d '[:space:]')"
  assert_eq install "$(status_field "$status" source)" "initial status source"

  TEST_PATH="$NO_NODE_PATH"
  ctl_ok "$h" install --no-plugin
  TEST_PATH=$saved_path

  assert_eq "$preserved_sha" "$(sha256 "$ext/switchblade.toml")" \
    "verified manifest overwritten without Node"
  assert_contains "$ext/switchblade.toml" 'title = "About"' "preserved manifest content"
  assert_eq "$preserved_sha" "$(receipt_field "$receipt" switchblade.toml)" \
    "preserved manifest receipt hash changed"
  assert_eq ok "$(status_field "$status" status)" "preserve status value"
  assert_eq fallback "$(status_field "$status" source)" "preserve status source"
  assert_eq "$preserved_sha" "$(status_field "$status" manifest_sha256)" \
    "preserve status manifest hash"
  assert_eq "$preserved_bytes" "$(status_field "$status" manifest_bytes)" \
    "preserve status manifest bytes"
  assert_str_contains "$(status_field "$status" message)" \
    "preserved the existing verified Omarchy menu manifest" "preserve status message"
  assert_str_contains "$LAST_ERR" \
    "kept the existing verified Omarchy menu manifest" "preserve warning"

  # 11c a modified manifest is still refused without Node.
  new_home node-modified
  h=$CASE_HOME
  ext="$h/.config/switchblade/extensions/omarchy"
  ctl_ok "$h" install --no-plugin
  printf '\n# tampered manifest\n' >> "$ext/switchblade.toml"
  local tampered_sha
  tampered_sha="$(sha256 "$ext/switchblade.toml")"
  TEST_PATH="$NO_NODE_PATH"
  ctl_fail "$h" install --no-plugin
  TEST_PATH=$saved_path
  assert_str_contains "$LAST_ERR" "refusing to overwrite modified" \
    "modified manifest refusal without Node"
  assert_str_contains "$LAST_ERR" "switchblade.toml" "modified manifest filename"
  assert_eq "$tampered_sha" "$(sha256 "$ext/switchblade.toml")" \
    "modified manifest overwritten without Node"

  # 11d an unmanaged manifest is still refused without Node and creates no status.
  new_home node-unmanaged
  h=$CASE_HOME
  ext="$h/.config/switchblade/extensions/omarchy"
  state="$h/.local/state/omablade"
  mkdir -p "$ext"
  printf 'foreign manifest\n' > "$ext/switchblade.toml"
  local foreign_sha
  foreign_sha="$(sha256 "$ext/switchblade.toml")"
  TEST_PATH="$NO_NODE_PATH"
  ctl_fail "$h" install --no-plugin
  TEST_PATH=$saved_path
  assert_str_contains "$LAST_ERR" "found existing extension files" \
    "unmanaged manifest refusal without Node"
  assert_eq "$foreign_sha" "$(sha256 "$ext/switchblade.toml")" \
    "unmanaged manifest changed without Node"
  [[ ! -e $state/menu-sync.status ]] \
    || fail "status created for unmanaged manifest without Node"
  echo "  ok"
}

# 12. Prebuilt release selection, checksum/version verification, and --build.
test_prebuilt_install() {
  echo "== test 12: prebuilt release install"
  local h version release prebuilt
  version="0.1.0"

  # 12a verified prebuilt binary is installed without a local source build.
  new_case test12-ok
  version="$(tr -d '[:space:]' < "$CASE_REPO/VERSION")"
  new_home prebuilt-ok
  h=$CASE_HOME
  rm -f "$CASE_REPO/.build/switchblade"
  install_source_build_stub "$CASE_REPO"
  release="$CASE_DIR/release"
  prebuilt="$CASE_DIR/prebuilt-omablade"
  write_prebuilt_binary "$prebuilt" "$version" "# prebuilt-release"
  make_release_asset "$release" "$version" "$prebuilt"
  OMABLADE_RELEASE_BASE="file://$release" ctl_ok "$h" install --no-plugin
  gh_log="$CASE_DIR/gh-prebuilt.log"
  OMABLADE_GH_LOG="$gh_log" OMABLADE_RELEASE_BASE="file://$release" ctl_ok "$h" install --no-plugin
  assert_eq "$(sha256 "$prebuilt")" "$(sha256 "$h/.local/bin/omablade")" \
    "verified prebuilt binary not installed"
  assert_contains "$gh_log" "attestation verify" "prebuilt provenance verification ran"
  assert_eq "$(sha256 "$prebuilt")" \
    "$(receipt_field "$h/.local/state/omablade/install.state" sha256)" \
    "install state prebuilt hash mismatch"
  assert_contains "$h/.local/bin/omablade" "# prebuilt-release" \
    "installed prebuilt binary content"
  [[ ! -e $CASE_REPO/.build/switchblade ]] \
    || fail "source build ran despite verified prebuilt"
  [[ -z "$(find "$h/.tmp" -maxdepth 1 -name 'omablade-release.*' -print -quit)" ]] \
    || fail "release temp dir left after prebuilt install"

  # 12b bad checksum fails verification and falls back to the source build.
  new_case test12-bad-sha
  version="$(tr -d '[:space:]' < "$CASE_REPO/VERSION")"
  new_home bad-checksum
  h=$CASE_HOME
  rm -f "$CASE_REPO/.build/switchblade"
  install_source_build_stub "$CASE_REPO"
  release="$CASE_DIR/release"
  prebuilt="$CASE_DIR/prebuilt-omablade"
  write_prebuilt_binary "$prebuilt" "$version" "# prebuilt-release"
  make_release_asset "$release" "$version" "$prebuilt"
  printf '%064d  omablade-%s-linux-x64.tar.gz\n' 0 "$version" \
    > "$release/omablade-v$version/omablade-$version-linux-x64.tar.gz.sha256"
  OMABLADE_RELEASE_BASE="file://$release" ctl_ok "$h" install --no-plugin
  assert_str_contains "$LAST_ERR" "prebuilt checksum verification failed" \
    "bad checksum warning"
  assert_contains "$h/.local/bin/omablade" "# source-build-stub" \
    "bad checksum did not fall back to source build"
  assert_eq "$(sha256 "$CASE_REPO/.build/switchblade")" \
    "$(sha256 "$h/.local/bin/omablade")" "source fallback binary mismatch"

  # 12b2 unverified provenance fails closed and falls back to the source build.
  new_case test12-bad-attest
  version="$(tr -d '[:space:]' < "$CASE_REPO/VERSION")"
  new_home bad-attest
  h=$CASE_HOME
  rm -f "$CASE_REPO/.build/switchblade"
  install_source_build_stub "$CASE_REPO"
  release="$CASE_DIR/release"
  prebuilt="$CASE_DIR/prebuilt-omablade"
  write_prebuilt_binary "$prebuilt" "$version" "# prebuilt-release"
  make_release_asset "$release" "$version" "$prebuilt"
  touch "$CASE_DIR/fail-attest"
  gh_log="$CASE_DIR/gh.log"
  OMABLADE_GH_LOG="$gh_log" OMABLADE_TEST_FAIL_ATTEST="$CASE_DIR/fail-attest" \
    OMABLADE_RELEASE_BASE="file://$release" ctl_ok "$h" install --no-plugin
  assert_str_contains "$LAST_ERR" "prebuilt build provenance verification failed" \
    "bad attestation warning"
  assert_contains "$h/.local/bin/omablade" "# source-build-stub" \
    "bad attestation did not fall back to source build"
  assert_contains "$gh_log" "attestation verify" "gh attestation command"
  assert_contains "$gh_log" "--signer-workflow bteixeira691/omablade/.github/workflows/omablade-release.yml" \
    "signer workflow pin"

  # 12c prebuilt version mismatch fails verification and falls back to source build.
  new_case test12-bad-version
  version="$(tr -d '[:space:]' < "$CASE_REPO/VERSION")"
  new_home bad-version
  h=$CASE_HOME
  rm -f "$CASE_REPO/.build/switchblade"
  install_source_build_stub "$CASE_REPO"
  release="$CASE_DIR/release"
  prebuilt="$CASE_DIR/prebuilt-omablade"
  write_prebuilt_binary "$prebuilt" 9.9.9 "# prebuilt-wrong-version"
  make_release_asset "$release" "$version" "$prebuilt"
  OMABLADE_RELEASE_BASE="file://$release" ctl_ok "$h" install --no-plugin
  assert_str_contains "$LAST_ERR" "does not match 'switchblade $version'" \
    "version mismatch warning"
  assert_contains "$h/.local/bin/omablade" "# source-build-stub" \
    "version mismatch did not fall back to source build"

  # 12d --build skips prebuilt fetch even when a valid release is available.
  new_case test12-build
  version="$(tr -d '[:space:]' < "$CASE_REPO/VERSION")"
  new_home build-flag
  h=$CASE_HOME
  rm -f "$CASE_REPO/.build/switchblade"
  install_source_build_stub "$CASE_REPO"
  release="$CASE_DIR/release"
  prebuilt="$CASE_DIR/prebuilt-omablade"
  write_prebuilt_binary "$prebuilt" "$version" "# prebuilt-release"
  make_release_asset "$release" "$version" "$prebuilt"
  OMABLADE_RELEASE_BASE="file://$release" ctl_ok "$h" install --build --no-plugin
  assert_contains "$h/.local/bin/omablade" "# source-build-stub" \
    "--build did not use source build"
  [[ $LAST_ERR != *prebuilt* ]] \
    || fail "--build attempted prebuilt fetch: $LAST_ERR"
  assert_eq "$(sha256 "$CASE_REPO/.build/switchblade")" \
    "$(sha256 "$h/.local/bin/omablade")" "--build source binary mismatch"
  echo "  ok"
}

test_auto_update() {
  echo "== test 12e: Omablade automatic updates"
  local h version release prebuilt api next_version next_prebuilt
  version="$(tr -d '[:space:]' < "$CASE_REPO/VERSION")"
  IFS=. read -r major minor patch <<< "$version"
  next_version="$major.$minor.$((patch + 1))"
  release="$CASE_DIR/release"
  prebuilt="$CASE_DIR/prebuilt-$version"
  next_prebuilt="$CASE_DIR/prebuilt-$next_version"
  api="$CASE_DIR/latest-$next_version.json"
  write_prebuilt_binary "$prebuilt" "$version" "# release-$version"
  write_prebuilt_binary "$next_prebuilt" "$next_version" "# release-$next_version"
  make_release_asset "$release" "$version" "$prebuilt"
  make_release_asset "$release" "$next_version" "$next_prebuilt"
  printf '{"tag_name":"omablade-v%s","draft":false,"prerelease":false}\n' "$next_version" > "$api"
  rm -f "$CASE_REPO/.build/switchblade"

  # 12e1 --check reports a newer GitHub release without downloading or replacing the binary.
  new_home update-check
  h=$CASE_HOME
  OMABLADE_RELEASE_BASE="file://$release" ctl_ok "$h" install --no-plugin
  local before_sha
  before_sha="$(sha256 "$h/.local/bin/omablade")"
  OMABLADE_RELEASE_BASE="file://$release" OMABLADE_RELEASE_API="file://$api" \
    ctl_ok "$h" update --check
  assert_str_contains "$LAST_OUT" "Update available: Omablade $version -> $next_version" \
    "--check output"
  assert_eq "$before_sha" "$(sha256 "$h/.local/bin/omablade")" \
    "--check replaced the installed binary"
  [[ ! -e "$h/.local/state/omablade/update.status" ]] \
    || fail "--check wrote update.status"

  # 12e2 update installs the latest verified Omablade release and records it.
  local gh_log="$CASE_DIR/update-gh.log"
  OMABLADE_RELEASE_BASE="file://$release" OMABLADE_RELEASE_API="file://$api" \
    OMABLADE_GH_LOG="$gh_log" ctl_ok "$h" update
  assert_str_contains "$LAST_OUT" "==> Omablade $next_version is installed" "update output"
  assert_eq "$(sha256 "$next_prebuilt")" "$(sha256 "$h/.local/bin/omablade")" \
    "update did not install the latest release binary"
  assert_eq "$next_version" \
    "$(receipt_field "$h/.local/state/omablade/install.state" release)" \
    "update did not record the latest release"
  assert_contains "$gh_log" "attestation verify" "update did not verify provenance"
  assert_eq installed "$(receipt_field "$h/.local/state/omablade/update.status" status)" \
    "update status"
  assert_eq "$next_version" \
    "$(receipt_field "$h/.local/state/omablade/update.status" latest)" "update status latest"
  [[ -z "$(find "$h/.tmp" -maxdepth 1 -name 'omablade-release.*' -print -quit)" ]] \
    || fail "update left a release temp dir"

  # 12e3 a second check reports up to date.
  OMABLADE_RELEASE_BASE="file://$release" OMABLADE_RELEASE_API="file://$api" \
    ctl_ok "$h" update --check
  assert_str_contains "$LAST_OUT" \
    "Omablade $next_version is up to date (latest release: $next_version)." \
    "up-to-date output"

  # 12e4 bootstrap must not downgrade a recorded release newer than the checkout VERSION.
  OMABLADE_RELEASE_BASE="file://$CASE_DIR/no-release" ctl_ok "$h" --bootstrap
  assert_eq "$(sha256 "$next_prebuilt")" "$(sha256 "$h/.local/bin/omablade")" \
    "bootstrap downgraded a newer automatic update"
  assert_eq "$next_version" \
    "$(receipt_field "$h/.local/state/omablade/install.state" release)" \
    "bootstrap rewrote the newer release receipt"

  # 12e5 --auto is off by default (opt-in) and leaves the binary untouched.
  new_home update-auto-default
  h=$CASE_HOME
  OMABLADE_RELEASE_BASE="file://$release" ctl_ok "$h" install --no-plugin
  before_sha="$(sha256 "$h/.local/bin/omablade")"
  OMABLADE_RELEASE_BASE="file://$release" OMABLADE_RELEASE_API="file://$api" \
    ctl_ok "$h" update --auto
  assert_eq "$before_sha" "$(sha256 "$h/.local/bin/omablade")" \
    "update --auto installed without opt-in"
  assert_eq disabled "$(receipt_field "$h/.local/state/omablade/update.status" status)" \
    "auto default off status"

  # 12e5b explicit U=0 keeps Automatic Updates off.
  mkdir -p "$h/.config/switchblade"
  printf '# switchblade-overrides v2\nU\t0\n' > "$h/.config/switchblade/overrides.tsv"
  OMABLADE_RELEASE_BASE="file://$release" OMABLADE_RELEASE_API="file://$api" \
    ctl_ok "$h" update --auto
  assert_eq "$before_sha" "$(sha256 "$h/.local/bin/omablade")" \
    "update --auto ignored Automatic Updates off"
  assert_eq disabled "$(receipt_field "$h/.local/state/omablade/update.status" status)" \
    "auto off status"

  # 12e6 --auto installs the latest release when Automatic Updates is explicitly on.
  new_home update-auto-on
  h=$CASE_HOME
  OMABLADE_RELEASE_BASE="file://$release" ctl_ok "$h" install --no-plugin
  mkdir -p "$h/.config/switchblade"
  printf '# switchblade-overrides v2\nU\t1\n' > "$h/.config/switchblade/overrides.tsv"
  OMABLADE_RELEASE_BASE="file://$release" OMABLADE_RELEASE_API="file://$api" \
    ctl_ok "$h" update --auto
  assert_eq "$(sha256 "$next_prebuilt")" "$(sha256 "$h/.local/bin/omablade")" \
    "update --auto did not install the latest release"
  assert_eq installed "$(receipt_field "$h/.local/state/omablade/update.status" status)" \
    "auto on status"

  # 12e7 --auto defers while the Omablade panel is visible.
  new_home update-auto-visible
  h=$CASE_HOME
  OMABLADE_RELEASE_BASE="file://$release" ctl_ok "$h" install --no-plugin
  mkdir -p "$h/.config/switchblade"
  printf '# switchblade-overrides v2\nU\t1\n' > "$h/.config/switchblade/overrides.tsv"
  cat > "$h/.local/bin/omablade" <<'SH'
#!/usr/bin/env bash
if [[ ${1:-} == ctl && ${2:-} == status ]]; then
  printf '{"running":true,"visible":true}\n'
  exit 0
fi
exit 0
SH
  chmod 0755 "$h/.local/bin/omablade"
  before_sha="$(sha256 "$h/.local/bin/omablade")"
  OMABLADE_RELEASE_BASE="file://$release" OMABLADE_RELEASE_API="file://$api" \
    ctl_ok "$h" update --auto
  assert_eq "$before_sha" "$(sha256 "$h/.local/bin/omablade")" \
    "update --auto installed while the panel was visible"
  assert_eq deferred "$(receipt_field "$h/.local/state/omablade/update.status" status)" \
    "auto deferral status"

  # 12e8 a malformed GitHub response fails safely and keeps the current binary.
  new_home update-invalid-api
  h=$CASE_HOME
  OMABLADE_RELEASE_BASE="file://$release" ctl_ok "$h" install --no-plugin
  printf '{"tag_name":"not-an-omablade-release"}\n' > "$CASE_DIR/bad-latest.json"
  before_sha="$(sha256 "$h/.local/bin/omablade")"
  OMABLADE_RELEASE_BASE="file://$release" \
    OMABLADE_RELEASE_API="file://$CASE_DIR/bad-latest.json" ctl_fail "$h" update --check
  assert_str_contains "$LAST_ERR" "latest Omablade release tag is missing or invalid" \
    "invalid release tag warning"
  assert_eq "$before_sha" "$(sha256 "$h/.local/bin/omablade")" \
    "invalid release check replaced the binary"
  echo "  ok"
}

# 13. Menu sync status doctor reporting and trimmed status.
test_menu_sync_status_doctor() {
  echo "== test 13: menu sync status and doctor"
  new_case test13
  local h ext state status

  # 13a clean install: doctor reports ok with manifest bytes.
  new_home doctor-ok
  h=$CASE_HOME
  ext="$h/.config/switchblade/extensions/omarchy"
  state="$h/.local/state/omablade"
  status="$state/menu-sync.status"
  mkdir -p "$h/.config/omarchy"
  ctl_ok "$h" install
  run_doctor "$h"
  assert_eq 0 "$LAST_DOCTOR_RC" "doctor should pass after clean install"
  assert_contains "$CASE_DIR/doctor.out" \
    "ok    menu sync status ok (source=install" "doctor ok status"
  assert_contains "$CASE_DIR/doctor.out" "info  menu sync manifest: " \
    "doctor manifest bytes"

  # 13b missing status while a manifest exists: doctor fails.
  new_home doctor-missing
  h=$CASE_HOME
  ext="$h/.config/switchblade/extensions/omarchy"
  state="$h/.local/state/omablade"
  status="$state/menu-sync.status"
  mkdir -p "$h/.config/omarchy"
  ctl_ok "$h" install
  rm -f "$status"
  run_doctor "$h"
  [[ $LAST_DOCTOR_RC -ne 0 ]] || fail "doctor passed with missing status"
  assert_contains "$CASE_DIR/doctor.out" \
    "FAIL  menu sync status is missing ($status)" "doctor missing status"
  assert_contains "$CASE_DIR/doctor.out" "rerun menu sync: node $ext/sync.js" \
    "doctor missing status remedy"

  # 13c missing status with no manifest yet: doctor reports informational absence.
  rm -f "$ext/switchblade.toml"
  local receipt_tmp="$state/.receipt.test"
  awk '!/^switchblade\.toml=/' "$state/extensions.state" > "$receipt_tmp"
  chmod 0600 "$receipt_tmp"
  mv -f "$receipt_tmp" "$state/extensions.state"
  run_doctor "$h"
  assert_eq 0 "$LAST_DOCTOR_RC" "doctor should pass with no manifest/status yet"
  assert_contains "$CASE_DIR/doctor.out" \
    "info  menu sync status is missing; it is recorded by install" \
    "doctor informational missing status"

  # 13d real sync refusal writes an error status doctor reports as failure.
  new_home doctor-error
  h=$CASE_HOME
  ext="$h/.config/switchblade/extensions/omarchy"
  state="$h/.local/state/omablade"
  status="$state/menu-sync.status"
  mkdir -p "$h/.config/omarchy"
  ctl_ok "$h" install
  printf '\n# tampered manifest\n' >> "$ext/switchblade.toml"
  if run_sync_child "$h" "$ext"; then
    cat "$CASE_DIR/sync.err" >&2
    fail "sync.js succeeded on modified manifest during doctor test"
  fi
  assert_eq error "$(status_field "$status" status)" "sync error status value"
  run_doctor "$h"
  [[ $LAST_DOCTOR_RC -ne 0 ]] || fail "doctor passed with error status"
  assert_contains "$CASE_DIR/doctor.out" \
    "FAIL  menu sync failed (source=manual" "doctor error status"
  assert_contains "$CASE_DIR/doctor.out" \
    "does not match the recorded extension receipt" "doctor error message"

  # 13e oversized manifest records trimmed=1 with the trimmed message.
  new_home sync-trimmed
  h=$CASE_HOME
  ext="$h/.config/switchblade/extensions/omarchy"
  state="$h/.local/state/omablade"
  status="$state/menu-sync.status"
  mkdir -p "$ext" "$state"
  cp "$ROOT/packaging/omarchy/extensions/omarchy/sync.js" "$ext/sync.js"
  write_extension_receipt "$state" "$ext"
  {
    printf '[\n'
    local i
    for ((i = 1; i <= 1300; i++)); do
      ((i > 1)) && printf ',\n'
      printf '  {"id":"item%04d","label":"Item %04d","kind":"action"}' "$i" "$i"
    done
    printf '\n]\n'
  } > "$CASE_OMARCHY/default/omarchy/omarchy-menu.jsonc"
  run_sync_child "$h" "$ext" || {
    cat "$CASE_DIR/sync.err" >&2
    fail "oversized manifest sync failed"
  }
  [[ -f $status ]] || fail "trimmed sync status missing"
  assert_eq ok "$(status_field "$status" status)" "trimmed status value"
  assert_eq manual "$(status_field "$status" source)" "trimmed status source"
  assert_eq 1 "$(status_field "$status" trimmed)" "trimmed status flag"
  local trimmed_sha trimmed_bytes
  trimmed_sha="$(sha256 "$ext/switchblade.toml")"
  trimmed_bytes="$(wc -c < "$ext/switchblade.toml" | tr -d '[:space:]')"
  assert_eq "$trimmed_sha" "$(status_field "$status" manifest_sha256)" \
    "trimmed status manifest hash"
  assert_eq "$trimmed_bytes" "$(status_field "$status" manifest_bytes)" \
    "trimmed status manifest bytes"
  (( trimmed_bytes > 240 * 1024 )) || fail "oversized fixture was not large enough"
  assert_str_contains "$(status_field "$status" message)" \
    "manifest exceeded" "trimmed status message"
  echo "  ok"
}

# 14. setup hyprland chooses a free chord, preserves omablade.lua, and wires autostart.
test_setup_hyprland() {
  echo "== test 14: Hyprland setup chords, existing binding and autostart"
  new_case test14
  local h hypr omabladefile before after

  # 14a dictation owns ALT+SPACE; plugin enabled -> fallback chord, no exec_on_start.
  new_home hypr-fallback
  h=$CASE_HOME
  hypr="$h/.config/hypr"
  omabladefile="$hypr/omablade.lua"
  mkdir -p "$hypr" "$h/.config/omarchy" "$h/.local/bin"
  : > "$hypr/hyprland.lua"
  write_stub_binary "$h/.local/bin/omablade"
  cat > "$h/.config/omarchy/stub-keybindings.txt" <<'EOF'
ALT + SPACE                           → Toggle dictation  exec  omarchy-dictation toggle
SUPER + ALT + SPACE                   → Apps              exec  omarchy-dock
EOF
  ctl_ok "$h" setup hyprland --yes
  assert_contains "$omabladefile" \
    'o.bind("ALT + SHIFT + SPACE", "Omablade launcher", hl.dsp.global("omablade:toggle"), { submap_universal = true })' "fallback chord written"
  assert_contains "$omabladefile" \
    'hl.layer_rule({ match = { namespace = "^switchblade$" }, blur = true, ignore_alpha = 0.3 })' \
    "layer blur rule written"
  assert_eq 1 "$(grep -c 'o\.bind(' "$omabladefile")" "only one Omablade binding"
  assert_eq 0 "$(grep -c 'o\.rebind(' "$omabladefile")" \
    "default setup omits Omarchy shortcuts"
  if grep -q 'SUPER + CTRL + C' "$omabladefile"; then
    fail "default setup wrote Omarchy shortcut bindings"
  fi
  assert_eq 0 "$(grep -c 'o\.exec_on_start(' "$omabladefile")" \
    "plugin-enabled setup omits exec_on_start"
  assert_contains "$omabladefile" \
    'Startup is managed by the Omablade Omarchy plugin service' "plugin startup comment"
  assert_str_contains "$LAST_OUT" "ALT + SHIFT + SPACE" "setup prints chosen chord"
  assert_contains "$hypr/hyprland.lua" 'require("hypr.omablade")' "require appended"

  # Existing omablade.lua stays byte-for-byte intact and doctor reports its chord.
  printf '%s\n' '-- keep this line' >> "$omabladefile"
  before="$(sha256 "$omabladefile")"
  ctl_ok "$h" setup hyprland --yes
  after="$(sha256 "$omabladefile")"
  assert_eq "$before" "$after" "existing omablade.lua preserved"
  run_doctor "$h"
  assert_contains "$CASE_DIR/doctor.out" \
    "hotkey binds ALT + SHIFT + SPACE" "doctor reports binding chord"
  assert_contains "$CASE_DIR/doctor.out" \
    "plugin service manages startup" "doctor reports plugin startup"
  echo "  ok"

  # 14b both ALT+SPACE and ALT+SHIFT+SPACE taken -> third candidate.
  new_home hypr-third
  h=$CASE_HOME
  hypr="$h/.config/hypr"
  omabladefile="$hypr/omablade.lua"
  mkdir -p "$hypr" "$h/.config/omarchy" "$h/.local/bin"
  : > "$hypr/hyprland.lua"
  write_stub_binary "$h/.local/bin/omablade"
  cat > "$h/.config/omarchy/stub-keybindings.txt" <<'EOF'
ALT + SPACE                           → Toggle dictation  exec  omarchy-dictation toggle
SHIFT ALT + SPACE                     → Other             exec  other
EOF
  ctl_ok "$h" setup hyprland --yes
  assert_contains "$omabladefile" \
    'o.bind("SUPER + SHIFT + ALT + SPACE", "Omablade launcher", hl.dsp.global("omablade:toggle"), { submap_universal = true })' "third fallback chord written"
  assert_eq 1 "$(grep -c 'o\.bind(' "$omabladefile")" "single binding on third chord"
  echo "  ok"

  # 14c all candidates taken -> fail clearly, write nothing.
  new_home hypr-all-taken
  h=$CASE_HOME
  hypr="$h/.config/hypr"
  mkdir -p "$hypr" "$h/.config/omarchy" "$h/.local/bin"
  : > "$hypr/hyprland.lua"
  write_stub_binary "$h/.local/bin/omablade"
  cat > "$h/.config/omarchy/stub-keybindings.txt" <<'EOF'
ALT + SPACE                           → Toggle dictation  exec  omarchy-dictation toggle
SHIFT ALT + SPACE                     → Other             exec  other
SUPER SHIFT ALT + SPACE               → Another           exec  another
EOF
  ctl_fail "$h" setup hyprland --yes
  assert_str_contains "$LAST_ERR" "ALT + SPACE" "all-taken error lists first candidate"
  assert_str_contains "$LAST_ERR" "ALT + SHIFT + SPACE" "all-taken error lists second candidate"
  assert_str_contains "$LAST_ERR" "SUPER + SHIFT + ALT + SPACE" \
    "all-taken error lists third candidate"
  [[ ! -e "$hypr/omablade.lua" ]] || fail "all candidates taken still wrote omablade.lua"
  echo "  ok"

  # 14d plugin disabled -> standalone exec_on_start lines; --no-plugin also forces them.
  new_home hypr-standalone
  h=$CASE_HOME
  hypr="$h/.config/hypr"
  omabladefile="$hypr/omablade.lua"
  mkdir -p "$hypr" "$h/.config/omarchy" "$h/.local/bin"
  : > "$hypr/hyprland.lua"
  write_stub_binary "$h/.local/bin/omablade"
  : > "$h/.config/omarchy/stub-plugin-disabled"
  ctl_ok "$h" setup hyprland --yes
  assert_contains "$omabladefile" \
    'o.bind("ALT + SPACE", "Omablade",' "default chord when free"
  assert_eq 2 "$(grep -c 'o\.exec_on_start(' "$omabladefile")" \
    "standalone setup writes daemon and watcher exec_on_start"
  assert_contains "$omabladefile" "--background" "daemon exec_on_start"
  assert_contains "$omabladefile" "watch.sh" "watcher exec_on_start"
  assert_contains "$omabladefile" \
    'Start the launcher daemon and live Omarchy menu watcher at login.' \
    "standalone startup comment"
  run_doctor "$h"
  assert_contains "$CASE_DIR/doctor.out" \
    "plugin service is not managing startup" "doctor reports standalone startup"

  new_home hypr-no-plugin-flag
  h=$CASE_HOME
  hypr="$h/.config/hypr"
  omabladefile="$hypr/omablade.lua"
  mkdir -p "$hypr" "$h/.config/omarchy" "$h/.local/bin"
  : > "$hypr/hyprland.lua"
  write_stub_binary "$h/.local/bin/omablade"
  ctl_ok "$h" setup hyprland --yes --no-plugin
  assert_eq 2 "$(grep -c 'o\.exec_on_start(' "$omabladefile")" \
    "--no-plugin writes exec_on_start even when plugin enabled"
  echo "  ok"

  # 14e legacy Omablade block counts as free, is migrated, and doctor detects it.
  new_home hypr-legacy
  h=$CASE_HOME
  hypr="$h/.config/hypr"
  omabladefile="$hypr/omablade.lua"
  mkdir -p "$hypr" "$h/.config/omarchy" "$h/.local/bin"
  : > "$hypr/hyprland.lua"
  write_stub_binary "$h/.local/bin/omablade"
  cat > "$hypr/bindings.lua" <<'LUA'
-- omablade: begin
o.bind("ALT + SPACE", "Omablade", "'/old/omablade' --toggle")
-- omablade: end
LUA
  cat > "$h/.config/omarchy/stub-keybindings.txt" <<'EOF'
ALT + SPACE                           → Omablade            exec  '/old/omablade' --toggle
EOF
  ctl_ok "$h" setup hyprland --yes
  assert_contains "$omabladefile" \
    'o.bind("ALT + SPACE", "Omablade launcher", hl.dsp.global("omablade:toggle"), { submap_universal = true })' "legacy Omablade binding treated as free"
  if grep -q -- '-- omablade: begin' "$hypr/bindings.lua"; then
    fail "legacy Omablade block was not migrated out of bindings.lua"
  fi
  assert_eq 1 "$(grep -c 'o\.bind(' "$omabladefile")" "no duplicate binding after migration"

  new_home doctor-legacy
  h=$CASE_HOME
  hypr="$h/.config/hypr"
  mkdir -p "$hypr" "$h/.config/omarchy"
  cat > "$hypr/bindings.lua" <<'LUA'
-- omablade: begin
o.bind("ALT + SHIFT + SPACE", "Omablade", "'/old/omablade' --toggle")
-- omablade: end
LUA
  run_doctor "$h"
  assert_contains "$CASE_DIR/doctor.out" "legacy hotkey file" \
    "doctor reports legacy hotkey file"
  assert_contains "$CASE_DIR/doctor.out" "hotkey binds ALT + SHIFT + SPACE" \
    "doctor reports legacy binding chord"
  echo "  ok"

  # 14f opt-in replaces stock Omarchy submenu shortcuts without touching Super+Space.
  new_home hypr-omarchy-keybindings
  h=$CASE_HOME
  hypr="$h/.config/hypr"
  omabladefile="$hypr/omablade.lua"
  mkdir -p "$hypr" "$h/.config/omarchy" "$h/.local/bin"
  : > "$hypr/hyprland.lua"
  write_stub_binary "$h/.local/bin/omablade"
  cat > "$h/.config/omarchy/stub-keybindings.txt" <<'EOF'
SUPER CTRL + C                        → Capture menu
SUPER CTRL + O                        → Toggle menu
SUPER CTRL + H                        → Hardware menu
SUPER CTRL + T                        → Theme menu
SUPER SHIFT CTRL + SPACE              → Theme menu
SUPER + ESCAPE                        → System menu
SUPER CTRL + V                        → Clipboard manager
SUPER CTRL + E                        → Emojis
EOF
  ctl_ok "$h" setup hyprland --yes --omarchy-keybindings
  assert_contains "$omabladefile" 'o.bind("ALT + SPACE", "Omablade launcher", hl.dsp.global("omablade:toggle"), { submap_universal = true })' \
    "opt-in keeps toggle binding"
  assert_contains "$omabladefile" 'o.rebind("SUPER + CTRL + C", "Capture menu (Omablade)", hl.dsp.global("omablade:capture"), { submap_universal = true })' \
    "capture shortcut rebound"
  assert_contains "$omabladefile" 'o.rebind("SUPER + CTRL + O", "Toggle menu (Omablade)", hl.dsp.global("omablade:toggle_menu"), { submap_universal = true })' \
    "toggle menu shortcut rebound"
  assert_contains "$omabladefile" 'o.rebind("SUPER + CTRL + H", "Hardware menu (Omablade)", hl.dsp.global("omablade:hardware"), { submap_universal = true })' \
    "hardware shortcut rebound"
  assert_contains "$omabladefile" 'o.rebind("SUPER + CTRL + T", "Theme menu (Omablade)", hl.dsp.global("omablade:theme"), { submap_universal = true })' \
    "theme shortcut rebound"
  assert_contains "$omabladefile" \
    'o.rebind("SUPER + SHIFT + CTRL + SPACE", "Theme menu (Omablade)", hl.dsp.global("omablade:theme"), { submap_universal = true })' \
    "alternate theme shortcut rebound"
  assert_eq 2 "$(grep -c 'hl.dsp.global("omablade:theme")' "$omabladefile")" \
    "both theme shortcuts use the theme global"
  assert_contains "$omabladefile" 'o.rebind("SUPER + ESCAPE", "System menu (Omablade)", hl.dsp.global("omablade:system"), { submap_universal = true })' \
    "system shortcut rebound"
  assert_contains "$omabladefile" 'o.rebind("SUPER + CTRL + V", "Clipboard (Omablade)", hl.dsp.global("omablade:clipboard"), { submap_universal = true })' \
    "clipboard shortcut rebound"
  assert_contains "$omabladefile" 'o.rebind("SUPER + CTRL + E", "Emoji (Omablade)", hl.dsp.global("omablade:emoji"), { submap_universal = true })' \
    "emoji shortcut rebound"
  assert_contains "$omabladefile" 'hl.dsp.global("omablade:toggle")' "toggle global shortcut"
  assert_contains "$omabladefile" 'hl.layer_rule({ match = { namespace = "^switchblade$" }, blur = true, ignore_alpha = 0.3 })' "layer blur rule"
  assert_eq 0 "$(grep -c 'SUPER + CTRL + ALT + SPACE' "$omabladefile")" \
    "no invented fallback chord"
  assert_eq 0 "$(grep -c 'SUPER + SPACE' "$omabladefile")" \
    "stock Super+Space menu binding untouched"
  assert_eq 8 "$(grep -c '^o\.rebind(' "$omabladefile")" "eight Omarchy shortcut rebinds"
  assert_eq 1 "$(grep -c '^o\.bind(' "$omabladefile")" "toggle binding only"
  assert_eq 1 "$(grep -c '^-- Omarchy submenu shortcuts' "$omabladefile")" \
    "Omarchy shortcuts comment"
  assert_eq 0 "$(grep -c 'o\.exec_on_start(' "$omabladefile")" \
    "opt-in plugin setup omits exec_on_start"
  if command -v luac >/dev/null 2>&1; then
    luac -p "$omabladefile" >/dev/null 2>&1 || fail "generated omablade.lua is not valid Lua"
  fi

  printf '%s\n' '-- keep this line' >> "$omabladefile"
  before="$(sha256 "$omabladefile")"
  ctl_ok "$h" setup hyprland --yes --omarchy-keybindings
  after="$(sha256 "$omabladefile")"
  assert_eq "$before" "$after" "existing omablade.lua preserved with opt-in"
  run_doctor "$h"
  assert_contains "$CASE_DIR/doctor.out" "hotkey binds ALT + SPACE" \
    "doctor reports opt-in toggle chord"
  echo "  ok"

  # 14g opt-in refuses conflicting custom bindings and writes nothing.
  new_home hypr-omarchy-conflict
  h=$CASE_HOME
  hypr="$h/.config/hypr"
  mkdir -p "$hypr" "$h/.config/omarchy" "$h/.local/bin"
  : > "$hypr/hyprland.lua"
  write_stub_binary "$h/.local/bin/omablade"
  cat > "$h/.config/omarchy/stub-keybindings.txt" <<'EOF'
SUPER CTRL + C                        → My terminal        exec  alacritty
SUPER CTRL + O                        → Toggle menu
SUPER CTRL + H                        → Hardware menu
SUPER CTRL + T                        → Theme menu
SUPER SHIFT CTRL + SPACE              → Theme menu
SUPER + ESCAPE                        → System menu
SUPER CTRL + V                        → Clipboard manager
SUPER CTRL + E                        → Emojis
EOF
  ctl_fail "$h" setup hyprland --yes --omarchy-keybindings
  assert_str_contains "$LAST_ERR" "SUPER + CTRL + C" "conflicting shortcut reported"
  assert_str_contains "$LAST_ERR" "already bound" "conflicting shortcut error"
  [[ ! -e "$hypr/omablade.lua" ]] || fail "conflict still wrote omablade.lua"
  assert_eq 0 "$(grep -c 'hypr.omablade' "$hypr/hyprland.lua" 2>/dev/null || true)" \
    "conflict did not touch hyprland.lua"

  echo "  ok"
}

# 15. Plugin service bootstrap installs everything without manual setup and is idempotent.
test_bootstrap() {
  echo "== test 15: plugin bootstrap fresh, idempotent, prebuilt and Node fallback"
  new_case test15
  local h ext state status binary marker build_marker
  local binary_sha receipt_sha status_sha ext_sha desktop_sha

  new_home bootstrap-fresh
  h=$CASE_HOME
  ext="$h/.config/switchblade/extensions/omarchy"
  state="$h/.local/state/omablade"
  status="$state/bootstrap.status"
  binary="$h/.local/bin/omablade"
  marker="$CASE_DIR/bootstrap-runtime"
  write_stateful_stub_binary "$CASE_REPO/.build/switchblade" "$marker"

  ctl_ok "$h" --bootstrap
  [[ -x $binary ]] || fail "bootstrap did not install the native binary"
  assert_eq "$(sha256 "$CASE_REPO/.build/switchblade")" "$(sha256 "$binary")" \
    "bootstrap binary differs from the local build"
  assert_eq "$(tr -d '[:space:]' < "$CASE_REPO/VERSION")" \
    "$(receipt_field "$state/install.state" release)" "install state release"
  for f in sync.js watch.js watch.sh run-action; do
    [[ -f $ext/$f ]] || fail "bootstrap did not install $f"
    assert_eq "$(sha256 "$CASE_REPO/packaging/omarchy/extensions/omarchy/$f")" \
      "$(sha256 "$ext/$f")" "bootstrap $f differs from source"
  done
  [[ -f $ext/switchblade.toml ]] || fail "bootstrap did not write the menu manifest"
  assert_eq "$(sha256 "$ext/switchblade.toml")" \
    "$(receipt_field "$state/extensions.state" switchblade.toml)" \
    "bootstrap manifest receipt hash"
  [[ -f $status ]] || fail "bootstrap status missing"
  assert_eq ok "$(receipt_field "$status" status)" "bootstrap status value"
  assert_eq 600 "$(mode_of "$status")" "bootstrap status mode"
  [[ -f "$h/.local/share/applications/omablade.desktop" ]] \
    || fail "bootstrap did not install the desktop entry"
  assert_contains "$h/.local/share/applications/omablade.desktop" \
    "X-Omablade-Managed=true" "managed desktop marker"
  [[ -L "$h/.local/bin/omablade-ctl" ]] || fail "bootstrap did not link the CLI"
  [[ -f "$marker/running" ]] || fail "bootstrap did not start the daemon"

  # Second run must not redownload, rebuild, or rewrite owned files.
  rm -f "$CASE_REPO/.build/switchblade"
  build_marker="$CASE_DIR/build-called"
  cat > "$CASE_REPO/scripts/build-linux.sh" <<SH
#!/usr/bin/env bash
touch "$build_marker"
exit 1
SH
  chmod 0755 "$CASE_REPO/scripts/build-linux.sh"
  binary_sha="$(sha256 "$binary")"
  receipt_sha="$(sha256 "$state/install.state")"
  status_sha="$(sha256 "$status")"
  ext_sha="$(sha256 "$ext/sync.js")"
  desktop_sha="$(sha256 "$h/.local/share/applications/omablade.desktop")"

  OMABLADE_RELEASE_BASE="file://$CASE_DIR/no-release" ctl_ok "$h" --bootstrap
  [[ ! -e $build_marker ]] || fail "second bootstrap ran the source build"
  assert_eq "$binary_sha" "$(sha256 "$binary")" "second bootstrap replaced binary"
  assert_eq "$receipt_sha" "$(sha256 "$state/install.state")" \
    "second bootstrap changed install state"
  assert_eq "$status_sha" "$(sha256 "$status")" \
    "second bootstrap rewrote ok status"
  assert_eq "$ext_sha" "$(sha256 "$ext/sync.js")" \
    "second bootstrap rewrote extension files"
  assert_eq "$desktop_sha" "$(sha256 "$h/.local/share/applications/omablade.desktop")" \
    "second bootstrap rewrote desktop entry"

  # 15b. A checkout without .build/switchblade prefers the verified prebuilt release.
  new_case test15-prebuilt
  local version release prebuilt
  version="$(tr -d '[:space:]' < "$CASE_REPO/VERSION")"
  new_home bootstrap-prebuilt
  h=$CASE_HOME
  binary="$h/.local/bin/omablade"
  rm -f "$CASE_REPO/.build/switchblade"
  install_source_build_stub "$CASE_REPO"
  release="$CASE_DIR/release"
  prebuilt="$CASE_DIR/prebuilt-omablade"
  write_prebuilt_binary "$prebuilt" "$version" "# prebuilt-release"
  make_release_asset "$release" "$version" "$prebuilt"
  OMABLADE_RELEASE_BASE="file://$release" ctl_ok "$h" --bootstrap
  assert_eq "$(sha256 "$prebuilt")" "$(sha256 "$binary")" \
    "bootstrap did not install the verified prebuilt release"
  [[ ! -e "$CASE_REPO/.build/switchblade" ]] \
    || fail "bootstrap ran a source build despite the verified prebuilt"
  binary_sha="$(sha256 "$binary")"
  rm -rf "$release"
  OMABLADE_RELEASE_BASE="file://$release" ctl_ok "$h" --bootstrap
  assert_eq "$binary_sha" "$(sha256 "$binary")" \
    "idle prebuilt bootstrap replaced the binary"

  # 15c. Without Node the bootstrap still installs the bundled fallback manifest.
  new_case test15-nonode
  local saved_path=$TEST_PATH fallback_sha fallback_bytes
  new_home bootstrap-nonode
  h=$CASE_HOME
  write_stateful_stub_binary "$CASE_REPO/.build/switchblade" "$CASE_DIR/nonode-runtime"
  ext="$h/.config/switchblade/extensions/omarchy"
  state="$h/.local/state/omablade"
  fallback_sha="$(sha256 "$CASE_REPO/packaging/omarchy/extensions/omarchy/fallback.toml.in")"
  fallback_bytes="$(wc -c < "$CASE_REPO/packaging/omarchy/extensions/omarchy/fallback.toml.in" | tr -d '[:space:]')"
  TEST_PATH="$NO_NODE_PATH"
  ctl_ok "$h" --bootstrap
  TEST_PATH=$saved_path
  assert_str_contains "$LAST_ERR" \
    "installed the bundled fallback Omarchy menu manifest" "bootstrap fallback warning"
  [[ -f "$CASE_DIR/nonode-runtime/running" ]] \
    || fail "bootstrap did not start the daemon without Node"
  assert_eq "$fallback_sha" "$(sha256 "$ext/switchblade.toml")" \
    "bootstrap fallback manifest content"
  assert_eq "$fallback_sha" \
    "$(receipt_field "$state/extensions.state" switchblade.toml)" \
    "bootstrap fallback receipt hash"
  assert_eq fallback "$(receipt_field "$state/menu-sync.status" source)" \
    "bootstrap fallback status source"
  assert_eq "$fallback_bytes" \
    "$(receipt_field "$state/menu-sync.status" manifest_bytes)" \
    "bootstrap fallback status bytes"
  receipt_sha="$(sha256 "$state/extensions.state")"
  TEST_PATH="$NO_NODE_PATH"
  ctl_ok "$h" --bootstrap
  TEST_PATH=$saved_path
  assert_eq "$fallback_sha" "$(sha256 "$ext/switchblade.toml")" \
    "second fallback bootstrap rewrote manifest"
  assert_eq "$receipt_sha" "$(sha256 "$state/extensions.state")" \
    "second fallback bootstrap rewrote receipt"
  echo "  ok"
}

# 16. Bootstrap failures stop retrying and never overwrite unmanaged or modified files.
test_bootstrap_lock() {
  echo "== test 17: bootstrap lock is released before detached daemon"
  new_case test17
  new_home bootstrap-lock
  local h marker pid
  h=$CASE_HOME
  marker="$CASE_DIR/lock-runtime"
  write_persistent_stub_binary "$CASE_REPO/.build/switchblade" "$marker"
  ctl_ok "$h" --bootstrap
  [[ -f "$marker/running" ]] || fail "bootstrap did not start a persistent daemon"
  pid="$(cat "$marker/pid" 2>/dev/null || true)"
  if [[ -n $pid ]]; then PIDS+=("$pid"); fi
  rm -f "$h/.local/share/applications/omablade.desktop"
  ctl_ok "$h" --bootstrap
  [[ -f "$h/.local/share/applications/omablade.desktop" ]] \
    || fail "second bootstrap skipped while the daemon held the bootstrap lock"
  if [[ -n $pid ]]; then kill "$pid" 2>/dev/null || true; fi
  rm -f "$marker/running" "$marker/pid"
  echo "  ok"
}

test_bootstrap_safety() {
  echo "== test 16: bootstrap failure cooldown and ownership preservation"
  new_case test16
  local h ext state status receipt marker before

  # 16a. Failed install records failure and does not retry until the release changes.
  new_home bootstrap-fail
  h=$CASE_HOME
  ext="$h/.config/switchblade/extensions/omarchy"
  state="$h/.local/state/omablade"
  status="$state/bootstrap.status"
  rm -f "$CASE_REPO/.build/switchblade" "$CASE_REPO/scripts/build-linux.sh"
  OMABLADE_RELEASE_BASE="file://$CASE_DIR/no-release" ctl_fail "$h" --bootstrap
  [[ -f $status ]] || fail "bootstrap failure status missing"
  assert_eq failed "$(receipt_field "$status" status)" "bootstrap failure status"
  assert_str_contains "$LAST_ERR" "prebuilt" "bootstrap failure reason"
  [[ ! -e "$h/.local/bin/omablade" ]] || fail "binary installed on failed bootstrap"
  [[ ! -e "$ext" ]] || fail "extensions installed on failed bootstrap"
  before="$(sha256 "$status")"
  OMABLADE_RELEASE_BASE="file://$CASE_DIR/no-release" ctl_ok "$h" --bootstrap
  assert_eq "" "$LAST_OUT" "cooldown run printed stdout"
  assert_eq "" "$LAST_ERR" "cooldown run printed stderr"
  assert_eq "$before" "$(sha256 "$status")" "cooldown run rewrote failure status"
  [[ ! -e "$h/.local/bin/omablade" ]] || fail "cooldown run installed binary"
  OMABLADE_RELEASE_BASE="file://$CASE_DIR/no-release" ctl_ok "$h" --bootstrap
  assert_eq "" "$LAST_ERR" "repeated cooldown run printed stderr"
  assert_eq "$before" "$(sha256 "$status")" "repeated cooldown rewrote status"

  # A new plugin version allows one fresh attempt.
  printf '0.1.1\n' > "$CASE_REPO/VERSION"
  OMABLADE_RELEASE_BASE="file://$CASE_DIR/no-release" ctl_fail "$h" --bootstrap
  assert_eq 0.1.1 "$(receipt_field "$status" release)" \
    "new release did not retry failed bootstrap"

  # 16b. An unmanaged native binary is never overwritten or executed.
  new_case test16-unmanaged-bin
  new_home bootstrap-unmanaged-bin
  h=$CASE_HOME
  mkdir -p "$h/.local/bin"
  marker="$CASE_DIR/unmanaged-executed"
  cat > "$h/.local/bin/omablade" <<EOF
#!/usr/bin/env bash
printf 'executed\n' >> "$marker"
exit 0
EOF
  chmod 0755 "$h/.local/bin/omablade"
  before="$(sha256 "$h/.local/bin/omablade")"
  ctl_fail "$h" --bootstrap
  assert_str_contains "$LAST_ERR" "refusing to overwrite unmanaged" \
    "unmanaged binary refusal"
  [[ ! -e $marker ]] || fail "bootstrap executed an unmanaged binary"
  assert_eq "$before" "$(sha256 "$h/.local/bin/omablade")" \
    "unmanaged binary changed"
  [[ ! -e "$h/.local/state/omablade/extensions.state" ]] \
    || fail "receipt created despite unmanaged binary"
  [[ ! -e "$h/.config/switchblade/extensions/omarchy/sync.js" ]] \
    || fail "extensions installed despite unmanaged binary"
  ctl_ok "$h" --bootstrap
  [[ ! -e $marker ]] || fail "cooldown executed an unmanaged binary"
  assert_eq "$before" "$(sha256 "$h/.local/bin/omablade")" \
    "unmanaged binary changed during cooldown"

  # 16c. Foreign extension files are refused without installing the binary.
  new_case test16-foreign-ext
  new_home bootstrap-foreign-ext
  h=$CASE_HOME
  ext="$h/.config/switchblade/extensions/omarchy"
  mkdir -p "$ext"
  printf 'foreign sync\n' > "$ext/sync.js"
  chmod 0755 "$ext/sync.js"
  before="$(sha256 "$ext/sync.js")"
  ctl_fail "$h" --bootstrap
  assert_str_contains "$LAST_ERR" "found existing extension files" \
    "bootstrap foreign extension refusal"
  assert_eq "$before" "$(sha256 "$ext/sync.js")" "foreign extension changed"
  [[ ! -e "$h/.local/bin/omablade" ]] \
    || fail "binary installed despite foreign extension files"
  [[ ! -e "$h/.local/state/omablade/extensions.state" ]] \
    || fail "receipt created despite foreign extension files"

  # 16d. Unrelated files and a foreign desktop entry are preserved.
  new_case test16-preserve
  new_home bootstrap-preserve
  h=$CASE_HOME
  ext="$h/.config/switchblade/extensions/omarchy"
  mkdir -p "$ext" "$h/.local/share/applications"
  printf 'keep me\n' > "$ext/unrelated.txt"
  printf '[Desktop Entry]\nName=Foreign\n' \
    > "$h/.local/share/applications/omablade.desktop"
  before="$(sha256 "$h/.local/share/applications/omablade.desktop")"
  ctl_ok "$h" --bootstrap
  assert_eq "keep me" "$(<"$ext/unrelated.txt")" "unrelated extension file lost"
  assert_eq "$before" "$(sha256 "$h/.local/share/applications/omablade.desktop")" \
    "foreign desktop entry overwritten"

  # 16e. A modified managed extension is refused and preserved.
  printf '\n// tampered\n' >> "$ext/sync.js"
  before="$(sha256 "$ext/sync.js")"
  local bin_before receipt_sha
  bin_before="$(sha256 "$h/.local/bin/omablade")"
  receipt_sha="$(sha256 "$h/.local/state/omablade/extensions.state")"
  ctl_fail "$h" --bootstrap
  assert_str_contains "$LAST_ERR" "refusing to overwrite modified" \
    "bootstrap modified extension refusal"
  assert_eq "$before" "$(sha256 "$ext/sync.js")" "modified extension overwritten"
  assert_eq "$bin_before" "$(sha256 "$h/.local/bin/omablade")" \
    "binary changed on modified extension refusal"
  assert_eq "$receipt_sha" "$(sha256 "$h/.local/state/omablade/extensions.state")" \
    "receipt changed on modified extension refusal"

  # 16f. A modified managed binary is refused and never executed.
  new_case test16-modified-bin
  new_home bootstrap-modified-bin
  h=$CASE_HOME
  ctl_ok "$h" --bootstrap
  marker="$CASE_DIR/tampered-executed"
  cat > "$h/.local/bin/omablade" <<EOF
#!/usr/bin/env bash
printf 'executed\n' >> "$marker"
exit 0
EOF
  chmod 0755 "$h/.local/bin/omablade"
  before="$(sha256 "$h/.local/bin/omablade")"
  ctl_fail "$h" --bootstrap
  assert_str_contains "$LAST_ERR" "refusing to overwrite modified" \
    "bootstrap modified binary refusal"
  [[ ! -e $marker ]] || fail "bootstrap executed a modified binary"
  assert_eq "$before" "$(sha256 "$h/.local/bin/omablade")" \
    "modified binary changed"
  echo "  ok"
}

# 17. opencode start/stop/status uses `opencode service`, falls back to serve --service, and errors clearly.
test_opencode_cli() {
  echo "== test 17: opencode service toggle"
  new_case test17
  local h saved_path
  new_home opencode-toggle
  h=$CASE_HOME

  # Stopped status exits non-zero with a clear `stopped` line.
  ctl_fail "$h" opencode status
  assert_str_contains "$LAST_OUT" "stopped" "opencode status stopped"

  # Start uses the OpenCode service subcommand and reports the endpoint.
  ctl_ok "$h" opencode start
  assert_str_contains "$LAST_OUT" "OpenCode server started at http://127.0.0.1:49374" "opencode start output"
  ctl_ok "$h" opencode status
  assert_str_contains "$LAST_OUT" "http://127.0.0.1:49374" "opencode status running"
  ctl_ok "$h" opencode start
  assert_str_contains "$LAST_OUT" "already running" "opencode start idempotent"
  ctl_ok "$h" opencode stop
  assert_str_contains "$LAST_OUT" "OpenCode server stopped" "opencode stop output"
  ctl_fail "$h" opencode status
  assert_str_contains "$LAST_OUT" "stopped" "opencode status after stop"
  ctl_ok "$h" opencode stop
  assert_str_contains "$LAST_OUT" "already stopped" "opencode stop idempotent"

  # A start failure surfaces the CLI error and a useful message.
  : > "$h/.test-opencode/fail-start"
  ctl_fail "$h" opencode start
  assert_str_contains "$LAST_ERR" "port 49374 already in use" "opencode start stderr"
  assert_str_contains "$LAST_ERR" "could not start OpenCode" "opencode start failure message"
  rm -f "$h/.test-opencode/fail-start"

  # Without `opencode service`, start detaches `opencode serve --service` and status/stop track its pid.
  : > "$h/.test-opencode/no-service"
  ctl_ok "$h" opencode start
  assert_str_contains "$LAST_OUT" "OpenCode server started (pid " "opencode fallback start"
  local i
  for i in {1..20}; do
    [[ -s "$h/.test-opencode/serve.log" ]] && break
    sleep 0.1
  done
  assert_contains "$h/.test-opencode/serve.log" "serve --service" "opencode fallback serve args"
  ctl_ok "$h" opencode status
  assert_str_contains "$LAST_OUT" "running (pid " "opencode fallback status"
  ctl_ok "$h" opencode stop
  assert_str_contains "$LAST_OUT" "OpenCode server stopped" "opencode fallback stop"
  ctl_fail "$h" opencode status
  assert_str_contains "$LAST_OUT" "stopped" "opencode fallback status after stop"

  # Invalid action prints usage.
  ctl_fail "$h" opencode bogus
  assert_str_contains "$LAST_ERR" "usage: omablade-ctl opencode [start|stop|status]" "opencode usage"

  # Missing CLI gives an actionable install/remote-server error.
  saved_path="$TEST_PATH"
  TEST_PATH="$NO_NODE_PATH"
  ctl_fail "$h" opencode status
  TEST_PATH="$saved_path"
  assert_str_contains "$LAST_ERR" "OpenCode CLI isn't installed" "opencode missing binary"

  echo "  ok"
}

# 18. Plugin bootstrap also installs safe Hyprland and Omarchy-menu integration without a manual command.
test_bootstrap_integration() {
  echo "== test 18: bootstrap auto-integrates Hyprland and Omarchy menu"
  new_case test18
  local h state hypr_sha menu_sha

  new_home bootstrap-integrate
  h=$CASE_HOME
  mkdir -p "$h/.config/hypr" "$h/.config/omarchy/extensions"
  : > "$h/.config/hypr/hyprland.lua"
  cat > "$h/.config/omarchy/stub-keybindings.txt" <<'EOF'
SUPER + SPACE                       → Omarchy menu
SUPER CTRL + C                      → Capture menu
SUPER CTRL + O                      → Toggle menu
SUPER CTRL + H                      → Hardware menu
SUPER CTRL + T                      → Theme menu
SUPER SHIFT CTRL + SPACE            → Theme menu
SUPER + ESCAPE                      → System menu
SUPER CTRL + V                      → Clipboard manager
SUPER CTRL + E                      → Emojis
EOF
  write_stateful_stub_binary "$CASE_REPO/.build/switchblade" "$CASE_DIR/integrate-runtime"

  ctl_ok "$h" --bootstrap
  assert_contains "$h/.config/hypr/omablade.lua" \
    'o.bind("ALT + SPACE", "Omablade launcher", hl.dsp.global("omablade:toggle"), { submap_universal = true })' "bootstrap bound Omablade"
  assert_contains "$h/.config/hypr/omablade.lua" \
    'hl.layer_rule({ match = { namespace = "^switchblade$" }, blur = true, ignore_alpha = 0.3 })' "bootstrap added layer blur"
  assert_contains "$h/.config/hypr/omablade.lua" \
    'o.rebind("SUPER + CTRL + C", "Capture menu (Omablade)",' "bootstrap rebound Capture"
  assert_contains "$h/.config/hypr/hyprland.lua" 'require("hypr.omablade")' \
    "bootstrap required hypr.omablade"
  assert_eq 0 "$(grep -c 'SUPER + CTRL + ALT + SPACE' "$h/.config/hypr/omablade.lua" || true)" \
    "bootstrap did not invent a menu chord"
  state="$h/.local/state/omablade/integration.state"
  assert_eq ok "$(receipt_field "$state" hyprland)" "hyprland integration status"
  assert_eq ok "$(receipt_field "$state" menu)" "menu integration status"
  assert_contains "$h/.config/omarchy/extensions/omarchy-menu.jsonc" \
    '"trigger.omablade"' "bootstrap added Omarchy menu entry"
  assert_contains "$h/.config/omarchy/extensions/omarchy-menu.jsonc" \
    '// omablade: begin' "managed Omarchy menu marker"
  "$REAL_NODE" - "$h/.config/omarchy/extensions/omarchy-menu.jsonc" <<'JS'
const fs = require("fs");
let s = fs.readFileSync(process.argv[2], "utf8");
s = s.replace(/\/\/[^\n]*/g, "").replace(/,(\s*[}\]])/g, "$1");
JSON.parse(s);
JS

  hypr_sha="$(sha256 "$h/.config/hypr/omablade.lua")"
  menu_sha="$(sha256 "$h/.config/omarchy/extensions/omarchy-menu.jsonc")"
  ctl_ok "$h" --bootstrap
  assert_eq "$hypr_sha" "$(sha256 "$h/.config/hypr/omablade.lua")" \
    "second bootstrap changed omablade.lua"
  assert_eq "$menu_sha" "$(sha256 "$h/.config/omarchy/extensions/omarchy-menu.jsonc")" \
    "second bootstrap changed Omarchy menu entry"

  # A custom keybinding conflict leaves Hyprland untouched but still installs the menu entry.
  new_home bootstrap-integrate-conflict
  h=$CASE_HOME
  mkdir -p "$h/.config/hypr" "$h/.config/omarchy/extensions"
  : > "$h/.config/hypr/hyprland.lua"
  cat > "$h/.config/omarchy/extensions/omarchy-menu.jsonc" <<'EOF'
{
  "trigger.personal": {"icon":"x","label":"Personal"}
}
EOF
  cat > "$h/.config/omarchy/stub-keybindings.txt" <<'EOF'
SUPER + SPACE                       → Omarchy menu
SUPER CTRL + C                      → My terminal        exec alacritty
SUPER CTRL + O                      → Toggle menu
SUPER CTRL + H                      → Hardware menu
SUPER CTRL + T                      → Theme menu
SUPER SHIFT CTRL + SPACE            → Theme menu
SUPER + ESCAPE                      → System menu
SUPER CTRL + V                      → Clipboard manager
SUPER CTRL + E                      → Emojis
EOF
  write_stateful_stub_binary "$CASE_REPO/.build/switchblade" "$CASE_DIR/integrate-conflict-runtime"
  ctl_ok "$h" --bootstrap
  [[ ! -e "$h/.config/hypr/omablade.lua" ]] || fail "conflict wrote omablade.lua during bootstrap"
  assert_eq 0 "$(grep -c 'hypr.omablade' "$h/.config/hypr/hyprland.lua" || true)" \
    "conflict added hypr require during bootstrap"
  state="$h/.local/state/omablade/integration.state"
  assert_eq conflict "$(receipt_field "$state" hyprland)" "hyprland conflict status"
  assert_eq ok "$(receipt_field "$state" menu)" "menu still integrated on hypr conflict"
  assert_contains "$h/.config/omarchy/extensions/omarchy-menu.jsonc" \
    '"trigger.personal"' "existing Omarchy menu entry preserved"
  assert_contains "$h/.config/omarchy/extensions/omarchy-menu.jsonc" \
    '"trigger.omablade"' "Omablade entry added alongside existing entry"
  echo "  ok"

  # A failed `omarchy menu keybindings --print` falls back to scanning ~/.config/hypr.
  new_home bootstrap-integrate-keybindings-fail
  h=$CASE_HOME
  mkdir -p "$h/.config/hypr" "$h/.config/omarchy/extensions"
  : > "$h/.config/hypr/hyprland.lua"
  : > "$h/.config/omarchy/stub-keybindings-fail"
  cat > "$h/.config/hypr/bindings.lua" <<'LUA'
o.bind("SUPER + CTRL + C", "My terminal", "alacritty")
LUA
  write_stateful_stub_binary "$CASE_REPO/.build/switchblade" "$CASE_DIR/integrate-kbfail-runtime"
  ctl_ok "$h" --bootstrap
  [[ ! -e "$h/.config/hypr/omablade.lua" ]] || fail "failed keybinding listing still wrote omablade.lua"
  assert_eq conflict "$(receipt_field "$h/.local/state/omablade/integration.state" hyprland)" \
    "failed keybinding listing fell back to grep and found conflict"

  # A read-only hyprland.lua cannot be reported as a successful integration.
  new_home bootstrap-integrate-readonly
  h=$CASE_HOME
  mkdir -p "$h/.config/hypr" "$h/.config/omarchy/extensions"
  : > "$h/.config/hypr/hyprland.lua"
  chmod 0444 "$h/.config/hypr/hyprland.lua"
  cat > "$h/.config/omarchy/stub-keybindings.txt" <<'EOF'
SUPER + SPACE                       → Omarchy menu
SUPER CTRL + C                      → Capture menu
SUPER CTRL + O                      → Toggle menu
SUPER CTRL + H                      → Hardware menu
SUPER CTRL + T                      → Theme menu
SUPER SHIFT CTRL + SPACE            → Theme menu
SUPER + ESCAPE                      → System menu
SUPER CTRL + V                      → Clipboard manager
SUPER CTRL + E                      → Emojis
EOF
  write_stateful_stub_binary "$CASE_REPO/.build/switchblade" "$CASE_DIR/integrate-ro-runtime"
  ctl_ok "$h" --bootstrap
  assert_eq error "$(receipt_field "$h/.local/state/omablade/integration.state" hyprland)" \
    "read-only hyprland.lua recorded as error, not ok"
  chmod 0644 "$h/.config/hypr/hyprland.lua"

  # Malformed JSONC is left byte-for-byte untouched and recorded as conflict.
  new_home bootstrap-integrate-malformed-menu
  h=$CASE_HOME
  mkdir -p "$h/.config/hypr" "$h/.config/omarchy/extensions"
  : > "$h/.config/hypr/hyprland.lua"
  write_stateful_stub_binary "$CASE_REPO/.build/switchblade" "$CASE_DIR/integrate-bad-menu-runtime"
  ctl_ok "$h" --bootstrap
  printf '%s\n' '{"trigger.personal": {bad}}' > "$h/.config/omarchy/extensions/omarchy-menu.jsonc"
  local bad_menu_before bad_menu_after
  bad_menu_before="$(sha256 "$h/.config/omarchy/extensions/omarchy-menu.jsonc")"
  ctl_ok "$h" --bootstrap
  bad_menu_after="$(sha256 "$h/.config/omarchy/extensions/omarchy-menu.jsonc")"
  assert_eq "$bad_menu_before" "$bad_menu_after" "malformed Omarchy menu file was modified"
  assert_eq conflict "$(receipt_field "$h/.local/state/omablade/integration.state" menu)" \
    "malformed Omarchy menu recorded as conflict"

  # Existing managed omablade.lua without the Omarchy rebinds is reported partial.
  new_home bootstrap-integrate-partial
  h=$CASE_HOME
  mkdir -p "$h/.config/hypr" "$h/.config/omarchy/extensions"
  printf '%s\n' 'require("hypr.omablade")' > "$h/.config/hypr/hyprland.lua"
  cat > "$h/.config/hypr/omablade.lua" <<'LUA'
o.bind("ALT + SPACE", "Omablade", "'/home/bteixiera/.local/bin/omablade' --toggle")
LUA
  local partial_before partial_after
  partial_before="$(sha256 "$h/.config/hypr/omablade.lua")"
  write_stateful_stub_binary "$CASE_REPO/.build/switchblade" "$CASE_DIR/integrate-partial-runtime"
  ctl_ok "$h" --bootstrap
  partial_after="$(sha256 "$h/.config/hypr/omablade.lua")"
  assert_eq "$partial_before" "$partial_after" "existing omablade.lua was modified"
  assert_eq partial "$(receipt_field "$h/.local/state/omablade/integration.state" hyprland)" \
    "existing omablade.lua without Omarchy rebinds recorded as partial"

  # Uninstall removes the managed menu entry and integration state.
  new_home bootstrap-integrate-uninstall
  h=$CASE_HOME
  mkdir -p "$h/.config/hypr" "$h/.config/omarchy/extensions"
  : > "$h/.config/hypr/hyprland.lua"
  cat > "$h/.config/omarchy/extensions/omarchy-menu.jsonc" <<'EOF'
{
  "trigger.personal": {"icon":"x","label":"Personal"}
}
EOF
  write_stateful_stub_binary "$CASE_REPO/.build/switchblade" "$CASE_DIR/integrate-uninstall-runtime"
  ctl_ok "$h" --bootstrap
  assert_contains "$h/.config/omarchy/extensions/omarchy-menu.jsonc" '"trigger.omablade"' \
    "uninstall fixture has Omablade entry"
  ctl_ok "$h" uninstall --yes
  if grep -q '// omablade: begin' "$h/.config/omarchy/extensions/omarchy-menu.jsonc"; then
    fail "uninstall left the managed Omarchy menu block"
  fi
  assert_contains "$h/.config/omarchy/extensions/omarchy-menu.jsonc" '"trigger.personal"' \
    "uninstall preserved personal menu entry"
  [[ ! -e "$h/.local/state/omablade/integration.state" ]] \
    || fail "uninstall left integration.state behind"
  echo "  ok"
}

test_inline_terminal() {
  local h dir i id sdir
  new_case inline-terminal
  new_home term-live
  h=$CASE_HOME
  dir="$h/.local/state/omablade/terminal"

  ctl_ok "$h" terminal status
  assert_eq "stopped" "$LAST_OUT" "terminal status starts stopped"

  ctl_ok "$h" terminal start --cols 80 --rows 12 -- 'echo ready; read -r name; printf "got:%s\n" "$name"'
  for i in $(seq 1 30); do
    [[ -s $dir/current && -f $dir/out ]] && grep -qF 'ready' "$dir/out" && break
    sleep 0.1
  done
  assert_contains "$dir/out" "ready" "terminal printed its first prompt"
  ctl_ok "$h" terminal input $'Ada\n'
  for i in $(seq 1 30); do
    [[ -f $dir/out ]] && grep -qF 'got:Ada' "$dir/out" && break
    sleep 0.1
  done
  assert_contains "$dir/out" "got:Ada" "terminal received input"
  for i in $(seq 1 30); do
    [[ -f $dir/status ]] && break
    sleep 0.1
  done
  ctl_ok "$h" terminal status
  assert_eq "exited 0" "$LAST_OUT" "terminal status reports exit code"
  ctl_ok "$h" terminal stop
  [[ ! -e $dir ]] || fail "terminal stop left session directory behind"

  new_home term-stop
  h=$CASE_HOME
  dir="$h/.local/state/omablade/terminal"
  ctl_ok "$h" terminal start --cols 80 --rows 12 -- 'echo live; sleep 30'
  for i in $(seq 1 30); do
    [[ -s $dir/current && -f $dir/out ]] && grep -qF 'live' "$dir/out" && break
    sleep 0.1
  done
  assert_contains "$dir/out" "live" "terminal printed before being stopped"
  id="$(tr -d '[:space:]' < "$dir/current")"
  sdir="$dir/sessions/$id"
  ctl_ok "$h" terminal stop
  [[ ! -e $dir ]] || fail "terminal stop left session directory behind"
  [[ ! -e $sdir ]] || fail "terminal stop left the session directory behind"
  ctl_ok "$h" terminal status
  assert_eq "stopped" "$LAST_OUT" "terminal status reports stopped after stop"
  echo "  ok"
}

test_inline_terminal_migration() {
  local h dir i id sdir shell_log tmux_name
  new_case inline-terminal-migration
  new_home term-migrate
  h=$CASE_HOME
  dir="$h/.local/state/omablade/terminal"

  ctl_ok "$h" terminal start --cols 60 --rows 10 -- 'echo migrated-history; sleep 30'
  for i in $(seq 1 30); do
    [[ -s $dir/current && -f $dir/out ]] && grep -qF 'migrated-history' "$dir/out" && break
    sleep 0.1
  done
  assert_contains "$dir/out" "migrated-history" "terminal produced migration history"
  id="$(tr -d '[:space:]' < "$dir/current")"
  sdir="$dir/sessions/$id"

  ctl_ok "$h" terminal open
  [[ ! -e $dir/current && ! -L $dir/out ]] || fail "terminal open did not detach the inline session"
  [[ -d $sdir ]] || fail "terminal open removed the tmux session directory"
  for i in $(seq 1 30); do
    [[ -f $h/terminal-launch.log ]] && break
    sleep 0.1
  done
  assert_contains "$h/terminal-launch.log" "attach-view" "terminal open launched the terminal helper"
  assert_contains "$h/terminal-launch.log" "$sdir" "terminal open passed the session directory"
  ctl_ok "$h" terminal status
  assert_eq "stopped" "$LAST_OUT" "detached session is no longer the inline session"
  if command -v tmux >/dev/null 2>&1 && [[ -r $sdir/tmux-name ]]; then
    tmux_name="$(tr -d '[:space:]' < "$sdir/tmux-name" 2>/dev/null || true)"
    [[ -n $tmux_name ]] && tmux -L "$tmux_name" kill-server 2>/dev/null || true
  fi
  rm -rf "$sdir"

  # Replaying a finished session prints its full scrollback before starting a shell.
  new_home term-replay
  h=$CASE_HOME
  dir="$h/.local/state/omablade/terminal"
  mkdir -p "$CASE_DIR/shell"
  printf '#!/bin/sh\necho SHELL-READY\n' > "$CASE_DIR/shell/fake"
  chmod +x "$CASE_DIR/shell/fake"
  ctl_ok "$h" terminal start --cols 40 --rows 6 -- 'echo history-one; echo history-two; sleep 0.2'
  for i in $(seq 1 30); do
    id="$(tr -d '[:space:]' < "$dir/current" 2>/dev/null || true)"
    [[ -n $id && -f "$dir/sessions/$id/status" ]] && break
    sleep 0.1
  done
  sdir="$dir/sessions/$id"
  shell_log="$CASE_DIR/attach-view.out"
  if ! env HOME="$h" XDG_STATE_HOME="$h/.local/state" SHELL="$CASE_DIR/shell/fake" \
      "$CASE_REPO/bin/omablade-ctl" terminal attach-view "$sdir" > "$shell_log" 2>&1; then
    cat "$shell_log" >&2
    fail "attach-view failed"
  fi
  assert_contains "$shell_log" "history-one" "attach-view replayed scrollback"
  assert_contains "$shell_log" "history-two" "attach-view replayed the full scrollback"
  assert_contains "$shell_log" "SHELL-READY" "attach-view opened a shell after replay"
  [[ ! -e $sdir ]] || fail "attach-view left the session directory behind"
  ctl_ok "$h" terminal stop
  echo "  ok"
}

test_inline_terminal
test_inline_terminal_migration
test_fresh_install
test_preexisting_foreign
test_modified_refusal
test_upgrade
test_install_omarchy_defaults
test_uninstall
test_uninstall_no_receipt
test_sync_js
test_run_action_detach
test_development_icons
test_binary_ownership
test_symlinks
test_node_missing_fallback
test_prebuilt_install
test_auto_update
test_menu_sync_status_doctor
test_setup_hyprland
test_bootstrap
test_bootstrap_lock
test_bootstrap_safety
test_bootstrap_integration
test_opencode_cli

echo "All omablade-ctl ownership tests passed."
