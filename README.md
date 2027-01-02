# Omablade

<p align="center">
  <img src="icon.png" width="128" alt="Omablade icon">
</p>

<p align="center">
  <strong>The Omarchy-first launcher.</strong><br>
  Apps, files, Omarchy actions, clipboard history, snippets, quicklinks, built-in answers, AI chat and an inline terminal — one fast, keyboard-first palette that follows your active Omarchy theme live.
</p>

<p align="center">
  Linux x86_64 · Omarchy 4 plugin · No telemetry · MIT
</p>

![Omablade Root search](docs/screenshots/root.webp)

**Omablade** is a fork of [Switchblade](https://github.com/anomalyco/switchblade) packaged as an [Omarchy](https://omarchy.org/) 4 plugin. It is written in [Blood](https://blood-lang.org), runs locally, ships as a self-installing Omarchy plugin with verified, opt-in automatic updates, and lives on top of your desktop at `Alt+Space` so you can search, act and get back to work without opening another window.

**Jump to:** [Install](#install-on-omarchy) · [First five minutes](#try-it-in-five-minutes) · [Workflow recipes](#workflow-recipes) · [Feature tour](#feature-tour) · [Screenshots](#feature-gallery) · [Shortcuts](#keyboard-shortcuts) · [Commands](#commands) · [Troubleshooting](#troubleshooting)

## Why Omablade

- **Built for Omarchy.** It reads your active Omarchy theme, mirrors Omarchy's own menu actions, and keeps `Super+Space` as Omarchy's menu while giving search-first launching its own home on `Alt+Space`.
- **One palette instead of five detours.** Search apps and files, control Omarchy, open a terminal, inspect a file, answer a calculation, reuse a snippet, or check the clipboard without switching context.
- **Designed for your flow.** `Return` runs the obvious action. `Ctrl+K` opens actions for anything else. Terminal sessions can start inline and move into a real terminal window when they need one. The panel closes when you launch something; it does not sit in the way.
- **Fast and local-first.** No telemetry. Clipboard history, snippets, quicklinks and settings stay on your machine. Search, calculation, conversion and preview work offline.
- **Comprehensive, not complicated.** Common actions take one query. Everything deeper is still searchable, with consistent `Ctrl+K` actions, aliases and fallbacks.

## How Omablade improves your flow

Most launcher detours start with "I just need to…" and end with three windows open. Omablade collapses those detours into a single query and one or two keys.

| What you want to do | The slow way | The Omablade way |
| --- | --- | --- |
| Switch Omarchy theme, bar, background or system action | Open Omarchy menu, walk submenus, click | `Alt+Space` → type `theme`, `bar`, `background`, `Restart` → `Return` |
| Install a service or run Omarchy update | Find the menu entry, then use a terminal | `Alt+Space` → `Tailscale` or `omarchy update` → select; Omablade hides and opens the action cleanly |
| Run a quick command | Open terminal, type, close terminal | `Alt+Space` → `> git status` or `> btop` → work inline |
| Move a running inline command into a terminal | Copy output, reopen terminal, rerun | Press `Ctrl+K` in the inline terminal card; process, screen and scrollback move to a terminal window |
| Search with a specific browser | Open browser, switch search engine, type | `firefox: niri config` → `Return`, or type `firefox`, `Tab`, query |
| Reuse a signature, standup or bug template | Open notes, find text, copy, paste | Type `;sig`, `;standup` or `;bug`; optional auto-expand turns keywords into text system-wide |
| Inspect a file before opening it | Open file manager or the app, wait, close | Search the file, press `Ctrl+Y` (or `Ctrl+K` → **Preview**) |
| Convert units, prices or colors | Open calculator, browser or a conversion site | Type `72°F to C`, `180 deg to rad`, `20% off 150`, `#ff6600` |
| Paste several things in sequence | Go back and forth through clipboard history with copy/paste | Clipboard → **Paste Deck**; stage items and paste them in order |
| Find the right window or layout | Drag windows or remember a compositor keybinding | Search window commands such as `Left Half`, `Center`, `First Third` or `Maximize` |

The pattern is always the same: **`Alt+Space` → type what you mean → `Return` or `Ctrl+K`**. Omablade hides on launch, so the result gets focus, not the launcher.

## Install on Omarchy

**Requirements:** Omarchy 4 (Lua-configured Hyprland and `omarchy-shell`) on Linux x86_64. The plugin bootstrap and `omablade-ctl install` use a verified prebuilt release; source builds additionally need Clang, `lld`, `pkg-config`, the Linux Wayland/X11/font libraries, Vulkan headers, the wgpu-native SDK and the pinned Blood 0.0.28 toolchain.

One command installs, enables and bootstraps the plugin (the Omarchy marketplace **Install** button runs the same command):

```sh
omarchy plugin add https://github.com/bteixeira691/omablade.git --enable
```

No manual terminal setup is required:

1. Omarchy clones the plugin into `~/.config/omarchy/plugins/io.github.bteixeira691.omablade` and enables it; the Omablade bar button appears immediately.
2. `Service.qml` runs `omablade-ctl --bootstrap` on first load. It installs the verified prebuilt launcher to `~/.local/bin/omablade`, installs the Omarchy extension pack, links `omablade-ctl`, writes the managed `omablade.desktop` and Omarchy menu entry, starts the daemon and menu watcher, and adds safe Hyprland keymaps.
3. Click the bar icon or press **Alt+Space** (once bound) to open Omablade.

```sh
omablade-ctl doctor     # verify binary, extensions, daemon, watcher and Omarchy integration
omablade --version      # print version and channel
```

Bootstrap is idempotent and ownership-checked: it never overwrites unmanaged or modified files, preserves unrelated files in `~/.config/switchblade/extensions/omarchy`, and records failures in `~/.local/state/omablade/bootstrap.status` (retrying after an hour or a plugin version change).

<details>
<summary>Bootstrap details, prebuilt verification and manual source setup</summary>

- Prebuilt releases are `omablade-<version>-linux-x64.tar.gz` plus `.sha256`, downloaded from `https://github.com/bteixeira691/omablade/releases/download/omablade-v<version>/` (`OMABLADE_RELEASE_BASE` overrides the base URL). Installs verify the SHA-256 and GitHub build attestation (`gh attestation verify`, signer workflow `bteixeira691/omablade/.github/workflows/omablade-release.yml`).
- `omablade-ctl install` selection order is: `--build` forces a source build; otherwise an executable local `.build/switchblade` is used; otherwise the verified prebuilt release; otherwise a source build with the pinned toolchain. A missing wgpu-native SDK is downloaded into `~/.local/wgpu-native` and verified by SHA-256.
- When Node.js is unavailable, the bundled fallback menu manifest is installed as `switchblade.toml`. Install Node.js later and run `node ~/.config/switchblade/extensions/omarchy/sync.js` to refresh the live menu pack. `sync.js` only writes a manifest it owns and whose recorded SHA-256 still matches.
- Extension files (`sync.js`, `watch.js`, `watch.sh`, `run-action`, `switchblade.toml`) are recorded with SHA-256 hashes in `~/.local/state/omablade/extensions.state`; modified or unmanaged copies are preserved.
- Manual Hyprland setup is available with `omablade-ctl setup hyprland`; pass `--omarchy-keybindings` to replace Omarchy's standard submenu shortcuts with Omablade actions. The command lists its plan and does not overwrite unrelated bindings.

</details>

### Development checkout

Clone `https://github.com/bteixeira691/omablade.git` with your Git client as `~/omablade`, then run:

```sh
cd ~/omablade
./bin/omablade-ctl install --build
```

`install` links the checkout as the Omarchy plugin and enables it; `--no-plugin` skips that step. If the plugin was installed from git as a clone, remove it first with `omarchy plugin remove io.github.bteixeira691.omablade` — `install` refuses to replace a non-symlink plugin directory.

## Try it in five minutes

Open Omablade with `Alt+Space`, then try these queries. Press `Esc` to close or step back.

| Type this | Then press | What you get |
| --- | --- | --- |
| `firefox` | `Return` | Launch Firefox. Press `Ctrl+K` on any row for actions: open with, pin, copy path/name, preview, reveal, move to trash and more |
| `theme` | `Return` on an action | Omarchy theme actions from Omarchy's own menu, without opening the menu |
| `> btop` | `Return` | An inline terminal card running `btop`. Press `Ctrl+K` to migrate the live session to a terminal window |
| `20% of 150` | `Return` | `30` copied to the clipboard; the panel closes so you can paste immediately |
| `18% tip on $60 split 3` | `Return` | `$23.60 each`; tips, discounts, split bills and remainders are handled inline |
| `0.625 as fraction` | `Return` | `5/8`; exact fractions, improper fractions and mixed numbers |
| `80 is 20% of what?` | `Return` | `400`; reverse percentages work both ways |
| `5 km + 500 m` | `Return` | `5.5 km`; compatible units add and subtract without naming an output unit |
| `transfer 750 MB at 40 Mbps` | `Return` | `2m 30s`; transfer-time estimates and data-rate conversions |
| `72°F to C` | `Return` | `22.2222 °C`; conversions and calculations are local and instant |
| `mix #ff0000 and #0000ff` | — | `#800080`; inline color mixing, inversion, opacity and lighten/darken |
| `#ff6600` | — | Color conversions, tonal ramp and preview card. Try `#111 on #fff` for a WCAG contrast check |
| `time in tokyo` | — | Tokyo's local time, UTC offset and difference from your clock |
| `firefox: niri config` | `Return` | A web search for `niri config` in Firefox. You can also type `firefox`, press `Tab`, then type the query |
| `;sig` | `Return` | Copy the saved email sign-off snippet. Try `;date`, `;standup`, `;bug` or `;meet` |
| `report.pdf` | `Ctrl+Y` | Preview the file inline (or press `Ctrl+K` and choose **Preview**) |
| `gh blood` | — | Search GitHub for `blood` using the built-in `gh` quicklink |

The rest of this README is a map: pick the workflow that matches your day, then use the feature tour and shortcuts to go deeper.

## Workflow recipes

### 1. Launch anything, then act on it

1. `Alt+Space`
2. Type a few letters: `fire`, `report`, `~/notes`, `ssh`, `docker` or a URL.
3. `Return` opens the top result. `Ctrl+K` opens the actions menu instead.

Useful actions:

- `Ctrl+K` → **Open With…** for an app other than the default.
- `Ctrl+Y` or `Ctrl+K` → **Preview** to look inside a file before opening it.
- `Ctrl+Shift+C` copies the selected result's path; `Ctrl+C` copies its text/value.
- `Ctrl+T` opens a folder in a terminal; `Ctrl+P` pins a result so it stays near the top.
- `Backspace` on an empty query steps out of an Omarchy submenu.

### 2. Control Omarchy without opening the Omarchy menu

Type the label you would look for in Omarchy's menu. Omablade mirrors the menu with live guards and checkmarks:

```text
theme
background
bar
dock
tailscale
omarchy update
```

Selecting an action that opens a terminal — for example **Update › Omarchy** or **Install › Service › Tailscale** — hides Omablade, launches the action detached, and leaves the terminal and its prompts in focus.

The managed pack is kept in sync with `/usr/share/omarchy/default/omarchy/omarchy-menu.jsonc` and `~/.config/omarchy/extensions/omarchy-menu.jsonc`; see [Omarchy menu sync and themes](#omarchy-menu-sync-and-themes).

### 3. Use the inline terminal, then promote it when needed

Start a command from Root by typing `>` followed by the command:

```text
> btop
> git status
> journalctl -f
> python -i
```

`Return` opens an interactive **84×24** terminal card backed by a real PTY. It handles cursor movement, colors and erase sequences, scrolling, alternate-screen apps, UTF-8, arrows, Tab, Backspace, Home/End, PageUp/PageDown, Delete and Ctrl chords.

- `Ctrl+C` interrupts the process.
- `Ctrl+K` migrates the **live session** into a real terminal window with its running process, screen state and scrollback. When the process exits, Omablade replays the full scrollback and starts your shell. Finished inline sessions replay their captured history before opening a shell.
- `Ctrl+T` on a Root `> command` row opens it in a terminal directly.
- `Esc` closes the inline card and stops its session.

The footer reminds you of the three keys you need: `Ctrl+C Interrupt`, `Ctrl+K Open Terminal`, and `Esc Close`.

The PTY bridge is also scriptable:

```sh
omablade-ctl terminal start --cols 84 --rows 24 -- 'btop'
omablade-ctl terminal input 'q'
omablade-ctl terminal open      # migrate the current inline session to a terminal window
omablade-ctl terminal status
omablade-ctl terminal stop
```

Sessions use isolated tmux sockets and mode-`0600` state files under `$XDG_STATE_HOME/omablade/terminal`; when `tmux` is unavailable it falls back to a `script`/FIFO PTY bridge.

### 4. Search the web in the browser you actually want

Type a browser keyword followed by your query:

```text
firefox: niri config
chrome: Arch Linux packages
brave: rust error E0502
```

Supported browser aliases include `firefox`, `chrome`, `google chrome`, `chromium`, `edge`, `brave`, `zen`, `librewolf` and other installed browsers. Two ways to use them:

- **Direct:** `firefox: niri config` → `Return` searches immediately.
- **Staged:** type `firefox` → press `Tab` to complete `firefox: ` → type the query → `Tab` or `Return`.

Browser searches use the web-search URL from **Settings › Search › Web Search** (or the editable `g` quicklink). Other quicklinks work the same way: `gh blood`, `wiki Arch Linux`, `yt lofi`, or type `gh` and press `Tab` to stage the argument.

### 5. Turn clipboard history into the result you need

Open Clipboard history from its shortcut or search `clipboard`. Search, then use:

- `←` / `→` on an empty search field to cycle clipboard categories (text, links, images, files).
- `Ctrl+K` actions to pin, delete, clear, copy/paste, or run transforms:
  **Strip URL parameters**, **Pretty JSON**, **Single Line**, **Trim**, **Title Case**, **Upper Case** and **Lower Case**.
- **Paste Deck** to stage several clips and paste them in order instead of repeatedly opening the history.
- Image clips can copy OCR text when available. Link clips can show rich previews (toggle in **Settings › Clipboard › Link Previews**).

Clipboard history is stored in private `0600` files under `~/.local/share/switchblade`; password managers are skipped by default and retention limits apply.

### 6. Save time with snippets

Snippets are reusable text templates with keywords. The default set includes:

```text
;date      Today's date
;standup   Standup update
;sig       Email sign-off
;bug       Bug report
;meet      Meeting notes
;due       Follow-up note
```

Type a keyword in Root, or search `snippets` to browse, preview, create and edit them. Placeholders expand when copied or pasted:

```text
{date} {time} {day} {clipboard} {selection} {cursor}
{date format="EEE, MMM d" offset=+1w}
```

Enable **Settings › General › Auto-Expand Snippets** on Linux to expand keywords system-wide through `/dev/input/event*` and `wtype` or `ydotool`. If access is missing, the setting reports it instead of failing silently.

### 7. Answer quick questions without opening another app

All of these work in Root search:

**Calculator**

- `20% of 150` → `30`, `25 is what % of 200` → `12.5%`, `80 is 20% of what?` → `400`
- `18% tip on $60 split 3` → `$23.60 each`, `25% off $60 split 3` → `$15.00 each`
- `0.625 as fraction` → `5/8`, `11/8 as mixed number` → `1 3/8`
- `3.35 to nearest quarter` → `3.25`, `round(pi, 2)` → `3.14`
- `1000 at 5% for 2 years compounded annually` → `1102.50`
- `sum(12, 18, 30)` → `60`, `avg(12, 18, 30)` → `20`, `median(4, 20, 8)` → `8`
- `gcd(84, 30)` → `6`, `hypot(3, 4)` → `5`, `fact(5)` → `120`, `√144` → `12`
- `sin(30deg)` → `0.5`, `2 ** 10` → `1024`, `255 in hex` → `0xFF`, `35 to base 36` → `Z`
- `1 << 10` → `1024`, `10 and 3` → `2`, `5 or 3` → `7`, `4 xor 5` → `1`
- `12 squared` → `144`, `sqrt(144)` → `12`, `0xff + 1` → `256`, `1e-12 * 2` → `2e-12`

**Converters**

- `5 km + 500 m` → `5.5 km`, `2h 15m - 50m` → `1h 25m`
- `400 m as % of 1.6 km` → `25%`, `sum(1 km, 200 m)` → `1.2 km`
- `72°F to C` → `22.2222 °C`, `180 deg to rad` → `3.1416 rad`, `5 km to mi` → `3.1069 mi`
- `1 short ton to lb` → `2000 lb`, `1 bar to psi` → `14.5038 psi`, `1 kWh to MJ` → `3.6 MJ`
- `100 Mbps to MB/s` → `12.5 MB/s`, `100 MB/s to Mbps` → `800 Mbps`
- `transfer 750 MB at 40 Mbps` → `2m 30s`, `5:20 min/km in km/h` → `11.25 km/h`
- `1.5 inches in px at 300 ppi` → `450 px`, `A4 to Hz` → `440 Hz`, `8 stone` → `50.8023 kg`, `5′8″ to cm` → `172.72 cm`
- `135 min to mixed` → `2h 15m`, `9850 seconds to mixed` → `2h 44m 10s`

**Color**

- `mix #ff0000 and #0000ff` → `#800080`, `invert #12F999` → `#ED0666`
- `#12F999 at 50%` → `#12F99980`, `lighten #2E3440 20%`, `darken #3A93E6 20%`
- `saturate hsl(120, 50%, 50%) 50%` → `#00FF00`, `desaturate #ff0000 100%` → `#808080`
- `#111 on #fff` → `18.88:1 · AAA` with a WCAG contrast preview card

**Date and time**

- `time in tokyo` or `Tokyo local time` → local time, UTC offset and difference
- `time difference between Tokyo and Singapore` → `Tokyo is 1h ahead of Singapore`
- `9:10am to 11:35am` → `2h 25m`, `11:45pm to 1:10am` → `1h 25m` (next day)
- `14:30 utc to jst`, `3pm cairo in utc` → time-zone conversion
- `week 1 2026` or `2026-W01` → ISO week range
- `now + 5 business days` → date answer with the resulting weekday, `2024-11 - 2024-05` → `6 months`

Calculator answers copy and dismiss immediately when activated, so you can paste the result into the app you came from. Calculator history is available from the command palette or search.

### 8. Preview files without leaving the launcher

Search for a file, then press `Ctrl+Y` (or `Ctrl+K` and choose **Preview**) to inspect it inline:

- Text and source files
- Images and their metadata
- PDFs
- Archives and directory contents
- Binaries and file details

The preview card keeps your search context. Press `Esc` to close the preview, or `Ctrl+K` for file actions such as **Open**, **Open With…**, **Show in Folder**, **Copy File**, **Paste File**, **Copy Path/Name**, **Open in Terminal**, **Analyze Storage** and **Move to Trash** where supported.

### 9. Manage windows and the desktop from the same box

Search for a window command by name:

```text
Left Half          Center Half        First Third
Top Half           Bottom Half        Last Two Thirds
Maximize           Almost Maximize    Reasonable Size
Move to Left Edge  Make Larger        Toggle Fullscreen
```

Omablade includes window placement for halves, thirds, quarters, sixths, display switching, moving, resizing and fullscreen, plus media, audio, microphone mute, lock/sleep/shutdown and other system commands. `Ctrl+K` actions and `command` shortcuts let you bind the ones you use most.

### 10. Keep files, screenshots and notes close

- **Screenshots on Linux:** search screenshots with Tesseract OCR, switch list/grid views and move screenshots to Trash.
- **Scratchpad:** a persistent quick-note editor with undo/redo.
- **Calendar and schedule:** browse events, create events, join meeting links, copy details and send running-late messages.
- **Contacts:** search contacts and use email/phone actions.
- **Translate and dictionary:** definitions, thesaurus and etymology tabs; translate text with language picking and copy/paste.
- **Camera:** mirror preview, snap to clipboard or save, and scan QR codes/barcodes.

## Feature tour

### Search, launch and actions

- **Apps and files:** indexed application launch and fast file search, with folders, recent projects, direct paths, typed URLs, SSH hosts, browser tabs, windows and usage-based ranking.
- **Smart suggestions:** clipboard hits, contacts, bookmarks, recent projects and direct paths appear in Root search when relevant. Favorites can be pinned, aliases and fallback commands are configurable.
- **Consistent actions:** `Ctrl+K` opens the action menu for the selected row. Actions adapt to the row type: Open, Open With…, Preview, Show in Folder, Copy File, Paste File, Copy Path/Name, Open in Terminal, Analyze Storage, Move to Trash, copy/paste values, pin/unpin, and app lifecycle actions.
- **Remembered arguments:** extension and script commands remember recent typed arguments per command; recall with Up/Down Arrow or accept with Right Arrow. Sensitive and password commands are skipped.
- **Quicklinks:** built-in `g`, `gh`, `yt`, `map`, `wiki`, `mdn`, `npm`, `rs`, `so` and `x`, plus custom links with `{query}` templates, app scoping and a **Save Current Browser Tab** action.
- **Snippets:** keyworded templates with date/time/clipboard/selection placeholders, arguments, previews and optional system-wide auto-expand on Linux.
- **Extensions and plugins:** Switchblade extension commands and WebAssembly plugins are supported; Omablade's Omarchy integration ships as an extension pack, and the live menu pack updates as Omarchy changes.

### Omarchy integration

- **Live Omarchy theme.** In **System** appearance mode, Omablade reads `~/.config/switchblade/theme.toml` when present; otherwise it follows the active Omarchy theme's `switchblade.toml` (preferred) or `colors.toml` and the `[menu]` tokens from `shell.toml`. Theme changes apply the next time Omablade opens.
- **Searchable Omarchy menu.** The managed extension pack mirrors Omarchy's menu — themes, backgrounds, fonts, bar and dock controls, kernels, snapshots when available, screen capture, service installs and more — with live guards and checkmarks. Type any menu label to find it directly.
- **Keymaps and global shortcuts.** By default the plugin adds an `Alt+Space` binding (falling back to `Alt+Shift+Space`, then `Super+Shift+Alt+Space` when taken) and registers Omablade global shortcuts through Hyprland. Optional Omarchy-matched submenu chords are available: `Super+Ctrl+C` Capture, `Super+Ctrl+O` Toggle, `Super+Ctrl+H` Hardware, `Super+Ctrl+T` / `Super+Shift+Ctrl+Space` Theme, `Super+Escape` System, `Super+Ctrl+V` Clipboard and `Super+Ctrl+E` Emoji. `Super+Space` stays Omarchy's menu.
- **Bar widget, panel and app entry.** The plugin ships a bar button, an `OmabladePanel` wrapper (`omarchy-shell shell toggle io.github.bteixeira691.omablade`), a managed `omablade.desktop` entry and a managed Omablade entry in Omarchy's `Super+Space` menu.
- **Safe automatic setup.** The plugin bootstrap installs the verified prebuilt launcher and extension pack, links `omablade-ctl`, starts the daemon and menu watcher, and adds Hyprland and Omarchy menu integration only when existing files are compatible. `omablade-ctl doctor` reports every piece of the install and integration status.
- **Detached menu actions.** Omarchy menu actions run detached like Omarchy's own menu, so an update or package install terminal stays interactive and keeps focus while Omablade hides.

### Clipboard, screenshots and files

- **Clipboard history:** text, links, images and copied files with search and type filters; pin, delete, clear and paste actions; full previews; **Paste Deck** for staging multiple items.
- **Transforms:** Strip URL parameters, Pretty JSON, Single Line, Trim, Title Case, Upper Case and Lower Case.
- **Link previews and metadata:** rich previews for selected links (configurable in **Settings › Clipboard › Link Previews**), image metadata and file details.
- **Privacy-aware storage:** clipboard history is stored in private `0600` files under `~/.local/share/switchblade`; password managers are skipped by default and retention limits apply.
- **Linux screenshot search:** search screenshots with Tesseract OCR, switch between list and grid views and move screenshots to Trash.
- **File preview card:** `Ctrl+K` → **Preview** (or `Ctrl+Y`) inspects text files, images, PDFs, archives, binaries and directories inline.
- **Snippets and quicklinks:** create/edit/preview snippets; manage built-in, custom and app-scoped quicklinks and web-search engines. Edit `quicklinks.tsv` directly when needed.

### Built-in answers and quick utilities

- **Calculator:** arithmetic, precedence, parentheses, percentages and reverse percentages, powers (`^`, `**`, `power`), roots (`sqrt`, `√`, `square root of`), factorial (`!`, `fact`), trig/hyperbolic/log functions, `round(value, places)`, nearest-increment rounding, list functions (`sum`, `avg`/`average`/`mean`, `median`, `min`, `max`), `gcd`, `hypot`, constants, scientific notation, exact fractions and mixed numbers, tip/discount/bill splitting with remainders, compound interest, base literals and conversions, base 2–36, exact 64-bit bitwise operations and shifts, magnitude suffixes (`1500`, `350k`, `2.5b`), and degree/radian suffixes and functions (`tan(45deg)`, `sin(90°)`, `deg(pi)`, `rad(180)`).
- **Unit and currency conversion:** temperature, length, weight (including stone and typographic feet/inches), speed and running pace, data and data rates, area, energy (`Wh`, `kWh`, `MJ`), power (`W`, `kW`), pressure (`Pa`, `psi`, `atm`, `bar`, `mmHg`, `inHg`), volume, CSS and pixel/PPI units, durations with mixed breakdowns, transfer-time estimates, musical notes to Hz, short/long tons, angle conversions, compatible-unit arithmetic and aggregates, quantity percentages, and currency/crypto quotes where rates are available.
- **Colors:** hex/rgb/hsl/oklch parsing, tonal RAMPs, conversions, inline mixing, inversion, opacity adjustment, lighten/darken, saturate/desaturate, and `<foreground> on <background>` WCAG contrast checks with preview cards.
- **Date and time:** ISO dates, date arithmetic, timestamps, world clocks and `local time` queries, time-zone conversion, clock-span durations (including overnight), time differences between places, ISO week ranges, relative weekdays and business days.
- **Dictionary, thesaurus and translate:** definitions, thesaurus and etymology tabs; translate with language picking and copy/paste.
- **Weather, stocks and crypto:** current conditions, hourly and five-day forecast with Celsius/Fahrenheit, manual city search and current-location lookup; stock quotes and crypto quotes where configured.
- **Emoji and GIFs:** emoji picker with recent items, keyword search and combinations; GIF search, conversion and a local GIF library.

### Productivity, media and system tools

- **Timers and stopwatch:** quick presets, pause/resume/reset, add-a-minute, completion notifications and live countdowns.
- **Calendar:** events, create event inline previews, join meeting links, copy details and running-late messages.
- **Contacts:** search and email/phone actions.
- **AI chat and AI commands:** connect to a local or remote OpenCode server, keep chat threads, attach files, screen regions or the active window, switch models, connect providers and run commands such as **Fix Grammar**, **Make Shorter** and **Explain**.
- **Scratchpad and calculator history:** persistent quick-note editor and searchable calculator history.
- **Audio and Bluetooth:** switch audio outputs/inputs, toggle mute, manage paired Bluetooth devices.
- **Processes and system monitor:** search processes, kill or force-kill, open local ports, copy PIDs or curl commands, and view System Monitor graphs.
- **Browser tabs and windows:** list/switch browser tabs; switch windows and apply window layouts; reopen recent projects; connect to SSH hosts.
- **Speedtest, storage and uninstall:** network speed tests, disk usage analysis with cleanup staging, and application uninstall with cleanup previews where supported.
- **Media and capture:** play/pause, next/previous, copy now playing, screen OCR, color picker, screen capture, and QR/barcode scanning from camera.

### Appearance and customization

- **Appearance modes:** **System** (live Omarchy theme), **Dark** and **Light**, plus accent color, interface size, corner radius, font family, default panel height, root widgets and glass/motion presets.
- **Themes:** optional `~/.config/switchblade/theme.toml` overrides, `follow_omarchy`, and named glass presets. See [docs/THEMES.md](docs/THEMES.md).
- **Settings tabs:** General, Search, Appearance, Hotkeys, Clipboard, Extensions and OpenCode; ignored apps/patterns; fallbacks; aliases; Automatic Updates; model defaults.
- **Hotkeys and Hyperkey:** global shortcut recorder with conflict checks, Omarchy-matched submenu chords, and optional Hyperkey modifier mapping where supported.
- **Widgets and Root layout:** weather, price, calendar, timer and other widgets; `--widgets` and `--fallbacks` flags for headless proofs and screenshots.
- **Automation:** control socket CLI (`omablade ctl …`), `switchblade://` deep links ([docs/DEEP-LINKS.md](docs/DEEP-LINKS.md)), and a stdio MCP server (`omablade mcp`).

## Feature gallery

All screenshots are generated headlessly with demo data.

| | |
| :---: | :---: |
| **Root search** — apps, files, commands, answers and quicklinks ranked together. Type `Alt+Space` and start typing.<br><img src="docs/screenshots/root.webp" width="430" alt="Omablade Root search"> | **Ctrl+K actions** — copy, open, open with, reveal, preview and app lifecycle actions on any row.<br><img src="docs/screenshots/actions.webp" width="430" alt="Omablade actions menu"> |
| **Clipboard history** — search, preview, pin, transforms and Paste Deck; `←`/`→` filter categories.<br><img src="docs/screenshots/clipboard.webp" width="430" alt="Clipboard history"> | **Quicklinks** — built-in engines such as `g`, `gh` and `wiki`, custom links and search-engine settings.<br><img src="docs/screenshots/quicklinks.webp" width="430" alt="Quicklinks"> |
| **Snippets** — keyword search, live preview, editing and templates like `;sig` and `;standup`.<br><img src="docs/screenshots/snippets.webp" width="430" alt="Snippets"> | **Emoji picker** — search, recent emoji and combinations.<br><img src="docs/screenshots/emoji.webp" width="430" alt="Emoji picker"> |
| **Timers** — quick starts, pause/reset, add-minute and active timers.<br><img src="docs/screenshots/timers.webp" width="430" alt="Timers"> | **Weather** — current conditions, hourly and five-day forecast.<br><img src="docs/screenshots/weather.webp" width="430" alt="Weather"> |
| **File preview** — inspect text, images, documents and folders inline with `Ctrl+Y`.<br><img src="docs/screenshots/file-preview.webp" width="430" alt="File preview card"> | **Inline terminal** — run `> command` interactively and migrate it with `Ctrl+K`.<br><img src="docs/screenshots/terminal.webp" width="430" alt="Inline terminal card"> |
| **Appearance settings** — System, Dark or Light, accent, size, radius, font and widgets.<br><img src="docs/screenshots/settings-appearance.webp" width="430" alt="Appearance settings"> | |

## Keyboard shortcuts

| Key | Action |
| --- | --- |
| `Alt+Space` | Toggle Omablade (fallback chords: `Alt+Shift+Space`, `Super+Shift+Alt+Space`) |
| `Return` | Run/open the selected row; in the inline terminal, send Enter |
| `Esc` | Close the panel, card or terminal; step back in submenus |
| `↑` / `↓`, `Page Up` / `Page Down`, `Home` / `End` | Move and scroll lists |
| `Tab` / `Shift+Tab` | Complete browser keywords; cycle fields and filters; submit staged browser search |
| `Right Arrow` | Accept inline autocomplete / ghost suggestion at the end of a query |
| `←` / `→` | In Clipboard with an empty search field, cycle clipboard categories |
| `Ctrl+K` | Open the actions menu for the selected row; in the inline terminal, migrate the session to a terminal window |
| `Ctrl+T` | Open the selected folder or `> command` in a terminal |
| `Ctrl+Y` | Preview the selected file (Linux) / Quick Look (macOS) |
| `Ctrl+C` / `Ctrl+Shift+C` | Copy the selected result/file or copy its path |
| `Ctrl+P` | Pin or unpin a favorite |
| `Backspace` on an empty query | Leave an Omarchy submenu |
| `> command` | Run a command in the inline terminal (`> btop`, `> ls`, `> bash`, …) |

On macOS (upstream Switchblade), `⌘` replaces `Ctrl` in the launcher shortcuts.

## Commands

### Setup, updates and maintenance

| Command | Purpose |
| --- | --- |
| `omablade` / `omablade-ctl toggle` | Show or hide Omablade |
| `omablade-ctl install [--build] [--no-plugin]` | Install the launcher, link the CLI, install extensions and enable the plugin |
| `omablade-ctl update [--check] [--auto] [--force]` | Check GitHub releases and install the latest verified prebuilt binary; `--auto` respects Automatic Updates and skips while Omablade is open |
| `omablade-ctl setup hyprland [--yes] [--no-plugin] [--omarchy-keybindings]` | Write `~/.config/hypr/omablade.lua` and optionally install Omarchy-matched submenu chords |
| `omablade-ctl doctor` | Verify binary, extensions, daemon, watcher and Omarchy integration |
| `omablade-ctl uninstall [--yes]` | Stop Omablade, offer to remove the hotkey and remove owned plugin files |
| `omablade-ctl opencode [start\|stop\|status]` | Start, stop or inspect the local OpenCode server |
| `omablade-ctl terminal start\|input\|open\|stop\|status` | Control the inline terminal PTY |

### Launcher and control socket

| Command | Purpose |
| --- | --- |
| `omablade --background` | Start the background daemon hidden |
| `omablade ctl status` | JSON health, mode, visibility, hotkey and counts |
| `omablade ctl show` / `hide` / `quit` | Control the running daemon |
| `omablade ctl inspect` / `screenshot <png>` | Inspect the semantic UI tree or render an offscreen PNG |
| `omablade ctl search <query>` | Ranked Root results as JSON |
| `omablade ctl run <command\|app> [--reveal]` | Invoke a command, app or quicklink |
| `omablade ctl mode <mode> [--reveal]` | Switch views (clipboard, emoji, timers, weather, settings, …) |
| `omablade ctl open <switchblade://…>` | Dispatch a deep link |
| `omablade ctl commands` | List view, command and Settings IDs |
| `omablade ctl config list\|get\|set\|reset …` | Read or change settings |
| `omablade ctl quicklinks …` / `snippets …` | Manage quicklinks and snippets |
| `omablade ctl logs [--limit N]` | Tail the in-memory diagnostics ring |
| `omablade ctl ext …` / `import …` / `ai-model …` | Extension, import and AI model operations |

Example automation:

```sh
omablade ctl search "firefox: niri config"     # inspect what Omablade would show
omablade ctl mode clipboard --reveal            # open Clipboard history
omablade ctl open "switchblade://mode/timers"   # open Timers
omablade ctl open "switchblade://command/window_left_half"
omablade ctl logs --limit 50                    # troubleshoot recent actions
```

Deep links support `search`, `mode/<view>`, `mode/settings?tab=<section>` and `command/<id>`; `omablade ctl commands` prints every stable ID and its policy. User scripts, extensions and arbitrary shell commands cannot be run from a deep link.

### Updating

Omablade updates from its own GitHub releases (`bteixeira691/omablade`), not from Switchblade's release service. **Settings › General › Automatic Updates** is off by default: enable it explicitly to let the plugin service check 2 minutes after load and every 6 hours, skip while the panel is open, download the verified tarball when a newer `omablade-v<version>` exists, and record the result in `~/.local/state/omablade/update.status`. Manual checks and installs remain available in Settings and through `omablade-ctl update`.

```sh
omablade-ctl update          # check and install the latest verified release if newer
omablade-ctl update --check  # report only, change nothing
omablade-ctl update --auto   # the Automatic Updates path
omablade-ctl update --force  # reinstall the latest release
omarchy plugin update io.github.bteixeira691.omablade   # update the plugin code too
```

For a development checkout, pull and rebuild with `./bin/omablade-ctl install --build`. Settings under `~/.config/switchblade` and private data under `~/.local/share/switchblade` are preserved. Automatic Updates can be enabled explicitly in Settings or with a `U\t1` row in `~/.config/switchblade/overrides.tsv` (it is off by default; `U\t0` keeps it off).

## Customization

### Configuration files

Most settings are available in **Omablade Settings** (search `settings`). The underlying files live in `~/.config/switchblade`:

| File | What it controls |
| --- | --- |
| `overrides.tsv` | Pins, hidden rows, aliases, hotkeys and feature toggles |
| `theme.toml` | Appearance mode, colors, glass preset and `follow_omarchy` |
| `quicklinks.tsv` | Built-in/custom quicklinks and web-search URLs |
| `snippets.tsv` | Snippet keywords, names, symbols and templates |
| `settings` / config keys | Search, appearance, clipboard, updates, OpenCode and shortcut preferences |
| `extensions/omarchy/` | Managed Omarchy menu manifest, sync watcher and action runner |

Clipboard, usage history, problem caches and calculator history live under `~/.local/share/switchblade`; daemon state and update status live under `~/.local/state/omablade`. See [docs/THEMES.md](docs/THEMES.md), [docs/EXTENSIONS.md](docs/EXTENSIONS.md) and [docs/PLUGINS.md](docs/PLUGINS.md) for details.

### Omarchy menu sync and themes

<details>
<summary>How Omarchy menu sync and theme overrides work</summary>

The plugin installs `~/.config/switchblade/extensions/omarchy/sync.js` and a watcher. `sync.js` mirrors `/usr/share/omarchy/default/omarchy/omarchy-menu.jsonc` plus `~/.config/omarchy/extensions/omarchy-menu.jsonc` into `switchblade.toml`, evaluating guards and enumerating dynamic providers (fonts, power profiles, kernels, snapshots, languages) during each sync. A watcher refreshes the pack when Omarchy state changes, with a 60-second fallback. Status and manifest metadata live in `~/.local/state/omablade/menu-sync.status` and are reported by `omablade-ctl doctor`.

Theme overrides live in `~/.config/switchblade/theme.toml`: `appearance`, colors and `follow_omarchy` (`true` layers over the active Omarchy theme; `false` opts out). See [docs/THEMES.md](docs/THEMES.md).

</details>

## Troubleshooting

Run the built-in doctor first — it checks the binary, extensions, daemon, watcher and Omarchy integration:

```sh
omablade-ctl doctor
omablade ctl status
omablade ctl logs --limit 50
```

- **Omablade does not open:** confirm the plugin is enabled with `omarchy plugin list` and that `Alt+Space` is bound (`omablade-ctl setup hyprland` shows the plan without overwriting unrelated bindings).
- **An Omarchy action does nothing or fails:** run `omablade-ctl doctor`, then `omablade ctl logs --limit 50`. If the manifest is stale, refresh it with `node ~/.config/switchblade/extensions/omarchy/sync.js` (Node.js required) or let the watcher run.
- **A terminal action opens but prompts are interrupted:** make sure you are on Omablade 0.1.7 or newer; menu actions launch detached so administrator password and confirmation prompts stay in focus. Close any terminal window opened by an older version and launch a new one.
- **Bootstrap previously failed:** inspect `~/.local/state/omablade/bootstrap.status` and rerun `omablade-ctl --bootstrap`; bootstrap retries automatically after an hour or a plugin version change.
- **Settings or extensions misbehave:** `omablade-ctl doctor` reports ownership/hash conflicts and never overwrites modified or unmanaged extension files.

## Security and privacy

- **No telemetry.** Network requests only occur for features that need them: selected link previews (on by default), weather, stock/currency/crypto quotes when available, online GIF search when you add KLIPPY/GIPHY credentials, AI chat/translate through your configured OpenCode server, and GitHub release checks only after you explicitly enable Automatic Updates (off by default). The upstream Switchblade release updater is not used by Omablade builds.
- **Local data.** Clipboard history, usage history, caches and settings stay on your machine. Clipboard files are mode `0600`; password managers are skipped by default.
- **Read-only Omarchy integration.** Theme and menu sync read Omarchy's state; Omarchy menu actions run only when you explicitly invoke them. Omablade never edits Omarchy's own system menu or theme files.
- **Safe configuration changes.** `omablade-ctl setup hyprland` asks before writing files; automatic plugin integration runs only when existing files are compatible and leaves custom conflicts untouched and reported by `doctor`.
- **Plugin boundary.** Omarchy plugin QML runs unsandboxed in `omarchy-shell`; review `BarWidget.qml`, `Service.qml`, `OmabladePanel.qml`, `bin/omablade-ctl` and the repository before installing. No secrets or personal paths are committed; screenshots are demo renders.

## Removal

```sh
omablade-ctl uninstall
```

This stops the managed daemon and watcher, offers to remove the hotkey integration, removes the plugin, the `omablade-ctl` link, the managed desktop entry and any extension files that still match their recorded hashes. Your other settings under `~/.config/switchblade` and private data under `~/.local/share/switchblade` are preserved unless you delete them yourself.

<details>
<summary>Manual removal</summary>

```sh
omablade ctl quit 2>/dev/null || true
omarchy plugin remove io.github.bteixeira691.omablade --yes
rm -rf ~/.config/omarchy/plugins/io.github.bteixeira691.omablade
rm -f ~/.local/bin/omablade-ctl ~/.local/bin/omablade
rm -f ~/.local/share/applications/omablade.desktop   # only if X-Omablade-Managed=true
# Delete only owned files (sync.js, watch.js, watch.sh, run-action, switchblade.toml)
# from ~/.config/switchblade/extensions/omarchy, then ~/.local/state/omablade.
# Delete ~/.config/hypr/omablade.lua and the require("hypr.omablade") line
# from ~/.config/hypr/hyprland.lua, then:
pkill -f 'switchblade-omarchy-watch|extensions/omarchy/watch' 2>/dev/null || true
hyprctl reload
```

Modified or unmanaged extension copies are never deleted automatically; remove what you want to discard by hand.

</details>

## Benchmarks

Run the deterministic offscreen benchmark suite:

```sh
./.build/switchblade --bench-json
```

The table below is the **median of 3 runs** of a local release-mode build of Omablade 0.1.7 (Blood 0.0.28):

**Environment:** Linux `7.3.11-2-omarchy`, x86_64, AMD Ryzen 5 3500U (8 threads), AMD Radeon Vega Mobile Gfx, Omarchy 4.6.3, Blood 0.0.28.

Binary size: **22.9 MiB (23,981,872 B)** (`stat -c %s .build/switchblade`).

| Benchmark metric | Median | Unit |
| --- | ---: | --- |
| `summon_p50_us` | 141 | µs |
| `root_14q_sum_us` | 3,804 | µs |
| `root_empty_us` | 1 | µs |
| `root_run_us` | 214 | µs |
| `root_safr_us` | 441 | µs |
| `root_smac_us` | 504 | µs |
| `calc_ns` | 963 | ns |
| `convert_ns` | 1,248 | ns |
| `emoji_ns` | 14,148 | ns |
| `root_encode_ns` | 14,364 | ns |
| `arrow_step_ns` | 10,349 | ns |
| `hl_encode_ns` | 39,978 | ns |
| `present_100x_us` | 2,770 | µs |

Results are machine-specific and are not a comparison against Raycast, oma-cast or any other launcher. Rerun `--bench-json` on your machine to compare. Additional built-in checks:

```sh
./.build/switchblade --motion-trace              # spring/scroll motion audits
./.build/switchblade --demo --bench-screens-json   # per-screen interaction benchmark
./.build/switchblade --doctor                      # platform, icon and catalog diagnostics
```

## Development and tests

```sh
./scripts/install-toolchain.sh
./scripts/style-lint.sh
./scripts/test.sh src/terminal/terminal_tests.blood
./scripts/test-omablade-ctl.sh
./scripts/build-linux.sh
./scripts/validate-plugin.sh
./.build/switchblade            # or ./.build/switchblade --background
```

Headless UI previews (no focus stealing):

```sh
./.build/switchblade --demo --headless-daemon --socket /tmp/sb.sock &
./.build/switchblade ctl --socket /tmp/sb.sock screenshot /tmp/sb.png
./.build/switchblade --demo --headless-mode settings --settings-tab appearance --headless-render /tmp/settings.png
./.build/switchblade --demo --headless-card terminal --headless-render /tmp/terminal.png
```

The full upstream test suite is run with `./scripts/test.sh`; see [docs/SIMULATION.md](docs/SIMULATION.md) for replaying failed interaction tests.

## Documentation

Upstream and project documentation:

- [Architecture](docs/ARCHITECTURE.md) · [Themes](docs/THEMES.md) · [Extensions](docs/EXTENSIONS.md) · [Plugins](docs/PLUGINS.md) · [Deep links](docs/DEEP-LINKS.md) · [Control socket](docs/CONTROL.md) · [Syncing settings](docs/SYNC.md) · [Simulation](docs/SIMULATION.md) · [Hot reload](docs/hot-reload.md) · [Migrating from Raycast](docs/MIGRATING-FROM-RAYCAST.md)

## Credits and license

Omablade is a fork of [Switchblade](https://github.com/anomalyco/switchblade) by Anomaly, used under the [MIT License](LICENSE). Switchblade is written in [Blood](https://github.com/anomalyco/blood). Omarchy is a separate project; Omablade is not affiliated with or endorsed by the Omarchy project.

The MIT license applies to all code in this repository, including the Omarchy integration, extension pack, plugin files and screenshots.
