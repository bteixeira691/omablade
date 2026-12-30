#!/usr/bin/env node
// Live Omarchy menu -> Switchblade extension manifest sync.
// Mirrors Omarchy's own shell menu (MenuModel.js + Menu.qml providers):
// evaluates every when/checked/disabled guard in one batch, expands providers,
// and writes ~/.config/switchblade/extensions/omarchy/switchblade.toml atomically.
'use strict';

const fs = require('fs');
const path = require('path');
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
// Switchblade's Linux extension loader rejects manifests above 256 KiB.
const MAX_MANIFEST_BYTES = 240 * 1024;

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
    actionFor: (value) => 'omarchy-font-set ' + shellQuote(value),
  },
  'power-profiles': {
    script: "current=$(powerprofilesctl get 2>/dev/null); omarchy-powerprofiles-list 2>/dev/null | while read -r p; do [[ -z $p ]] && continue; printf '%s\\t%s\\t%s\\n' \"$p\" \"$p\" \"$current\"; done",
    labelFor: (value) => ({ 'power-saver': 'Power Saver', balanced: 'Balanced', performance: 'Performance' }[value] || value),
    actionFor: (value) => 'omarchy-powerprofiles-set autodetect ' + shellQuote(value),
  },
  kernels: {
    script: "current=$(omarchy-kernel get 2>/dev/null); omarchy-kernel list 2>/dev/null | while read -r k; do [[ -z $k ]] && continue; printf '%s\\t%s\\t%s\\n' \"$k\" \"$k\" \"$current\"; done",
    actionFor: (value) => 'omarchy-kernel set ' + shellQuote(value),
  },
  snapshots: {
    script: "[[ $(omarchy-boot-backend) == systemd-boot ]] || exit 0; omarchy-snapshot list 2>/dev/null | while IFS=$'\\t' read -r n title; do [[ -z $n ]] && continue; printf '%s\\t%s\\t\\n' \"$title\" \"$n\"; done",
    actionFor: (value) => 'omarchy-launch-floating-terminal-with-presentation omarchy-snapshot boot ' + shellQuote(value),
  },
  languages: {
    script: "current=$(omarchy-language 2>/dev/null); omarchy-language list 2>/dev/null | while IFS=$'\\t' read -r name code english; do [[ -z $code ]] && continue; printf '%s\\t%s\\t%s\\t%s\\n' \"$name\" \"$code\" \"$current\" \"$english\"; done",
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
      icon: '',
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

// Icons from Switchblade's built-in catalog (Linux draws the ones listed in docs/EXTENSIONS.md).
function iconFor(id) {
  const s = String(id || '');
  if (s === 'install') return 'plus.circle';
  if (s === 'remove') return 'trash';
  if (s === 'update') return 'arrow.2.squarepath';
  if (s === 'system') return 'gearshape';
  if (s === 'trigger') return 'play.circle.fill';
  if (s === 'setup') return 'slider.horizontal.3';
  if (s === 'appearance') return 'slider.horizontal.3';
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
      icon: iconFor(id),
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

function render(cmds) {
  const lines = [];
  lines.push('schema = 1');
  lines.push('slug = "omarchy"');
  lines.push('title = "Omarchy"');
  lines.push('subtitle = "Change themes, backgrounds, bars and system settings"');
  lines.push('icon = "slider.horizontal.3"');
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
    lines.push('icon = ' + tomlStr(c.icon));
    if (c.keywords.length) lines.push('keywords = [' + c.keywords.map(tomlStr).join(', ') + ']');
    if (!c.menu && c.argv) lines.push('argv = [' + c.argv.map(tomlStr).join(', ') + ']');
  }
  return lines.join('\n') + '\n';
}

function main() {
  let M;
  try { M = require(MODEL); } catch (e) { process.stderr.write('omarchy-sync: menu model unavailable: ' + e.message + '\n'); process.exit(2); }

  const defRaw = readText(DEFAULT_MENU);
  if (defRaw == null) { process.stderr.write('omarchy-sync: missing ' + DEFAULT_MENU + '\n'); process.exit(2); }
  const defItems = M.parseMenuJsonc(defRaw);
  if (!defItems || defItems.length === 0) { process.stderr.write('omarchy-sync: default menu empty\n'); process.exit(2); }
  const userRaw = readText(USER_MENU);
  const userItems = userRaw == null ? [] : M.parseMenuJsonc(userRaw);
  const merged = M.mergeMenuSources(defItems, userItems, 'Go');

  // Evaluate all when/checked/disabled guards in one batch, exactly like Omarchy's menu.
  const guardScript = M.guardScript(merged.items);
  const g = guardScript ? runBash(guardScript, 6000) : { status: 0, stdout: '' };
  if (g.status !== 0) { process.stderr.write('omarchy-sync: guard batch failed\n'); process.exit(3); }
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
  if (Buffer.byteLength(text, 'utf8') > MAX_MANIFEST_BYTES) {
    const trimmed = cmds.slice();
    for (let i = trimmed.length - 1; i >= 0 && Buffer.byteLength(text, 'utf8') > MAX_MANIFEST_BYTES; i--) {
      if (trimmed[i].fromProvider) {
        trimmed.splice(i, 1);
        text = render(trimmed);
      }
    }
    process.stderr.write('omarchy-sync: manifest exceeded ' + MAX_MANIFEST_BYTES + ' bytes; trimmed provider rows\n');
  }
  let prev = null;
  try { prev = fs.readFileSync(MANIFEST, 'utf8'); } catch (e) {}
  if (prev !== text) {
    const tmpDir = fs.mkdtempSync(path.join(OUTDIR, '.sync-'));
    const tmp = path.join(tmpDir, 'switchblade.toml');
    try {
      fs.writeFileSync(tmp, text, { mode: 0o600 });
      fs.renameSync(tmp, MANIFEST);
    } finally {
      try { fs.rmSync(tmpDir, { recursive: true, force: true }); } catch (e) {}
    }
  }
}

main();
