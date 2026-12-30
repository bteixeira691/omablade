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

function sync() {
  try {
    cp.spawnSync(process.execPath, [SYNC], { stdio: 'ignore', timeout: 12000 });
  } catch (e) {}
}

let timer = null;
function schedule() {
  if (timer) clearTimeout(timer);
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
