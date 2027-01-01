#!/usr/bin/env node
// Live Omarchy menu -> Switchblade extension manifest sync.
// Mirrors Omarchy's own shell menu (MenuModel.js + Menu.qml providers):
// evaluates every when/checked/disabled guard in one batch, expands providers,
// and writes ~/.config/switchblade/extensions/omarchy/switchblade.toml atomically.
'use strict';

const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const cp = require('child_process');

const HOME = process.env.HOME || '';
const OMARCHY = process.env.OMARCHY_PATH || '/usr/share/omarchy';
const MODEL = path.join(OMARCHY, 'shell/plugins/menu/MenuModel.js');
const DEFAULT_MENU = path.join(OMARCHY, 'default/omarchy/omarchy-menu.jsonc');
const USER_MENU = path.join(HOME, '.config/omarchy/extensions/omarchy-menu.jsonc');
const OUTDIR = __dirname;
const MANIFEST = path.join(OUTDIR, 'switchblade.toml');
const HELPER = path.join(OUTDIR, 'run-action');
const OMARCHY_BIN = '/usr/sbin/omarchy';
const STATE_DIR = path.join(process.env.XDG_STATE_HOME || (HOME + '/.local/state'), 'omablade');
const RECEIPT_PATH = path.join(STATE_DIR, 'extensions.state');
const STATUS_PATH = path.join(STATE_DIR, 'menu-sync.status');
const LOCK_DIR = path.join(STATE_DIR, 'extensions.lock');
const RECEIPT_VERSION = '1';
const STATUS_VERSION = '1';
const SYNC_SOURCES = ['manual', 'watch', 'run-action', 'install', 'fallback'];
const MAX_STATUS_MESSAGE = 500;
const LOCK_RETRY_MS = 100;
const LOCK_TIMEOUT_MS = 5000;
const LOCK_STALE_MS = 30000;
// Switchblade's Linux extension loader rejects manifests above 256 KiB.
const MAX_MANIFEST_BYTES = 240 * 1024;
const MANIFEST_ICON = '\ue900';

function readText(p) {
  try { return fs.readFileSync(p, 'utf8'); } catch (e) { return null; }
}

function shellQuote(s) {
  return "'" + String(s == null ? '' : s).replace(/'/g, "'\\''") + "'";
}

// Provider scripts copied verbatim from Omarchy's shell/plugins/menu/Menu.qml.
const PROVIDERS = {
  fonts: {
    script: "current=$(omarchy-font-current 2>/dev/null); omarchy-font-list 2>/dev/null | while read -r f; do [[ -z $f ]] && continue; printf '%s\\t%s\\t%s\\n' \"$f\" \"$f\" \"$current\"; done",
    icon: '\ue659',
    actionFor: (value) => 'omarchy-font-set ' + shellQuote(value),
  },
  'power-profiles': {
    script: "current=$(powerprofilesctl get 2>/dev/null); omarchy-powerprofiles-list 2>/dev/null | while read -r p; do [[ -z $p ]] && continue; printf '%s\\t%s\\t%s\\n' \"$p\" \"$p\" \"$current\"; done",
    icon: '\uf040b',
    labelFor: (value) => ({ 'power-saver': 'Power Saver', balanced: 'Balanced', performance: 'Performance' }[value] || value),
    actionFor: (value) => 'omarchy-powerprofiles-set autodetect ' + shellQuote(value),
  },
  kernels: {
    script: "current=$(omarchy-kernel get 2>/dev/null); omarchy-kernel list 2>/dev/null | while read -r k; do [[ -z $k ]] && continue; printf '%s\\t%s\\t%s\\n' \"$k\" \"$k\" \"$current\"; done",
    icon: '\uf17c',
    actionFor: (value) => 'omarchy-kernel set ' + shellQuote(value),
  },
  snapshots: {
    script: "[[ $(omarchy-boot-backend) == systemd-boot ]] || exit 0; omarchy-snapshot list 2>/dev/null | while IFS=$'\\t' read -r n title; do [[ -z $n ]] && continue; printf '%s\\t%s\\t\\n' \"$title\" \"$n\"; done",
    icon: '\uf006f',
    actionFor: (value) => 'omarchy-launch-floating-terminal-with-presentation omarchy-snapshot boot ' + shellQuote(value),
  },
  languages: {
    script: "current=$(omarchy-language 2>/dev/null); omarchy-language list 2>/dev/null | while IFS=$'\\t' read -r name code english; do [[ -z $code ]] && continue; printf '%s\\t%s\\t%s\\t%s\\n' \"$name\" \"$code\" \"$current\" \"$english\"; done",
    icon: '\uf1ab',
    actionFor: (value) => 'omarchy-language ' + shellQuote(value),
  },
};

function runBash(script, timeout) {
  const r = cp.spawnSync('bash', ['-lc', script], { encoding: 'utf8', timeout: timeout || 5000, maxBuffer: 8 * 1024 * 1024 });
  return { status: r.status, stdout: r.stdout || '', stderr: r.stderr || '', error: r.error };
}

function slugify(v) {
  return String(v || '').toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '') || 'item';
}

