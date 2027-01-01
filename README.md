# Omablade

![Omablade — the Omarchy launcher](preview.png)

**Omablade** is an Omarchy-first search launcher for Omarchy 4: apps, files, clipboard history, quick calculations and every Omarchy menu action in one keyboard-first palette, themed live from your active Omarchy theme. It is a fork of [Switchblade](https://github.com/anomalyco/switchblade), packaged as an Omarchy plugin whose service installs the verified prebuilt launcher and menu pack automatically on first load.

Press **Alt+Space** (or the chord `omablade-ctl setup hyprland` installs, or click the Omablade bar icon) to open apps, search files, use clipboard history, run quick calculations, and trigger Omarchy actions without leaving the palette.

## Why Omablade on Omarchy

- **Matches your Omarchy theme.** With Appearance set to **System** (the default), Omablade reads `~/.config/switchblade/theme.toml` when present, otherwise the active Omarchy theme's `switchblade.toml` (preferred) or `colors.toml`, plus the `[menu]` section of `shell.toml` — the same tokens Omarchy's Super+Space menu uses. Background, text colour, selected-row text and accent, selection and panel opacity, and the glass/rim all follow the active theme. Run `omarchy theme set <name>` (or change the theme from the Omarchy menu) and the next time Omablade opens it matches the new theme.
- **Omarchy menu actions, searchable.** The extension pack mirrors Omarchy's menu (`/usr/share/omarchy/default/omarchy/omarchy-menu.jsonc` plus `~/.config/omarchy/extensions/omarchy-menu.jsonc`) into Omablade: themes, backgrounds, fonts, bar and window controls, power profiles, snapshots, kernels, screen capture and more. Guards and checkmarks are evaluated live, and dynamic providers (fonts, power profiles, kernels, snapshots, languages) are enumerated during each sync; a watcher refreshes them when Omarchy state changes (plus a 60-second fallback), so submenus and checkmarks stay current. Type what you want — for example `theme`, `background`, `bar`, or `appearance`.
- **Alt+Space launcher, Omarchy menu on Super+Space.** The two shortcuts coexist. Omablade prefers Alt+Space; Super+Space stays Omarchy's own menu. Stock Omarchy binds Alt+Space to dictation when a dictation backend is installed, so setup falls back to Alt+Shift+Space and then Super+Shift+Alt+Space when needed. The plugin bootstrap automatically applies these bindings and replaces Omarchy's standard submenu shortcuts (`Super+Ctrl+C` Capture, `Super+Ctrl+O` Toggle, `Super+Ctrl+H` Hardware, `Super+Ctrl+T` / `Super+Shift+Ctrl+Space` Theme, `Super+Escape` System, `Super+Ctrl+V` Clipboard, `Super+Ctrl+E` Emoji) with Omablade actions while keeping the same chords; Hyprland binds use Omarchy global shortcuts (`hl.dsp.global("omablade:...")`) registered by the loaded Omablade plugin, like omacast, and add a layer blur rule for Glassy Windows. Custom conflicting bindings are left untouched. `omablade-ctl setup hyprland --omarchy-keybindings` remains available to run it explicitly.
- **Bar widget, panel wrapper and app entry.** The Omarchy plugin adds a bar button, a managed panel wrapper (`OmabladePanel.qml`, toggled with `omarchy-shell shell toggle io.github.bteixeira691.omablade`), and starts its background daemon and menu watcher at shell startup. It also installs a managed `omablade.desktop` app entry and a managed Omablade entry in Omarchy's Super+Space menu, so Omablade appears in application search and the menu; see [Add Omablade to Omarchy's Super+Space menu](#add-omablade-to-omarchys-super-space-menu).
- **Search any installed browser.** Type `firefox` and press `Tab` to enter Firefox search (type `fire` first and press `Tab` to complete `firefox`), then type the query and press `Tab`; `chrome` / `google chrome`, `chromium`, and `edge` work the same way (also `brave`, `zen`, `librewolf`, `epiphany`, …). You can also type `firefox: niri config` or `firefox niri config` directly. Matching covers installed browsers from the application catalog. Configure the engine in **Settings › Search › Web Search** (URL template with `{query}`; defaults to the `g` quicklink / Google).
- **Everything from Switchblade.** App and file search, clipboard history, snippets, quicklinks, emoji, windows, calculations/unit conversions, and a fully themeable interface.
- **Inline terminal.** Type `> htop` (or any command) in the launcher and press Return to run it interactively in an inline PTY terminal. Press `Ctrl+K` to migrate the live session (process and scrollback) into a terminal window, or choose **Open in Terminal** from the `Ctrl+K` actions menu. `Esc` closes the inline card.
- **Snippet auto-expansion (opt-in on Linux).** Create snippets under Snippets, then enable **Settings › General › Auto-Expand Snippets**. Linux reads keyboard events from `/dev/input/event*` (add your user to the `input` group and log in again) and injects the replacement through `wtype` or `ydotool`; the toggle reports when access is missing instead of silently doing nothing.
- **Omarchy icons.** Omarchy menu entries keep Omarchy's own Nerd Font glyph icons (including Development languages and provider rows), so a Nerd Font (installed with Omarchy) renders them; entries without a glyph fall back to Switchblade's built-in icon catalog.

## Requirements

- **Omarchy** with Hyprland (tested on current Omarchy 4.x).
- **Build tools:** Clang, `lld`, `pkg-config`, and the Linux libraries listed below. On Arch/Omarchy:

  ```sh
  sudo pacman -S --needed base-devel clang lld pkgconf curl unzip \
    wayland-protocols wayland libxkbcommon libxkbcommon-x11 \
    libx11 libxcb freetype2 harfbuzz fontconfig cairo libpng \
    vulkan-headers
  ```

  Build tools are only needed for source builds; the marketplace plugin bootstrap and `omablade-ctl install` prefer the verified prebuilt release. Linux needs glibc 2.38 or newer. Source builds use the pinned Blood 0.0.28 compiler and standard library from `scripts/toolchain.sh`; run `./scripts/install-toolchain.sh` once before `./scripts/style-lint.sh` or `./scripts/build-linux.sh` (the `omablade-ctl install --build` path runs it automatically). The locked dependency list for Linux builds is mirrored in `.github/workflows/release.yml` and `.github/workflows/omablade-release.yml`.
- **wgpu-native SDK** at `/usr/local` or `~/.local/wgpu-native` (`include/webgpu/webgpu.h` and `lib/libwgpu_native.a`), or pointed to by `WGPU_NATIVE_PREFIX`. If it is missing, `omablade-ctl install` (or a source-build fallback during plugin bootstrap) downloads the pinned `wgpu-linux-x86_64` release into `~/.local/wgpu-native` with `curl` and `unzip` and verifies its SHA-256.
- **Node.js** (optional; needed for live menu refresh). Initial install does not require Node: when Node is absent and no verified managed manifest exists, `omablade-ctl install` and the plugin bootstrap install the bundled `fallback.toml` as `switchblade.toml`. Node is required to regenerate the live Omarchy menu pack with dynamic providers, guards and checkmarks; `jq` is optional. Install Node later (for example `omarchy pkg add nodejs` or `sudo pacman -S --needed nodejs`) and run `node ~/.config/switchblade/extensions/omarchy/sync.js` to refresh the menu. `sync.js` only writes `switchblade.toml` when the extension receipt exists for that directory and the manifest is absent or matches its recorded SHA-256; a missing/mismatched receipt, unowned directory, or modified manifest makes it exit with an error instead of overwriting. Sync records its result in `~/.local/state/omablade/menu-sync.status`. It uses Omarchy's menu model at `/usr/share/omarchy/shell/plugins/menu/MenuModel.js`; override the root with `OMARCHY_PATH` if needed. After installing Node, re-run `omablade-ctl install` (or log out and back in so the plugin bootstrap starts the menu watcher); running `sync.js` manually refreshes the menu once but does not start the 60-second watcher.

## Install on Omarchy

Requires Omarchy 4 (Lua-configured Hyprland, `omarchy-shell`). One command installs and enables the plugin from GitHub (the Omarchy marketplace **Install** button runs the same command):

```sh
omarchy plugin add https://github.com/bteixeira691/omablade.git --enable
```

**No manual terminal setup is required.** After the plugin loads, the launcher is usable in a few steps:

1. Omarchy clones the plugin into `~/.config/omarchy/plugins/io.github.bteixeira691.omablade` and enables it; the Omablade bar button appears immediately.
2. `Service.qml` runs `omablade-ctl --bootstrap` on first load, which installs the launcher, menu pack, CLI link, desktop entry and background daemon (details below).
3. Click the Omablade bar icon (or press **Alt+Space** once bound) to open the launcher. Type `theme`, `background`, `bar` or `appearance` to search Omarchy menu actions.
4. Optional: the bootstrap automatically binds **Alt+Space** and the standard Omarchy submenu shortcuts when they are free (Super+Space stays Omarchy's menu). You can rerun integration explicitly with `omablade-ctl setup hyprland --omarchy-keybindings`.
5. Verify the install with `omablade-ctl doctor`.

**What the bootstrap installs.** `omablade-ctl --bootstrap` automatically:

- installs the native launcher at `~/.local/bin/omablade` from the verified prebuilt release (reusing an executable `.build/switchblade`, or falling back to a source build only when the prebuilt is unavailable and the build prerequisites are present);
- installs the Omarchy extension pack into `~/.config/switchblade/extensions/omarchy`, using the bundled `fallback.toml` manifest when Node.js is absent;
- links `omablade-ctl` into `~/.local/bin`, installs the managed `~/.local/share/applications/omablade.desktop` entry, and starts the daemon and menu watcher.

The bootstrap is idempotent and safe: later shell starts skip downloads, builds and rewrites of up-to-date files; it never overwrites unmanaged or modified files, and preserves unrelated files in `~/.config/switchblade/extensions/omarchy`. A failed install is recorded in `~/.local/state/omablade/bootstrap.status` and paused for an hour (or until the plugin version changes) instead of retrying on every shell start.

The bar widget, panel wrapper and `omablade.desktop` app entry work immediately after enabling the plugin. The bootstrap also adds the Omablade Hyprland keymaps and a managed Omarchy menu entry when safe. If you prefer to configure Hyprland manually, run `omablade-ctl setup hyprland` (or `--omarchy-keybindings`) after resolving any reported conflicts. `omablade-ctl doctor` verifies the installed pieces and integration status.

`omablade-ctl install` remains available for development checkouts and manual installs. It uses the same binary and extension ownership rules, preferring a verified prebuilt release: `omablade-<VERSION>-linux-x64.tar.gz` and its `.sha256` from the GitHub release tagged `omablade-v<VERSION>` (base URL `https://github.com/bteixeira691/omablade/releases/download`, overridden by `OMABLADE_RELEASE_BASE`). Selection order is: `--build` forces a source build; otherwise an executable local `.build/switchblade` is used; otherwise the verified prebuilt release; otherwise it falls back to a source build with the pinned Blood toolchain (first source build installs the toolchain and, when missing, the pinned wgpu-native SDK). The prebuilt archive checksum, contents and reported version are verified before use. `.github/workflows/omablade-release.yml` builds and publishes these assets on `omablade-v*` tags, and `scripts/package-omablade-linux.sh <executable> <output-dir>` creates the tarball and checksum locally. `install` installs `~/.local/bin/omablade`, records its release and SHA-256 in `~/.local/state/omablade/install.state`, links `omablade-ctl` into `~/.local/bin`, and enables the plugin; `--no-plugin` skips plugin linking and enablement. It refuses to overwrite an unmanaged or modified `~/.local/bin/omablade` and keeps the previous managed binary in `~/.local/state/omablade/previous-omablade` during upgrades; `uninstall` removes the binary only when it still matches that record. When those keys are absent from `overrides.tsv`, it also seeds the Omarchy defaults `corner_radius = omarchy` and `font_family = omarchy` through the installed binary's config command; explicitly configured values are preserved.

`install` and the plugin bootstrap also record their extension files (`sync.js`, `watch.js`, `watch.sh`, `run-action`, and `switchblade.toml` once generated) with SHA-256 hashes in `~/.local/state/omablade/extensions.state`. When Node is available, they run `sync.js` to generate the live `switchblade.toml`; when Node is absent, they install the bundled `fallback.toml` as `switchblade.toml` (or preserve an existing verified managed manifest) and record a `source=fallback` menu-sync status. They refuse to overwrite an existing extension file that is unmanaged or whose hash no longer matches the receipt, and never delete the whole `~/.config/switchblade/extensions/omarchy` directory; unrelated files there are preserved. If you have old Omablade/Switchblade extension files from before receipts existed (no `extensions.state`), both refuse to touch them: move `~/.config/switchblade/extensions/omarchy` aside or remove it, then run `omablade-ctl install` (or remove the bootstrap status file to retry).

`omablade-ctl setup hyprland` is optional and lists what it will change before asking. It writes `~/.config/hypr/omablade.lua` with the first free chord from `Alt+Space`, `Alt+Shift+Space`, and `Super+Shift+Alt+Space`, and appends one `require("hypr.omablade")` line to `~/.config/hypr/hyprland.lua`; it never edits Omarchy's own files. Conflicts are checked with `omarchy menu keybindings --print` when available, falling back to a grep of `~/.config/hypr`; an existing Omablade binding in `omablade.lua` or a legacy `-- omablade` block counts as free. Stock Omarchy binds `Alt+Space` to dictation when a dictation backend is installed, so setup automatically picks `Alt+Shift+Space` (or the next free chord) instead of failing; if all three candidates are taken it stops and lists them. To use another key, edit `omablade.lua`; setup never overwrites or rewrites one that already exists, and migrates old `-- omablade` blocks out of `bindings.lua`/`autostart.lua`. When the Omarchy plugin is enabled the plugin service bootstraps and starts the daemon and menu watcher at login, so `omablade.lua` contains only the binding; when the plugin is not enabled (or setup is run with `--no-plugin`) setup adds `exec_on_start` lines for the daemon and watcher so standalone use keeps working. Pass `--yes` to skip the confirmation. `omablade-ctl doctor` reports the detected chord and whether the plugin service manages startup, and `omablade ctl status` reports `summon_hotkey_bound: true` when Hyprland's `omablade.lua` or legacy `bindings.lua` contains an Omablade binding. With `--omarchy-keybindings`, setup also writes `o.rebind` shortcuts for the standard Omarchy submenu chords: `Super+Ctrl+C` (Capture menu), `Super+Ctrl+O` (Toggle menu), `Super+Ctrl+H` (Hardware menu), `Super+Ctrl+T` and `Super+Shift+Ctrl+Space` (Theme), `Super+Escape` (System menu), `Super+Ctrl+V` (Clipboard), and `Super+Ctrl+E` (Emoji). Capture, Toggle, Hardware, Theme and System open Omablade's mirrored Omarchy actions; Clipboard and Emoji open Omablade's native views; Omarchy's stock Super+Space menu stays untouched. Stock Omarchy submenu bindings are accepted as the expected replacements, while any other conflicting binding stops setup before writing; default setup without the flag still writes only the single toggle binding.

The widget shows a Nerd Font magnifier glyph (`U+F002`) in the bar. Left-click toggles Omablade. The plugin also ships the `OmabladePanel.qml` panel wrapper, which opens the daemon hidden, calls `ctl show`/`ctl hide` through the helper's internal `--show`/`--hide` flags, and follows native visibility changes; toggle it with `omarchy-shell shell toggle io.github.bteixeira691.omablade`.

### Add Omablade to Omarchy's Super+Space menu

The bootstrap installs `omablade.desktop`, so Omablade is already searchable as an application. It also adds a managed `trigger.omablade` entry to `~/.config/omarchy/extensions/omarchy-menu.jsonc` (Omarchy hot-reloads it on save); existing entries and comments are preserved, and a file that cannot be safely merged is left untouched. Omablade never edits Omarchy's own system menu files. If you want to add it manually, use this block:

```jsonc
{
  "trigger.omablade": {
    "icon": "\uf002",
    "label": "Omablade",
    "action": "omarchy-shell shell toggle io.github.bteixeira691.omablade"
  }
}
```

### From a development checkout

```sh
git clone https://github.com/bteixeira691/omablade.git ~/omablade
cd ~/omablade
./bin/omablade-ctl install --build
./bin/omablade-ctl setup hyprland
```

`install` links the checkout into `~/.config/omarchy/plugins/io.github.bteixeira691.omablade`, enables the plugin, and links `omablade-ctl` into `~/.local/bin`. The bar widget and service need the plugin installed in `~/.config/omarchy/plugins`; `--no-plugin` skips that step. On Omarchy, run `omarchy plugin list --json` to verify the plugin is enabled. Use `--build` to compile this checkout instead of reusing `.build/switchblade` or the prebuilt release. If the git-managed plugin is already installed as a clone, remove it first with `omarchy plugin remove io.github.bteixeira691.omablade`; `install` refuses to replace a non-symlink plugin directory.

## Themes and appearance

Omablade has three appearance modes in **Settings → Appearance**: **System**, **Dark**, **Light**.

- **System** on Omarchy: uses the active Omarchy theme. It reads `~/.config/switchblade/theme.toml` when present; otherwise it reads the active theme's `switchblade.toml` (preferred) or `colors.toml` from `$XDG_STATE_HOME/omarchy/current/theme` (falling back to `$XDG_CONFIG_HOME/omarchy/current/theme`). The panel background comes from `[menu] background` / `background-alpha`, text from `[menu] text`, selected-row text from `[menu] selected-text`, and selected-row fill/rim from `[menu] selected-background` / `selected-background-alpha` / `selected-border-alpha`. Missing `[menu]` tokens fall back to `colors.toml` and Omablade's built-in palette.
- **Dark** / **Light**: use Omablade's built-in palettes and ignore Omarchy's colors unless `theme.toml` overrides them or sets `follow_omarchy = true`.
- **Overrides**: optional `~/.config/switchblade/theme.toml` can set `appearance`, colors, and `follow_omarchy` (`true` layers over the active Omarchy theme; `false` opts out). See [docs/THEMES.md](docs/THEMES.md).
- **Live changes**: Omablade re-reads `theme.toml`, the active Omarchy theme's `switchblade.toml` / `colors.toml`, and `shell.toml` on every summon (and when the host reports an appearance change), so changing themes takes effect the next time Omablade opens — no restart is needed.

The launcher and theme sync only read theme and menu files and never write to Omarchy's theme or menu files. `omablade-ctl install` links or installs the shell plugin under `~/.config/omarchy/plugins/io.github.bteixeira691.omablade` (removed by `omablade-ctl uninstall`), and the plugin service bootstraps the managed launcher, extension pack and `~/.local/share/applications/omablade.desktop`.

## Usage

| Action | Key / command |
| --- | --- |
| Toggle launcher | `Alt+Space` (or the setup fallback chord) or `omablade --toggle` |
| Omarchy submenu shortcuts (opt-in) | `Super+Ctrl+C` Capture, `Super+Ctrl+O` Toggle, `Super+Ctrl+H` Hardware, `Super+Ctrl+T` / `Super+Shift+Ctrl+Space` Theme, `Super+Escape` System, `Super+Ctrl+V` Clipboard, `Super+Ctrl+E` Emoji (same chords as Omarchy; `Super+Space` stays Omarchy's menu) |
| Search in a browser | `firefox: niri config` (also `chrome:`, `chromium:`, `brave:`, `edge:`, `zen:`, `librewolf:`, …) |
| Toggle from bar | Click the Omablade button |
| Toggle panel from shell | `omarchy-shell shell toggle io.github.bteixeira691.omablade` |
| Start hidden/background process | `omablade --background` |
| Control socket | `omablade ctl status`, `omablade ctl show`, `omablade ctl inspect`, `omablade ctl quit` |
| Open settings | Type `settings` in Omablade or open the gear icon |
| Omarchy menu in Omablade | Type `theme`, `background`, `bar`, `appearance`, `power`, … |

Press `Esc` to close (in an Omarchy submenu it clears the query first and then steps up one level), `Up`/`Down` to move, `Return` to run/open, `Tab`/`Shift+Tab` for actions, and `Cmd/Ctrl+K` for the action panel. Press `Backspace` on an empty query to leave an Omarchy submenu.

> **Note:** Omablade is a launcher, not an Omarchy menu replacement. Super+Space still opens Omarchy's own menu. Use Omablade if you prefer a search-first launcher with the same theme and actions.

## AI Chat (OpenCode)

Ask AI and Chat use a local or remote OpenCode server. To manage the local background server (`opencode serve --service`) from the terminal:

```sh
omablade-ctl opencode status   # prints the URL, or "stopped" and exits non-zero
omablade-ctl opencode start    # starts the local server
omablade-ctl opencode stop     # stops the local server
```

It uses the `opencode` CLI on `PATH` (or `~/.opencode/bin`, `~/.local/bin`, `/opt/homebrew/bin`, `/usr/local/bin`, `/usr/bin`), preferring `opencode service start|stop|status` and falling back to `opencode serve --service` when that subcommand is unavailable. If the CLI is missing it prints the install location and the Settings › OpenCode remote-server alternative.

When Chat has no authenticated provider (`No models available`), the empty state names the exact next step, `opencode auth login`, instead of opening opencode.ai after a local CLI install. Press **Return** to launch `opencode auth login` in a terminal (CLI install), open OpenCode Desktop (app install), or copy the command (remote/custom server). **⌘M** opens the searchable model picker and refreshes the live catalog; with no models, **Return** in the picker runs the same connect-provider action, and once a provider is authenticated the picker lists its models and variants. The same connect action is available from **⌘K → Connect Provider**, and **Settings › OpenCode** keeps the server URL, password and default model controls.

## Updating

Omablade updates itself from its own GitHub releases (`bteixeira691/omablade`), not from the Switchblade release service.

Automatic updates are on by default (**Settings → General → Automatic Updates**). While the Omarchy shell is running, the plugin service checks `https://api.github.com/repos/bteixeira691/omablade/releases/latest` two minutes after load and then every six hours. When a newer `omablade-v<version>` release exists, it downloads `omablade-<version>-linux-x64.tar.gz`, verifies the `.sha256` and GitHub build attestation, installs `~/.local/bin/omablade`, and restarts the daemon. It skips the check while Omablade is open and leaves the current binary in place if the check or verification fails. The last result is written to `~/.local/state/omablade/update.status`.

Run the update path manually whenever you want:

```sh
omablade-ctl update          # check GitHub and install the latest release if newer
omablade-ctl update --check  # report only, change nothing
omablade-ctl update --auto   # run the Automatic Updates path (respects the setting)
omablade-ctl update --force  # reinstall the latest release even if already current
```

To update the plugin code itself as well, run:

```sh
omarchy plugin update io.github.bteixeira691.omablade
```

The updated plugin's service bootstrap detects a changed release or extension pack on the next shell start and installs the matching verified prebuilt release automatically; run `omablade-ctl install` to install the version in the plugin checkout immediately.

For a development checkout:

```sh
cd ~/omablade
git pull
./bin/omablade-ctl install --build
```

`install` replaces the binary, refreshes the extension pack, restarts an existing Omablade daemon so the installed binary is loaded, and enables the plugin. Without `--build`, `install` uses an executable local `.build/switchblade` if present, then the verified prebuilt release, then a source build; pass `--build` to force a source build, for example in a development checkout or to avoid reusing a stale ignored `.build/switchblade` from an earlier build. Your settings under `~/.config/switchblade` and private data (usage history, clipboard history and caches) under `~/.local/share/switchblade` are preserved. If `overrides.tsv` has no `corner_radius` or `font_family` row, `install` seeds `corner_radius = omarchy` and `font_family = omarchy` so the launcher follows Omarchy's corners and monospace font; existing rows are never overwritten.

### Menu sync status

`sync.js` records its last result in `~/.local/state/omablade/menu-sync.status`. `omablade-ctl doctor` reports the sync status, source, age, manifest bytes, `trimmed` flag (1 means the manifest exceeded the 240 KiB cap and provider rows were trimmed to fit Linux's 256 KiB loader limit) and last error. If the status is stale or failed, install Node (for example `omarchy pkg add nodejs`) and run:

```sh
node ~/.config/switchblade/extensions/omarchy/sync.js
```

When Node is absent, `install` and the plugin bootstrap install the bundled `fallback.toml` as the menu manifest (or preserve an existing verified managed manifest) and record `source=fallback`; the live menu refreshes again once Node is installed and the sync runs. After installing Node, log out and back in (or rerun `omablade-ctl install`) to start the watcher.

Validate the plugin before publishing:

```sh
./scripts/validate-plugin.sh
```

## Removal

```sh
omablade-ctl uninstall      # asks to remove the hotkey, then runs: omarchy plugin remove io.github.bteixeira691.omablade
```

It stops the managed daemon and watcher (an unowned or modified extension leaves its own watcher running), offers to remove `~/.config/hypr/omablade.lua` and its `require("hypr.omablade")` line (pass `--yes` to skip the prompt), removes the plugin, the `~/.local/bin/omablade-ctl` link, and the managed desktop entry. It removes `~/.local/bin/omablade` only when it still matches the SHA-256 recorded in `install.state`. Extension files are removed only when listed in `extensions.state` and still matching their recorded hash; modified copies, symlinks, and unrelated files are kept, and `~/.config/switchblade/extensions/omarchy` is removed only if it becomes empty. Your other Omablade settings under `~/.config/switchblade` and private data under `~/.local/share/switchblade` are kept. Prefer `omablade-ctl uninstall`; removing the plugin directly with `omarchy plugin remove` only unloads the shell plugin and leaves the managed binary, CLI link, extension pack and desktop entry for manual cleanup (or uninstall it first).

Or remove it by hand:

```sh
omablade ctl quit 2>/dev/null || true
omarchy plugin remove io.github.bteixeira691.omablade --yes
rm -rf ~/.config/omarchy/plugins/io.github.bteixeira691.omablade
rm -f ~/.local/bin/omablade-ctl ~/.local/bin/omablade
rm -f ~/.local/share/applications/omablade.desktop   # only if X-Omablade-Managed=true
# Remove only the owned files (sync.js, watch.js, watch.sh, run-action, switchblade.toml)
# from ~/.config/switchblade/extensions/omarchy, then remove ~/.local/state/omablade.
# Delete ~/.config/hypr/omablade.lua and the require("hypr.omablade") line
# in ~/.config/hypr/hyprland.lua, then:
pkill -f 'switchblade-omarchy-watch|extensions/omarchy/watch' 2>/dev/null || true
hyprctl reload
```

`omablade-ctl uninstall` removes `install.state`, `previous-omablade`, `extensions.state`, `menu-sync.status`, `integration.state`, `bootstrap.status`, `bootstrap.lock`, and an empty `~/.local/state/omablade` when it completes cleanly; remove anything left there (for example after an unowned or modified extension) by hand. Inspect `~/.local/bin/omablade` and `~/.config/switchblade/extensions/omarchy` for anything it kept and delete what you want to discard by hand. Your config stays until you delete it under `~/.config/switchblade`, and your private data (clipboard history, usage, caches) stays until you delete it under `~/.local/share/switchblade` (or `$SWITCHBLADE_HOME/config` and `$SWITCHBLADE_HOME/share`).

## Security and privacy

- **No telemetry; local-first.** Omablade does not include analytics or telemetry. Network requests are made only by optional features: rich link previews for a selected link in Clipboard History (on by default; Settings › Clipboard › Link Previews), Weather lookups for a configured city, online GIF search when you add KLIPY/GIPHY credentials, Ask AI/Translate through your configured OpenCode server (including any file or screen attachments you send), and Omablade release checks at `api.github.com` when Automatic Updates is enabled. The built-in Switchblade release-channel updater is not used by Omablade builds.
- **Clipboard and history** live in private `0600` files under `~/.local/share/switchblade` (or `$SWITCHBLADE_HOME/share`), readable only by your user, and password managers are skipped by default.
- **Omarchy integration is read-only for theme and menu state.** Theme and menu sync read `~/.local/state/omarchy/current/theme` and Omarchy's menu files; theme/font/menu actions are executed by Omarchy's own `omarchy-*` commands only when you explicitly run them from the launcher.
- **No auto-overwrite of configuration.** `omablade-ctl setup hyprland` lists its plan and asks before writing `~/.config/hypr/omablade.lua` and appending `require("hypr.omablade")` to `hyprland.lua`; it never overwrites an existing `omablade.lua`, treats an existing Omablade binding as free, and chooses the first free candidate (`Alt+Space`, `Alt+Shift+Space`, `Super+Shift+Alt+Space`) rather than failing on Omarchy dictation's `Alt+Space` bind. During plugin bootstrap the same integration runs automatically without prompting only when existing files are compatible and every required chord is free; custom conflicts leave Hyprland untouched and are reported by `omablade-ctl doctor`. With `--omarchy-keybindings` it also replaces the standard Omarchy submenu shortcuts only after checking each chord against custom bindings (stock Omarchy submenu bindings are the expected replacements) and refuses to write anything on a conflict. The Omarchy menu entry is a managed `trigger.omablade` block in the user extension file; existing entries/comments are preserved and files that cannot be safely merged are left untouched. `omablade-ctl uninstall` asks before removing the hotkey and removes the managed menu entry.
- **Plugin files.** Omarchy plugin QML runs unsandboxed in `omarchy-shell`; inspect `BarWidget.qml`, `Service.qml`, `OmabladePanel.qml`, `bin/omablade-ctl` and this repository before installing. On load the service runs `omablade-ctl --bootstrap` without `sudo`: it installs/reuses the managed `~/.local/bin/omablade` binary and extension pack (refusing unmanaged or modified files), links `omablade-ctl`, manages one marked `~/.local/share/applications/omablade.desktop` entry, starts the daemon and menu watcher, and adds safe Hyprland keymaps plus the managed Omarchy user-menu entry when no custom conflict exists. It never edits Omarchy's system files; the explicit `setup hyprland` command remains available and asks before changing Hyprland config.
- **No secrets in the repository.** No API keys, credentials or personal paths are committed; the preview image is a static branding/demo render.

## Development and tests

Omablade follows the upstream Switchblade tree (written in [Blood](https://github.com/anomalyco/blood)):

```sh
./scripts/install-toolchain.sh
./scripts/style-lint.sh
./scripts/test.sh src/ui/omarchy_theme_tests.blood src/ui/custom_theme_tests.blood src/settings/appearance_tests.blood src/extensions/ext_menu_tests.blood src/extensions/ext_manifest_tests.blood src/extensions/ext_icons_tests.blood
./scripts/test-omablade-ctl.sh
./scripts/build-linux.sh
./scripts/validate-plugin.sh
./.build/switchblade            # or ./.build/switchblade --background
```

`./scripts/run.sh` is the macOS app launcher; on Linux run `.build/switchblade` directly.

Headless UI previews (no focus stealing):

```sh
./.build/switchblade --demo --headless-daemon --socket /tmp/sb.sock &
./.build/switchblade ctl --socket /tmp/sb.sock screenshot /tmp/sb.png
./.build/switchblade --demo --headless-mode settings --settings-tab appearance --headless-render /tmp/settings.png
```

The full upstream docs remain in [docs/](docs): [architecture](docs/ARCHITECTURE.md), [extensions](docs/EXTENSIONS.md), [plugins](docs/PLUGINS.md), [deep links](docs/DEEP-LINKS.md), [syncing settings](docs/SYNC.md), [themes](docs/THEMES.md).

## Benchmarks

`--bench-json` runs the deterministic, headless benchmark suite (no window) and prints JSON. These numbers are the median of 3 runs of a release build:

```sh
./.build/switchblade --bench-json
```

**Environment:** Linux 7.3.10-6-omarchy, x86_64, AMD Ryzen 5 3500U (8 threads), AMD Radeon Vega (Raven 2), Omarchy 4.6.3-1, Blood 0.0.26, commit `0b6598ad9` (snapshot before the Blood 0.0.27/upstream sync; rerun `./.build/switchblade --bench-json` on current HEAD to refresh).

| Metric | Median | Unit |
| --- | ---: | --- |
| Binary size | 19.7 MiB (20,696,568 B) | — |
| `summon_p50_us` | 273 | µs |
| `root_14q_sum_us` | 12,198 | µs |
| `root_empty_us` | 2 | µs |
| `root_run_us` | 576 | µs |
| `root_safr_us` | 1,715 | µs |
| `root_smac_us` | 1,847 | µs |
| `calc_ns` | 1,405 | ns |
| `convert_ns` | 1,359 | ns |
| `emoji_ns` | 16,918 | ns |
| `root_encode_ns` | 28,242 | ns |
| `arrow_step_ns` | 32,733 | ns |
| `hl_encode_ns` | 140,550 | ns |
| `present_100x_us` | 4,047 | µs |

These results are machine-specific (laptop CPU, offscreen renderer) and are not a comparison against Raycast, oma-cast, or any other launcher.

## Credits and license

Omablade is a fork of [Switchblade](https://github.com/anomalyco/switchblade) by Anomaly, used under the [MIT License](LICENSE). Switchblade is written in [Blood](https://github.com/anomalyco/blood). Omarchy is a separate project; Omablade is not affiliated with or endorsed by the Omarchy project.

The MIT license applies to all code in this repository, including the Omarchy integration, extension pack and plugin files.
