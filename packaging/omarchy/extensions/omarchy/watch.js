#!/usr/bin/env node
// Keeps the Omarchy extension manifest fresh: syncs on start, on Omarchy menu /
// state changes (debounced), and on a slow fallback interval.
'use strict';
const fs = require('fs');
const path = require('path');
const cp = require('child_process');

const HOME = process.env.HOME || '';
const DIR = __dirname;
const SYNC = path.join(DIR, 'sync.js');
const STATUS_PATH = path.join(process.env.XDG_STATE_HOME || (HOME + '/.local/state'), 'omablade', 'menu-sync.status');

function loadSync() {
  try { return require(SYNC); } catch (e) { return null; }
}

function statusStat() {
  try {
    const st = fs.lstatSync(STATUS_PATH, { bigint: true });
    if (st.isSymbolicLink() || !st.isFile()) return '';
    return String(st.mtimeNs) + ':' + String(st.size) + ':' + String(st.ino);
  } catch (e) {
    return '';
  }
}

function previousTrimmed() {
  try {
    for (const line of fs.readFileSync(STATUS_PATH, 'utf8').split('\n')) {
      if (line === 'trimmed=1') return true;
      if (line === 'trimmed=0') return false;
    }
  } catch (e) {}
  return false;
}

function recordFailure(statusBefore, result) {
  if (statusStat() !== statusBefore) return; // sync.js already recorded this attempt
  const sync = loadSync();
  if (!sync) return;
  const preflight = sync.preflightReceipt(DIR);
  if (!preflight.ok) return; // never create state in an unowned extension dir
  const stderr = result && result.stderr ? String(result.stderr).trim() : '';
  let detail = stderr;
  if (!detail && result && result.error) detail = result.error.message || String(result.error);
  if (!detail && result && result.signal) detail = 'terminated by signal ' + result.signal;
  let code = 'error';
  if (result && result.error) code = result.error.code || 'spawn error';
  else if (result && result.signal) code = result.signal;
  else if (result && result.status != null) code = 'exit ' + result.status;
  sync.safeWriteStatus({
    status: 'error',
    source: 'watch',
    manifest: preflight.manifestPath,
    trimmed: previousTrimmed(),
    message: 'sync.js failed (' + code + ')' + (detail ? ': ' + detail : ''),
  });
}

function sync() {
  const statusBefore = statusStat();
  let result;
  try {
    result = cp.spawnSync(process.execPath, [SYNC], {
      encoding: 'utf8',
      timeout: 12000,
      maxBuffer: 1024 * 1024,
      stdio: ['ignore', 'ignore', 'pipe'],
      env: Object.assign({}, process.env, { OMABLADE_SYNC_SOURCE: 'watch' }),
    });
  } catch (e) {
    result = { error: e, status: null, signal: null, stderr: '' };
  }
  if (result.error || result.status !== 0 || result.signal) recordFailure(statusBefore, result);
}

let timer = null;
function schedule() {
  clearTimeout(timer);
  timer = setTimeout(() => { timer = null; sync(); }, 350);
}

function watch(target) {
  try {
    const st = fs.statSync(target);
    if (st.isDirectory()) {
      const w = fs.watch(target, { recursive: true }, schedule);
      w.on('error', () => {});
    } else {
      const w = fs.watch(target, schedule);
      w.on('error', () => {});
    }
  } catch (e) {}
}

const targets = [
  '/usr/share/omarchy/default/omarchy',
  HOME + '/.config/omarchy',
  HOME + '/.local/state/omarchy/toggles',
  HOME + '/.local/state/omarchy/current',
  HOME + '/.local/state/omarchy/defaults',
  HOME + '/.local/state/omarchy/indicators',
  HOME + '/.local/state/omarchy/theme-backgrounds',
  HOME + '/.local/share/applications',
  HOME + '/.local/share/fonts',
  '/var/lib/pacman/local',
];
for (const t of targets) watch(t);
setInterval(schedule, 60000);
sync();
setInterval(() => {}, 1 << 30);