function tokens(s) {
  return String(s || '').toLowerCase().replace(/[._/-]+/g, ' ').split(/[^a-z0-9]+/).filter((w) => w.length >= 2);
}

function tomlStr(s) {
  let out = '';
  for (const ch of String(s == null ? '' : s)) {
    const code = ch.codePointAt(0);
    if (ch === '\\') out += '\\\\';
    else if (ch === '"') out += '\\"';
    else if (ch === '\n') out += '\\n';
    else if (ch === '\r') out += '\\r';
    else if (ch === '\t') out += '\\t';
    else if (code < 0x20) out += '\\u' + code.toString(16).padStart(4, '0');
    else out += ch;
  }
  return '"' + out + '"';
}

function parseGuards(stdout) {
  const when = {}, checked = {}, disabled = {};
  for (const raw of stdout.split('\n')) {
    const m = /^([A-Za-z0-9._-]+):([wcd]):([01])$/.exec(raw.trim());
    if (!m) continue;
    const val = m[3] === '1';
    if (m[2] === 'w') when[m[1]] = val;
    else if (m[2] === 'c') checked[m[1]] = val;
    else disabled[m[1]] = val;
  }
  return { when, checked, disabled };
}

function providerRows(menuId, providerName, output) {
  const spec = PROVIDERS[providerName];
  if (!spec) return [];
  const rows = [];
  const taken = {};
  for (const rawLine of String(output || '').split('\n')) {
    const line = rawLine.replace(/\r$/, '').trim();
    if (!line) continue;
    const parts = line.split('\t');
    const rawLabel = parts[0] || '';
    let label = rawLabel;
    let description = '';
    if (providerName === 'snapshots') {
      const m = /^(Snapshot [0-9]+) \((.+)\)$/.exec(rawLabel);
      if (m) {
        label = m[1];
        const sep = m[2].lastIndexOf(' · ');
        description = sep < 0 ? m[2] : m[2].slice(sep + 3) + ' · ' + m[2].slice(0, sep);
      }
    }
    label = spec.labelFor ? spec.labelFor(label) : label;
    const value = parts[1] || parts[0] || '';
    const current = parts[2] || '';
    if (!label) continue;
    let rowId = menuId + '.' + slugify(value);
    while (taken[rowId]) rowId += '-';
    taken[rowId] = true;
    rows.push({
      id: rowId,
      parent: menuId,
      kind: 'action',
      fromProvider: true,
      icon: value === current ? '✓' : (spec.icon || ''),
      label,
      title: '',
      target: '',
      description,
      action: spec.actionFor(value),
      provider: '',
      aliases: [],
      searchTerms: (parts[3] ? [parts[3]] : []).concat(label !== rawLabel ? [rawLabel] : []),
      when: '',
      checked: '',
      disabled: '',
      current: value === current,
    });
  }
  return rows;
}

