# Omablade

<p align="center">
  <img src="preview.png" width="128" alt="Omablade icon">
</p>

<p align="center">
  <strong>The Omarchy-first launcher.</strong><br>
  Apps, files, Omarchy actions, clipboard history, snippets, quicklinks, emoji, timers, weather, AI chat and an inline terminal in one fast, keyboard-first palette that follows your active Omarchy theme live.
</p>

![Omablade Root search](docs/screenshots/root.webp)

**Omablade** is a fork of [Switchblade](https://github.com/anomalyco/switchblade) packaged as an Omarchy 4 plugin. It is written in [Blood](https://github.com/anomalyco/blood), runs locally, and ships as a self-installing Omarchy plugin with an automatic verified update channel.

[Install](#install-on-omarchy) · [Features](#features) · [Screenshots](#feature-gallery) · [Commands](#commands) · [Benchmarks](#benchmarks) · [Documentation](#documentation)

## Why Omablade

- **Built for Omarchy.** Reads the active Omarchy theme, mirrors Omarchy menu actions, and keeps Omarchy's own `Super+Space` menu intact while adding `Alt+Space` for search-first launching.
- **Zero manual setup.** Adding the plugin installs and wires the launcher, extension pack, daemon, desktop entry, Hyprland shortcuts and Omarchy menu entry automatically.
- **Fast and local-first.** No telemetry; clipboard history, snippets, quicklinks and settings stay on your machine.
- **Everything in one palette.** From app and file search to an inline terminal, with a consistent `Ctrl+K` action menu on every row.

## Features

### Search & launch

- **App and file search.** Indexed application launch and fast file search with file actions: Open, Open In…, Preview, Show in Folder, Copy File, Paste File, Copy Path/Name, Open in Terminal, Analyze Storage and Move to Trash where supported.
- **Built-in answers.** Calculator, unit/currency conversions including crypto quotes, color conversions, date/time, dictionary and thesaurus, stocks, weather and emoji.
- **Smart suggestions.** Clipboard hits, contacts, bookmarks, SSH hosts, recent projects, direct paths and typed URLs appear in Root search when relevant.
- **Browser keyword search.** Type `firefox`, `chrome`, `google chrome`, `chromium`, `edge`, `brave`, `zen` or `librewolf` and press `Tab` to stage a browser search, then type the query and press `Tab` or `Return`. Direct forms such as `firefox: niri config` and `firefox niri config` work too. Configure the web-search engine in **Settings › Search › Web Search**.
- **Quicklinks and snippets.** Built-in and custom quicklinks, save the current browser tab, and search snippets from Root.
- **Extensions and plugins.** Switchblade extension commands and WebAssembly plugins are supported; the Omarchy integration ships as an extension pack.

### Omarchy integration

- **Live Omarchy theme.** In **System** appearance mode, Omablade reads `~/.config/switchblade/theme.toml` when present; otherwise it follows the active Omarchy theme's `switchblade.toml` (preferred) or `colors.toml` and the `[menu]` tokens from `shell.toml`. Theme changes apply the next time Omablade opens.
- **Omarchy menu actions, searchable.** The managed extension pack mirrors Omarchy's menu (themes, backgrounds, fonts, bar and window controls, power profiles, snapshots, kernels, screen capture and more) with live guards and checkmarks. Type `theme`, `background`, `bar`, `power`, `snapshot` or any menu label to find actions directly.
- **Omarchy keymaps and global shortcuts.** By default the plugin adds an `Alt+Space` binding (falling back to `Alt+Shift+Space`, then `Super+Shift+Alt+Space` when taken) and registers Omablade global shortcuts through Hyprland. Optional Omarchy-matched submenu chords are available: `Super+Ctrl+C` Capture, `Super+Ctrl+O` Toggle, `Super+Ctrl+H` Hardware, `Super+Ctrl+T` / `Super+Shift+Ctrl+Space` Theme, `Super+Escape` System, `Super+Ctrl+V` Clipboard and `Super+Ctrl+E` Emoji. `Super+Space` stays Omarchy's menu.
- **Bar widget, panel and app entry.** The plugin ships a bar button, an `OmabladePanel` wrapper (`omarchy-shell shell toggle io.github.bteixeira691.omablade`), a managed `omablade.desktop` entry and a managed Omablade entry in Omarchy's `Super+Space` menu.
- **Safe automatic setup.** The plugin bootstrap installs the verified prebuilt launcher and extension pack, links `omablade-ctl`, starts the daemon and menu watcher, and adds the Hyprland and Omarchy menu integration only when existing files are compatible. `omablade-ctl doctor` reports every piece of the install and integration status.

### Clipboard, screenshots and files

- **Clipboard history.** Text, links, images and copied files with search and type filters; pin, delete, clear and paste actions; full previews; and **Paste Deck** for staging multiple items.
- **Transforms and utilities.** Paste or copy back transforms: Strip URL parameters, Pretty JSON, Single Line, Trim, Title Case, Upper Case and Lower Case. Copy OCR text from image clips.
- **Link previews and metadata.** Rich previews for selected links (can be disabled in **Settings › Clipboard › Link Previews**), image metadata and file details.
- **Privacy-aware storage.** Clipboard history is stored in private `0600` files under `~/.local/share/switchblade`; password managers are skipped by default and retention limits apply.
- **Linux Search Screenshots.** Search screenshots with Tesseract OCR, switch between list and grid views and move screenshots to Trash.
- **File preview card.** Press `Ctrl+K` on a file row and choose **Preview** to inspect text files, images, PDFs, archives, binaries and directories in an inline card without leaving the launcher.
- **Snippets.** Create, edit and preview snippets; enable **Settings › General › Auto-Expand Snippets** on Linux to expand keywords system-wide through `/dev/input/event*` and `wtype` or `ydotool`. The setting reports missing access instead of silently failing.
- **Quicklinks.** Manage built-in and custom quicklinks, app-scoped links and web-search engines; edit `quicklinks.tsv` directly when needed.

### Productivity, media and system tools

- **Timers and stopwatch.** Quick presets, pause/resume/reset, add a minute, completion notifications and live countdowns in the palette.
- **Weather.** Current conditions, hourly and five-day forecasts, Celsius/Fahrenheit, manual city search and current-location lookup; weather widgets on Root.
- **Calendar and schedule.** Browse events, create events, join meeting links, copy event details and send running-late messages.
- **Contacts.** Search contacts and use email/phone actions.
- **Dictionary and translate.** Definitions, thesaurus and etymology tabs; translate text with language picking and copy/paste.
- **AI chat and AI commands.** Connect to a local or remote OpenCode server, keep chat threads, attach files, screen regions or the active window, switch models, connect providers and run AI commands such as **Fix Grammar**, **Make Shorter** and **Explain**.
- **Scratchpad and calculator history.** A persistent quick note editor with undo/redo, and calculator history with copy/paste.
- **Emoji and GIFs.** Emoji picker with recent items, keyword search and combinations; GIF search, conversion and a local GIF library.
- **Camera.** Mirror preview, snap to clipboard or save, and scan QR codes/barcodes with open/copy actions.
- **Audio and Bluetooth.** Switch audio outputs/inputs and paired devices; manage Bluetooth devices from the palette.
- **Processes and system monitor.** Search processes, kill or force-kill, open local ports, copy PIDs or curl commands, and view System Monitor graphs.
- **Browser tabs, windows and recent projects.** List and switch browser tabs; switch windows and apply window layouts; reopen recent projects; connect to SSH hosts.
- **Speedtest, storage and uninstall.** Run network speed tests, analyze disk usage with cleanup staging, and uninstall applications with cleanup previews where supported.

### Inline terminal

Run any command without leaving Omablade:

```text
> btop
```

- `Return` opens an interactive **84×24** terminal card backed by a real PTY. It handles cursor movement, colors/erase sequences, scrolling, alternate-screen apps, UTF-8, arrows, Tab, Backspace, Home/End, PageUp/PageDown, Delete and Ctrl chords.
- `Ctrl+K` migrates the live session into a real terminal window: the running process, screen state and scrollback continue in tmux. When the process exits, Omablade replays the full scrollback and drops you into your shell. Finished inline sessions replay their captured history before starting the shell.
- From Root, `Ctrl+K` on the **Run in terminal** row opens the actions menu with **Open in Terminal**; `Ctrl+T` opens it directly.
- `Esc` closes the inline card and stops its session. `Ctrl+C` interrupts the process; the footer shows `Ctrl+C Interrupt`, `Ctrl+K Open Terminal` and `Esc Close`.
- The PTY bridge is available directly:

```sh
omablade-ctl terminal start --cols 84 --rows 24 -- 'btop'
omablade-ctl terminal input 'q'
omablade-ctl terminal open      # migrate the current inline session to a terminal window
omablade-ctl terminal status
omablade-ctl terminal stop
```

Sessions use isolated tmux sockets and mode-`0600` state files under `$XDG_STATE_HOME/omablade/terminal`; the command also falls back to a `script`/FIFO PTY bridge when `tmux` is unavailable.

### Appearance and customization

- **Appearance modes:** **System** (live Omarchy theme), **Dark** and **Light**, plus accent color, interface size, corner radius, font family, default panel height, root widgets and glass/motion presets.
- **Themes:** optional `~/.config/switchblade/theme.toml` overrides, `follow_omarchy`, and named glass presets. See [docs/THEMES.md](docs/THEMES.md).
- **Settings:** General, Search, Appearance, Hotkeys, Clipboard, Extensions and OpenCode tabs; ignored apps/patterns; fallbacks; aliases; Automatic Updates; Hyperkey and hotkey recorder; model defaults.
- **Automation:** control socket CLI (`omablade ctl …`), `switchblade://` deep links ([docs/DEEP-LINKS.md](docs/DEEP-LINKS.md)), and a stdio MCP server (`switchblade mcp`).

## Feature gallery

All screenshots are generated headlessly with demo data.

| | |
| :---: | :---: |
| **Ctrl+K actions** — copy, open, open with, reveal and app lifecycle actions on any row.<br><img src="docs/screenshots/actions.webp" width="430" alt="Omablade actions menu"> | **Clipboard history** — search, preview, pin, transforms and Paste Deck.<br><img src="docs/screenshots/clipboard.webp" width="430" alt="Clipboard history"> |
| **Quicklinks** — built-in engines, custom links and search-engine settings.<br><img src="docs/screenshots/quicklinks.webp" width="430" alt="Quicklinks"> | **Snippets** — keyword search, preview and editing.<br><img src="docs/screenshots/snippets.webp" width="430" alt="Snippets"> |
| **Emoji picker** — search, recent emoji and combinations.<br><img src="docs/screenshots/emoji.webp" width="430" alt="Emoji picker"> | **Timers** — quick starts, pause/reset, add-minute and active timers.<br><img src="docs/screenshots/timers.webp" width="430" alt="Timers"> |
| **Weather** — current conditions, hourly and five-day forecast.<br><img src="docs/screenshots/weather.webp" width="430" alt="Weather"> | **File preview** — inspect text, images, documents and folders inline.<br><img src="docs/screenshots/file-preview.webp" width="430" alt="File preview card"> |
| **Inline terminal** — run `> command` interactively and migrate it with `Ctrl+K`.<br><img src="docs/screenshots/terminal.webp" width="430" alt="Inline terminal card"> | **Appearance settings** — System, Dark or Light, accent, size, radius, font and widgets.<br><img src="docs/screenshots/settings-appearance.webp" width="430" alt="Appearance settings"> |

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

`omablade-ctl doctor` verifies the binary, extensions, daemon, watcher and Omarchy integration. Bootstrap is idempotent and ownership-checked: it never overwrites unmanaged or modified files, preserves unrelated files in `~/.config/switchblade/extensions/omarchy`, and records failures in `~/.local/state/omablade/bootstrap.status` (retrying after an hour or a plugin version change).

<details>
<summary>Bootstrap details, prebuilt verification and manual source setup</summary>

- Prebuilt releases are `omablade-<version>-linux-x64.tar.gz` plus `.sha256`, downloaded from `https://github.com/bteixeira691/omablade/releases/download/omablade-v<version>/` (`OMABLADE_RELEASE_BASE` overrides the base URL). Installs verify the SHA-256 and GitHub build attestation (`gh attestation verify`, signer workflow `bteixeira691/omablade/.github/workflows/omablade-release.yml`).
- `omablade-ctl install` selection order is: `--build` forces a source build; otherwise an executable local `.build/switchblade` is used; otherwise the verified prebuilt release; otherwise a source build with the pinned toolchain. A missing wgpu-native SDK is downloaded into `~/.local/wgpu-native` and verified by SHA-256.
- When Node.js is unavailable, the bundled `fallback.toml` manifest is installed as `switchblade.toml`. Install Node later (`omarchy pkg add nodejs`) and run `node ~/.config/switchblade/extensions/omarchy/sync.js` to refresh the live menu pack. `sync.js` only writes a manifest it owns and whose recorded SHA-256 still matches.
- Extension files (`sync.js`, `watch.js`, `watch.sh`, `run-action`, `switchblade.toml`) are recorded with SHA-256 hashes in `~/.local/state/omablade/extensions.state`; modified or unmanaged copies are preserved.
- Manual Hyprland setup is available with `omablade-ctl setup hyprland`; pass `--omarchy-keybindings` to replace Omarchy's standard submenu shortcuts with Omablade actions. The command lists its plan and does not overwrite unrelated bindings.

</details>

### Development checkout

```sh
git clone https://github.com/bteixeira691/omablade.git ~/omablade
cd ~/omablade
./bin/omablade-ctl install --build
```

`install` links the checkout as the Omarchy plugin and enables it; `--no-plugin` skips that step. If the plugin was installed from git as a clone, remove it first with `omarchy plugin remove io.github.bteixeira691.omablade` — `install` refuses to replace a non-symlink plugin directory.

## Keyboard shortcuts

| Key | Action |
| --- | --- |
| `Alt+Space` | Toggle Omablade (fallback chords: `Alt+Shift+Space`, `Super+Shift+Alt+Space`) |
| `Return` | Run/open the selected row; in the inline terminal, send Enter |
| `Esc` | Close the panel, card or terminal; step back in submenus |
| `↑` / `↓`, `Page Up` / `Page Down`, `Home` / `End` | Move and scroll lists |
| `Tab` / `Shift+Tab` | Complete browser keywords; cycle fields and filters |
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
| `omablade ctl run <command\|app>` | Invoke a command, app or quicklink |
| `omablade ctl mode <mode> [--reveal]` | Switch views (clipboard, emoji, timers, weather, settings, …) |
| `omablade ctl open <switchblade://…>` | Dispatch a deep link |
| `omablade ctl commands` | List view, command and Settings IDs |
| `omablade ctl config list\|get\|set\|reset …` | Read or change settings |
| `omablade ctl quicklinks …` / `snippets …` | Manage quicklinks and snippets |
| `omablade ctl logs [--limit N]` | Tail the in-memory diagnostics ring |
| `omablade ctl ext …` / `import …` / `ai-model …` | Extension, import and AI model operations |

### Updating

Omablade updates from its own GitHub releases (`bteixeira691/omablade`), not from Switchblade's release service. **Settings › General › Automatic Updates** is on by default: the plugin service checks 2 minutes after load and every 6 hours, skips while the panel is open, downloads the verified tarball when a newer `omablade-v<version>` exists, and records the result in `~/.local/state/omablade/update.status`.

```sh
omablade-ctl update          # check and install the latest verified release if newer
omablade-ctl update --check  # report only, change nothing
omablade-ctl update --auto   # the Automatic Updates path
omablade-ctl update --force  # reinstall the latest release
omarchy plugin update io.github.bteixeira691.omablade   # update the plugin code too
```

For a development checkout, pull and rebuild with `./bin/omablade-ctl install --build`. Settings under `~/.config/switchblade` and private data under `~/.local/share/switchblade` are preserved. Automatic Updates can be turned off in Settings or with a `U\t0` row in `~/.config/switchblade/overrides.tsv`.

## Omarchy menu sync and themes

<details>
<summary>How Omarchy menu sync and theme overrides work</summary>

The plugin installs `~/.config/switchblade/extensions/omarchy/sync.js` and a watcher. `sync.js` mirrors `/usr/share/omarchy/default/omarchy/omarchy-menu.jsonc` plus `~/.config/omarchy/extensions/omarchy-menu.jsonc` into `switchblade.toml`, evaluating guards and enumerating dynamic providers (fonts, power profiles, kernels, snapshots, languages) during each sync. A watcher refreshes the pack when Omarchy state changes, with a 60-second fallback. Status and manifest metadata live in `~/.local/state/omablade/menu-sync.status` and are reported by `omablade-ctl doctor`.

Theme overrides live in `~/.config/switchblade/theme.toml`: `appearance`, colors and `follow_omarchy` (`true` layers over the active Omarchy theme; `false` opts out). See [docs/THEMES.md](docs/THEMES.md).

</details>

## Security and privacy

- **No telemetry.** Network requests only occur for features you use: link previews for selected clipboard links (on by default), Weather lookups, online GIF search when you add KLIPPY/GIPHY credentials, AI chat/translate through your configured OpenCode server, and GitHub release checks when Automatic Updates is enabled. The upstream Switchblade release updater is not used by Omablade builds.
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

The table below is the **median of 3 runs** of a local release-mode build of Omablade 0.1.4 with the inline-terminal branch (Blood 0.0.28):

**Environment:** Linux `7.3.10-6-omarchy`, x86_64, AMD Ryzen 5 3500U (8 threads), AMD Radeon Vega Mobile Gfx, Omarchy 4.6.3, Blood 0.0.28.

Binary size: **22.6 MiB (23,674,496 B)** (`stat -c %s .build/switchblade`).

| Benchmark metric | Median | Unit |
| --- | ---: | --- |
| `summon_p50_us` | 182 | µs |
| `root_14q_sum_us` | 5,612 | µs |
| `root_empty_us` | 2 | µs |
| `root_run_us` | 388 | µs |
| `root_safr_us` | 591 | µs |
| `root_smac_us` | 530 | µs |
| `calc_ns` | 1,313 | ns |
| `convert_ns` | 1,516 | ns |
| `emoji_ns` | 17,243 | ns |
| `root_encode_ns` | 12,844 | ns |
| `arrow_step_ns` | 10,266 | ns |
| `hl_encode_ns` | 31,558 | ns |
| `present_100x_us` | 3,359 | µs |

Results are machine-specific and are not a comparison against Raycast, oma-cast or any other launcher. Rerun `--bench-json` on your machine to compare. Additional built-in checks:

```sh
./.build/switchblade --motion-trace      # spring/scroll motion audits
./.build/switchblade --demo --bench-screens-json   # per-screen interaction benchmark
./.build/switchblade --doctor            # platform, icon and catalog diagnostics
```

## Documentation

Upstream and project documentation:

- [Architecture](docs/ARCHITECTURE.md) · [Themes](docs/THEMES.md) · [Extensions](docs/EXTENSIONS.md) · [Plugins](docs/PLUGINS.md) · [Deep links](docs/DEEP-LINKS.md) · [Control socket](docs/CONTROL.md) · [Syncing settings](docs/SYNC.md) · [Simulation](docs/SIMULATION.md) · [Hot reload](docs/hot-reload.md) · [Migrating from Raycast](docs/MIGRATING-FROM-RAYCAST.md)

### Development and tests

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

## Credits and license

Omablade is a fork of [Switchblade](https://github.com/anomalyco/switchblade) by Anomaly, used under the [MIT License](LICENSE). Switchblade is written in [Blood](https://github.com/anomalyco/blood). Omarchy is a separate project; Omablade is not affiliated with or endorsed by the Omarchy project.

The MIT license applies to all code in this repository, including the Omarchy integration, extension pack, plugin files and screenshots.
