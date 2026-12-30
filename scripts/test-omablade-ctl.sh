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
exit 0
SH
cat > "$STUB_BIN/omarchy-shell" <<'SH'
#!/usr/bin/env bash
exit 0
SH
cat > "$STUB_BIN/hyprctl" <<'SH'
#!/usr/bin/env bash
exit 0
SH
chmod 0755 "$STUB_BIN"/*
STUB_PATH="$STUB_BIN:$BASE_PATH"

write_stub_binary() {
  local path=$1 version=${2:-v1}
  mkdir -p "${path%/*}"
  cat > "$path" <<'STUB'
#!/usr/bin/env bash
if [[ -n ${OMABLADE_STUB_MARKER:-} ]]; then
  printf '%s\n' "$*" >> "$OMABLADE_STUB_MARKER"
fi
if [[ ${1:-} == ctl && ${2:-} == status ]]; then
  printf '{"running":true}\n'
  exit 0
fi
exit 0
STUB
  printf '# stub %s\n' "$version" >> "$path"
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
LAST_OUT=""
LAST_ERR=""

new_case() {
  local name=$1
  CASE_DIR="$TMP_ROOT/$name"
  mkdir -p "$CASE_DIR"
  CASE_REPO="$CASE_DIR/repo"
  make_fake_repo "$CASE_REPO"
  CASE_OMARCHY="$CASE_DIR/omarchy"
  make_omarchy "$CASE_OMARCHY" "About"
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
    PATH="$STUB_PATH" \
    OMARCHY_PATH="$CASE_OMARCHY" \
    REAL_NODE_BIN="$REAL_NODE" \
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
  ctl_ok "$h" uninstall --yes
  [[ ! -e $ext ]] || fail "empty ext_dir not removed"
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

test_fresh_install
test_preexisting_foreign
test_modified_refusal
test_upgrade
test_uninstall
test_uninstall_no_receipt
test_sync_js
test_binary_ownership
test_symlinks

echo "All omablade-ctl ownership tests passed."