// Use Omarchy's own menu glyph when present; fall back to Switchblade's catalog.
 function iconFor(id, entry) {
   const menuIcon = entry && typeof entry.icon === 'string' ? entry.icon.trim() : '';
   if (menuIcon) {
     const scalars = Array.from(menuIcon);
     if (scalars.length === 1) return menuIcon;
     if (scalars.every((ch) => {
       const cp = ch.codePointAt(0);
       return cp >= 0x1f1e6 && cp <= 0x1f1ff;
     })) return '\uf024';
   }
  const s = String(id || '');
  if (s === 'install') return 'plus.circle';
  if (s === 'remove') return 'trash';
  if (s === 'update') return 'arrow.2.squarepath';
  if (s === 'system') return 'gearshape';
  if (s === 'trigger') return 'play.circle.fill';
  if (s === 'setup') return 'slider.horizontal.3';
  if (s === 'appearance') return 'slider.horizontal.3';
  const dev = /^install\.development\.(.+)$/.exec(s);
  if (dev) {
    const leaf = dev[1].split('.').pop();
    const icons = {
      rails: 'star',
      'docker-dbs': 'server.rack',
      javascript: 'chevron.left.forwardslash.chevron.right',
      node: 'command',
      bun: 'bolt.fill',
      deno: 'globe',
      go: 'arrow.up.right',
      php: 'globe',
      laravel: 'square.grid.2x2',
      symfony: 'link',
      python: 'terminal',
      elixir: 'bolt.fill',
      phoenix: 'star',
      zig: 'cpu',
      rust: 'gearshape',
      java: 'book',
      dotnet: 'square.grid.2x2',
      ocaml: 'command',
      clojure: 'link',
      scala: 'waveform',
    };
    return icons[leaf] || 'chevron.left.forwardslash.chevron.right';
  }
  if (/^install\./.test(s)) return 'plus.circle';
  if (/^remove\./.test(s)) return 'trash';
  if (/^update\./.test(s)) return 'arrow.2.squarepath';
  if (/^system\.(suspend|hibernate|firmware|reboot|shutdown|logout|lock)/.test(s)) return 'lock.fill';
  if (/^system\./.test(s)) return 'gearshape';
  if (/^setup\./.test(s)) return 'slider.horizontal.3';
  if (/^trigger\.capture/.test(s)) return 'eye';
  if (/^trigger\.audio/.test(s)) return 'speaker.wave.2.fill';
  if (/^trigger\.hardware|^trigger\.device/.test(s)) return 'cpu';
  if (/^trigger\.toggle/.test(s)) return 'checkmark.circle';
  if (/^trigger\./.test(s)) return 'play.circle.fill';
  if (/appearance\.background/.test(s)) return 'folder';
  if (/appearance\.(theme|font|icons|branding)/.test(s)) return 'textformat';
  if (/appearance\.(top-bar|dock|windows|animations)/.test(s)) return 'macwindow';
  if (/^appearance(\.|$)/.test(s)) return 'slider.horizontal.3';
  if (/network|wifi|dns|browser|web/.test(s)) return 'globe';
  if (/bluetooth|printer|keyboard|touchpad|mouse/.test(s)) return 'cpu';
  if (/audio|sound|music|media/.test(s)) return 'speaker.wave.2.fill';
  if (/calendar|schedule|reminder/.test(s)) return 'calendar';
  if (/chat|message|mail/.test(s)) return 'bubble.left';
  if (/agent|ai|opencode/.test(s)) return 'command';
  if (/snapshot|backup|restore/.test(s)) return 'clock';
  if (/powermode|power|battery/.test(s)) return 'cpu';
  if (/about|info|help|learn|community/.test(s)) return 'book';
  if (/apps|applications/.test(s)) return 'square.grid.2x2';
  return 'folder';
}

function visibleInTree(M, items, itemOrder, guards, id) {
  let cur = id;
  const seen = new Set();
  while (cur && cur !== 'root' && items[cur] && !seen.has(cur)) {
    seen.add(cur);
    if (!M.isVisible(items, itemOrder, guards.when, items[cur])) return false;
    cur = items[cur].parent;
  }
  return true;
}

function buildManifest(M, merged, guards, providerOutputs) {
  let { items, itemOrder } = merged;
  // Expand providers (apps rows are native in Switchblade; skip the dock-apps provider).
  for (const id of itemOrder.slice()) {
    const entry = items[id];
    if (!entry || !entry.provider || entry.provider === 'apps') continue;
    if (!M.isVisible(items, itemOrder, guards.when, entry)) continue;
    const out = providerOutputs[id];
    if (out == null) continue;
    const rows = providerRows(id, entry.provider, out);
    const swapped = M.swapProviderRows(items, itemOrder, id, rows);
    items = swapped.items;
    itemOrder = swapped.itemOrder;
  }

  // Stable command names for every emitted menu/list entry, so children can name their parent.
  const nameById = {};
  const usedNames = new Set();
  for (const id of itemOrder) {
    if (id === 'root') continue;
    const entry = items[id];
    if (!entry) continue;
    let name = slugify(id);
    while (usedNames.has(name)) name += '-x';
    usedNames.add(name);
    nameById[id] = name;
  }

  const cmds = [];
  for (const id of itemOrder) {
    if (id === 'root') continue;
    const entry = items[id];
    if (!entry || !nameById[id]) continue;
    if (!visibleInTree(M, items, itemOrder, guards, id)) continue;
    const parentId = entry.parent && entry.parent !== 'root' ? entry.parent : '';
    if (parentId && !nameById[parentId]) continue;

    const disabled = M.isDisabled(guards.disabled, entry);
    let title = M.labelFor(entry, guards.checked, guards.disabled);
    if (entry.current && !title.endsWith(' ✓')) title += ' ✓';

    const crumbs = M.parentPathFor(items, id);
    const subtitle = crumbs || 'Omarchy';
    const isMenu = entry.kind === 'menu';

    let argv = null;
    if (!isMenu) {
      if (disabled) argv = [HELPER, '--already', entry.label];
      else if (entry.action) argv = [HELPER, entry.action];
      else argv = [OMARCHY_BIN, 'menu', 'summon', entry.kind === 'link' ? entry.target : id];
    }

    const kw = [];
    for (const a of (entry.aliases || []).concat(entry.searchTerms || [])) kw.push(...tokens(a));
    kw.push(...tokens(entry.description));
    kw.push(...tokens(crumbs));
    kw.push(...tokens(entry.label));
    kw.push(...tokens(id));
    const keywords = Array.from(new Set(kw.filter((w) => w && w.length >= 2 && w !== '✓'))).slice(0, 24);

    cmds.push({
      name: nameById[id],
      title,
      subtitle,
      keywords,
      argv,
      menu: isMenu,
      parent: parentId ? nameById[parentId] : '',
      icon: iconFor(id, entry),
    });
  }

  // Drop menus left with no children (for example an empty provider listing).
  let changed = true;
  while (changed) {
    changed = false;
    const childCount = {};
    for (const c of cmds) if (c.parent) childCount[c.parent] = (childCount[c.parent] || 0) + 1;
    for (let i = cmds.length - 1; i >= 0; i--) {
      if (cmds[i].menu && !(childCount[cmds[i].name] > 0)) {
        cmds.splice(i, 1);
        changed = true;
      }
    }
  }
  return cmds;
}

function sha256Hex(data) {
  return crypto.createHash('sha256').update(data).digest('hex');
}

function sha256File(file) {
  try { return sha256Hex(fs.readFileSync(file)); } catch (e) { return null; }
}

function syncSource() {
  const raw = String(process.env.OMABLADE_SYNC_SOURCE || '').trim();
  return SYNC_SOURCES.indexOf(raw) >= 0 ? raw : 'manual';
}

function sanitizeLine(value) {
  return String(value == null ? '' : value)
    .replace(/[\x00-\x1f\x7f]+/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

function sanitizeMessage(message) {
  return sanitizeLine(message).slice(0, MAX_STATUS_MESSAGE);
}

function inspectManifest(manifestPath) {
  try {
    const st = fs.lstatSync(manifestPath);
    if (st.isSymbolicLink() || !st.isFile()) return { sha: '', bytes: 0 };
    const data = fs.readFileSync(manifestPath);
    return { sha: sha256Hex(data), bytes: data.length };
  } catch (e) {
    return { sha: '', bytes: 0 };
  }
}

function writeSyncStatus(opts) {
  const fields = opts || {};
  const status = fields.status === 'ok' ? 'ok' : 'error';
  const source = SYNC_SOURCES.indexOf(fields.source) >= 0 ? fields.source : syncSource();
  const manifestPath = path.resolve(fields.manifest || MANIFEST);
  let sha = '';
  let bytes = 0;
  if (fields.sha256 != null || fields.bytes != null) {
    sha = typeof fields.sha256 === 'string' ? fields.sha256 : '';
    bytes = Number.isFinite(fields.bytes) && fields.bytes >= 0 ? Math.floor(fields.bytes) : 0;
  } else {
    const info = inspectManifest(manifestPath);
    sha = info.sha;
    bytes = info.bytes;
  }
  const trimmed = fields.trimmed === true || fields.trimmed === 1 || fields.trimmed === '1';
  const lines = [
    'version=' + STATUS_VERSION,
    'status=' + status,
    'source=' + source,
    'updated_at=' + Math.floor(Date.now() / 1000),
    'manifest=' + sanitizeLine(manifestPath),
    'manifest_sha256=' + (/^[0-9a-f]{64}$/.test(sha) ? sha : ''),
    'manifest_bytes=' + bytes,
    'trimmed=' + (trimmed ? '1' : '0'),
    'message=' + sanitizeMessage(fields.message),
  ];
  ensureStateDir();
  atomicWrite(STATUS_PATH, lines.join('\n') + '\n', 0o600);
}

function safeWriteStatus(opts) {
  try {
    writeSyncStatus(opts);
  } catch (e) {
    process.stderr.write('omarchy-sync: could not write ' + STATUS_PATH + ': ' + e.message + '\n');
  }
}

function preflightReceipt(extDir) {
  const requestedDir = extDir || OUTDIR;
  const dir = canonicalExtensionDir(requestedDir);
  const manifestPath = path.join(dir || path.resolve(requestedDir), 'switchblade.toml');
  if (!dir) {
    const err = new Error('extension directory ' + requestedDir + ' is missing, a symlink, or not a directory');
    err.receiptRefusal = true;
    err.manifestPath = manifestPath;
    return { ok: false, error: err, manifestPath };
  }
  const receipt = readReceipt(dir);
  if (!receipt.ok) {
    const err = new Error('extension receipt ' + RECEIPT_PATH + ' is ' + receipt.reason + '; refusing to write ' + manifestPath);
    err.receiptRefusal = true;
    err.manifestPath = manifestPath;
    return { ok: false, error: err, manifestPath };
  }
  return { ok: true, dir, manifestPath, receipt };
}

function parseReceipt(text) {
  const lines = String(text).split('\n');
  const entries = {};
  let malformed = false;
  for (const line of lines) {
    if (line === '') continue;
    const eq = line.indexOf('=');
    if (eq <= 0) { malformed = true; continue; }
    entries[line.slice(0, eq)] = line.slice(eq + 1);
  }
  return { lines, entries, malformed };
}

function readReceipt(extDir) {
  let st;
  try {
    st = fs.lstatSync(RECEIPT_PATH);
  } catch (e) {
    return { ok: false, reason: e.code === 'ENOENT' ? 'missing' : 'unreadable (' + e.message + ')' };
  }
  if (st.isSymbolicLink() || !st.isFile()) return { ok: false, reason: 'not a regular file' };
  let text;
  try {
    text = fs.readFileSync(RECEIPT_PATH, 'utf8');
  } catch (e) {
    return { ok: false, reason: 'unreadable (' + e.message + ')' };
  }
  const parsed = parseReceipt(text);
  if (parsed.malformed) return { ok: false, reason: 'malformed' };
  if (parsed.entries.version !== RECEIPT_VERSION) return { ok: false, reason: 'missing or unsupported version' };
  const expectedDir = canonicalExtensionDir(extDir);
  if (!expectedDir) return { ok: false, reason: 'extension directory ' + (extDir || OUTDIR) + ' is missing, a symlink, or not a directory' };
  if (parsed.entries.directory !== expectedDir) return { ok: false, reason: 'directory does not match ' + expectedDir };
  return { ok: true, path: RECEIPT_PATH, text, lines: parsed.lines, entries: parsed.entries };
}

function receiptWithManifestHash(receipt, hash) {
  const out = [];
  let replaced = false;
  for (const line of receipt.lines) {
    if (line.startsWith('switchblade.toml=')) {
      if (!replaced) {
        out.push('switchblade.toml=' + hash);
        replaced = true;
      }
      continue;
    }
    out.push(line);
  }
  if (!replaced) {
    if (out.length && out[out.length - 1] === '') out.splice(out.length - 1, 0, 'switchblade.toml=' + hash);
    else out.push('switchblade.toml=' + hash, '');
  }
  let text = out.join('\n');
  if (!text.endsWith('\n')) text += '\n';
  return text;
}

function ensureStateDir() {
  fs.mkdirSync(STATE_DIR, { recursive: true, mode: 0o700 });
  fs.chmodSync(STATE_DIR, 0o700);
}

function atomicWrite(targetPath, text, mode) {
  const dir = path.dirname(targetPath);
  const tmpDir = fs.mkdtempSync(path.join(dir, '.sync-'));
  const tmp = path.join(tmpDir, path.basename(targetPath));
  try {
    const fileMode = mode == null ? 0o600 : mode;
    fs.writeFileSync(tmp, text, { mode: fileMode });
    fs.chmodSync(tmp, fileMode);
    fs.renameSync(tmp, targetPath);
  } finally {
    try { fs.rmSync(tmpDir, { recursive: true, force: true }); } catch (e) {}
  }
}

function writeReceipt(text) {
  ensureStateDir();
  atomicWrite(RECEIPT_PATH, text, 0o600);
}

function sleepSync(ms) {
  Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms);
}

function removeStaleLock() {
  let st;
  try {
    st = fs.lstatSync(LOCK_DIR);
  } catch (e) {
    if (e.code === 'ENOENT') return false;
    throw e;
  }
  if (st.isSymbolicLink() || !st.isDirectory()) return false;
  if (Date.now() - st.mtimeMs <= LOCK_STALE_MS) return false;
  try {
    fs.rmdirSync(LOCK_DIR);
  } catch (e) {
    if (e.code !== 'ENOENT' && e.code !== 'ENOTEMPTY') throw e;
    return false;
  }
  return true;
}

function acquireLock() {
  ensureStateDir();
  const started = Date.now();
  for (;;) {
    try {
      fs.mkdirSync(LOCK_DIR);
      return;
    } catch (e) {
      if (e.code !== 'EEXIST') throw e;
    }
    if (removeStaleLock()) continue;
    if (Date.now() - started >= LOCK_TIMEOUT_MS) throw new Error('timed out waiting for ' + LOCK_DIR);
    sleepSync(LOCK_RETRY_MS);
  }
}

function releaseLock() {
  try {
    fs.rmdirSync(LOCK_DIR);
  } catch (e) {
    if (e.code !== 'ENOENT') throw e;
  }
}

function canonicalExtensionDir(dir) {
  const target = dir || OUTDIR;
  try {
    const st = fs.lstatSync(target);
    if (st.isSymbolicLink() || !st.isDirectory()) return null;
    return fs.realpathSync(target);
  } catch (e) {
    return null;
  }
}

function syncManifest(text, extDir, statusOpts) {
  const opts = statusOpts || {};
  const requestedDir = extDir || OUTDIR;
  const preflight = preflightReceipt(requestedDir);
  if (!preflight.ok) throw preflight.error;
  const dir = preflight.dir;
  const manifestPath = preflight.manifestPath;
  const bytes = Buffer.byteLength(text, 'utf8');
  const newHash = sha256Hex(Buffer.from(text, 'utf8'));
  let lockHeld = false;
  try {
    acquireLock();
    lockHeld = true;
    const receipt = readReceipt(dir);
    if (!receipt.ok) {
      const err = new Error('extension receipt ' + RECEIPT_PATH + ' is ' + receipt.reason + '; refusing to write ' + manifestPath);
      err.receiptRefusal = true;
      throw err;
    }
    let st = null;
    try {
      st = fs.lstatSync(manifestPath);
    } catch (e) {
      if (e.code !== 'ENOENT') throw new Error('cannot inspect ' + manifestPath + ': ' + e.message);
    }
    let currentText = null;
    if (st) {
      if (st.isSymbolicLink() || !st.isFile()) {
        throw new Error(manifestPath + ' is not a regular file; refusing to overwrite');
      }
      try {
        currentText = fs.readFileSync(manifestPath, 'utf8');
      } catch (e) {
        throw new Error('cannot read ' + manifestPath + ': ' + e.message);
      }
      const recordedHash = receipt.entries['switchblade.toml'];
      if (!recordedHash) {
        throw new Error('extension receipt does not record switchblade.toml; refusing to overwrite an existing manifest');
      }
      const currentHash = sha256Hex(Buffer.from(currentText, 'utf8'));
      if (recordedHash !== currentHash) {
        throw new Error(manifestPath + ' does not match the recorded extension receipt; refusing to overwrite');
      }
    }
    const manifestChanged = st == null || currentText !== text;
    if (manifestChanged) atomicWrite(manifestPath, text, 0o600);
    const updatedReceipt = receiptWithManifestHash(receipt, newHash);
    if (updatedReceipt !== receipt.text) {
      try {
        atomicWrite(RECEIPT_PATH, updatedReceipt, 0o600);
      } catch (receiptErr) {
        if (manifestChanged) {
          try {
            if (st == null) fs.rmSync(manifestPath, { force: true });
            else atomicWrite(manifestPath, currentText, 0o600);
          } catch (restoreErr) {
            throw new Error('failed to update ' + RECEIPT_PATH + ' (' + receiptErr.message + ') and failed to restore ' + manifestPath + ' (' + restoreErr.message + ')');
          }
        }
        throw receiptErr;
      }
    }
    safeWriteStatus({
      status: 'ok',
      source: opts.source || syncSource(),
      manifest: manifestPath,
      sha256: newHash,
      bytes,
      trimmed: opts.trimmed,
      message: opts.message,
    });
    return { manifestPath, hash: newHash, bytes, manifestChanged };
  } catch (err) {
    if (!err.receiptRefusal) {
      safeWriteStatus({
        status: 'error',
        source: opts.source || syncSource(),
        manifest: manifestPath,
        trimmed: opts.trimmed,
        message: err && err.message ? err.message : String(err),
      });
    }
    throw err;
  } finally {
    if (lockHeld) releaseLock();
  }
}

function render(cmds) {
  const lines = [];
  lines.push('schema = 1');
  lines.push('slug = "omarchy"');
  lines.push('title = "Omarchy"');
  lines.push('subtitle = "Change themes, backgrounds, bars and system settings"');
  lines.push('icon = ' + tomlStr(MANIFEST_ICON));
  lines.push('tint = "accent"');
  lines.push('');
  lines.push('[capabilities]');
  lines.push('exec = true');
  for (const c of cmds) {
    lines.push('');
    lines.push('[[commands]]');
    lines.push('name = ' + tomlStr(c.name));
    lines.push('title = ' + tomlStr(c.title));
    lines.push('subtitle = ' + tomlStr(c.subtitle));
    if (c.parent) lines.push('parent = ' + tomlStr(c.parent));
    if (c.menu) lines.push('menu = true');
    else lines.push('mode = "silent"');
    lines.push('icon = ' + tomlStr(c.icon));
    if (c.keywords.length) lines.push('keywords = [' + c.keywords.map(tomlStr).join(', ') + ']');
    if (!c.menu && c.argv) lines.push('argv = [' + c.argv.map(tomlStr).join(', ') + ']');
  }
  return lines.join('\n') + '\n';
}

function failSync(message, code) {
  process.stderr.write('omarchy-sync: ' + message + '\n');
  const preflight = preflightReceipt(OUTDIR);
  if (preflight.ok) {
    safeWriteStatus({
      status: 'error',
      source: syncSource(),
      manifest: preflight.manifestPath,
      trimmed: false,
      message,
    });
  }
  process.exit(code);
}

function main() {
  let M;
  try { M = require(MODEL); } catch (e) { failSync('menu model unavailable: ' + e.message, 2); }

  const defRaw = readText(DEFAULT_MENU);
  if (defRaw == null) failSync('missing ' + DEFAULT_MENU, 2);
  const defItems = M.parseMenuJsonc(defRaw);
  if (!defItems || defItems.length === 0) failSync('default menu empty', 2);
  const userRaw = readText(USER_MENU);
  const userItems = userRaw == null ? [] : M.parseMenuJsonc(userRaw);
  const merged = M.mergeMenuSources(defItems, userItems, 'Go');

  // Evaluate all when/checked/disabled guards in one batch, exactly like Omarchy's menu.
  const guardScript = M.guardScript(merged.items);
  const g = guardScript ? runBash(guardScript, 6000) : { status: 0, stdout: '' };
  if (g.status !== 0) failSync('guard batch failed', 3);
  const guards = parseGuards(g.stdout);

  // Expand every visible provider submenu.
  const providerOutputs = {};
  for (const id of merged.itemOrder) {
    const entry = merged.items[id];
    if (!entry || !entry.provider || entry.provider === 'apps') continue;
    if (!PROVIDERS[entry.provider]) continue;
    if (!M.isVisible(merged.items, merged.itemOrder, guards.when, entry)) continue;
    const r = runBash(PROVIDERS[entry.provider].script, 3000);
    if (r.status === 0) providerOutputs[id] = r.stdout;
  }

  const cmds = buildManifest(M, merged, guards, providerOutputs);
  let text = render(cmds);
  let trimmedProviderRows = false;
  let statusMessage = '';
  if (Buffer.byteLength(text, 'utf8') > MAX_MANIFEST_BYTES) {
    const kept = cmds.slice();
    for (let i = kept.length - 1; i >= 0 && Buffer.byteLength(text, 'utf8') > MAX_MANIFEST_BYTES; i--) {
      if (kept[i].fromProvider) {
        kept.splice(i, 1);
        text = render(kept);
      }
    }
    trimmedProviderRows = true;
    statusMessage = 'manifest exceeded ' + MAX_MANIFEST_BYTES + ' bytes; trimmed provider rows';
    process.stderr.write('omarchy-sync: ' + statusMessage + '\n');
  }
  try {
    syncManifest(text, OUTDIR, { trimmed: trimmedProviderRows, message: statusMessage });
  } catch (e) {
    process.stderr.write('omarchy-sync: ' + e.message + '\n');
    process.exit(1);
  }
}

if (require.main === module) main();

module.exports = {
  OUTDIR,
  MANIFEST,
  STATE_DIR,
  RECEIPT_PATH,
  STATUS_PATH,
  LOCK_DIR,
  sha256Hex,
  sha256File,
  parseReceipt,
  readReceipt,
  writeReceipt,
  receiptWithManifestHash,
  ensureStateDir,
  atomicWrite,
  acquireLock,
  releaseLock,
  canonicalExtensionDir,
  preflightReceipt,
  syncManifest,
  syncSource,
  sanitizeMessage,
  inspectManifest,
  writeSyncStatus,
  safeWriteStatus,
  render,
  main,
};
