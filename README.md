# Omablade

![Omablade — the Omarchy launcher](preview.png)

Omablade is an **Omarchy-first launcher** for Linux: a fork of [Switchblade](https://github.com/anomalyco/switchblade) that looks and feels like part of Omarchy. It follows the active Omarchy theme, surfaces the Omarchy menu inside a fast search palette, and integrates with Omarchy's bar, Super+Space menu and Hyprland keybindings.

Press **Alt+Space** (or click the Omablade bar icon) to open apps, search files, use clipboard history, run quick calculations, and trigger Omarchy actions without leaving the palette.

## Why Omablade on Omarchy

- **Matches your Omarchy theme.** With Appearance set to **System** (the default), Omablade reads `~/.local/state/omarchy/current/theme/colors.toml` and the `[menu]` section of `shell.toml` — the same tokens Omarchy's Super+Space menu uses. Background, text colour, selected-row text and accent, selection and panel opacity, and the glass/rim all follow the active theme. Run `omarchy theme set <name>` (or change the theme from the Omarchy menu) and the next time Omablade opens it matches the new theme.
- **Omarchy menu actions, searchable.** The extension pack mirrors Omarchy's menu (`/usr/share/omarchy/default/omarchy/omarchy-menu.jsonc` plus `~/.config/omarchy/extensions/omarchy-menu.jsonc`) into Omablade: themes, backgrounds, fonts, bar and window controls, power profiles, snapshots, kernels, screen capture and more. Guards and checkmarks are evaluated live, and dynamic providers (fonts, power profiles, kernels, snapshots, languages) are enumerated during each sync; a watcher refreshes them when Omarchy state changes (plus a 60-second fallback), so submenus and checkmarks stay current. Type what you want — for example `theme`, `background`, `bar`, or `appearance`.
- **Alt+Space launcher, Omarchy menu on Super+Space.** The two shortcuts coexist. Omablade defaults to Alt+Space; Super+Space stays Omarchy's own menu.
- **Bar widget + Super+Space entry.** The Omarchy plugin adds a bar button that toggles Omablade, starts its background daemon at shell startup, and registers a managed Omablade entry so you can also find it from Super+Space.
- **Everything from Switchblade.** App and file search, clipboard history, snippets, quicklinks, emoji, windows, calculations/unit conversions, and a fully themeable interface.

## Requirements

- **Omarchy** with Hyprland (tested on current Omarchy 4.x).
- **Build tools:** Clang, `lld`, `pkg-config`, and the Linux libraries listed below. On Arch/Omarchy:

  ```sh
  sudo pacman -S --needed base-devel clang lld pkgconf curl unzip \
    wayland-protocols wayland libxkbcommon libxkbcommon-x11 \
    libx11 libxcb freetype2 harfbuzz fontconfig cairo libpng \
    vulkan-headers nodejs
  ```

  Linux needs glibc 2.38 or newer. The pinned Blood compiler and standard library are downloaded by `scripts/install-toolchain.sh` on first build. The locked dependency list for Linux builds is mirrored in `.github/workflows/release.yml`.
- **wgpu-native SDK** at `/usr/local` or `~/.local/wgpu-native` (`include/webgpu/webgpu.h` and `lib/libwgpu_native.a`), or pointed to by `WGPU_NATIVE_PREFIX`. If it is missing, `scripts/install-omarchy.sh` downloads the pinned `wgpu-linux-x86_64` release into `~/.local/wgpu-native` with `curl` and `unzip` and verifies its SHA-256.
- **Node.js** (for regenerating the live Omarchy menu pack). The installer copies the pack without Node, but Omarchy actions need Node to regenerate `switchblade.toml`. `nodejs` is included above; `jq` is optional. If Node is missing, install it (for example `omarchy pkg add nodejs`) and run `node ~/.config/switchblade/extensions/omarchy/sync.js`, then re-run the installer. Sync uses Omarchy's menu model at `/usr/share/omarchy/shell/plugins/menu/MenuModel.js`; override the root with `OMARCHY_PATH` if needed.

## Install on Omarchy

### One command

```sh
git clone https://github.com/bteixeira691/omablade.git ~/omablade
cd ~/omablade
./scripts/install-omarchy.sh
```

The installer is idempotent and does the following:

1. Ensures the wgpu-native SDK is present (downloads the pinned release into `~/.local/wgpu-native` if missing) and builds Omablade with the pinned Blood toolchain (skipped when `.build/switchblade` already exists; pass `--build` to force).
2. Installs the binary as `~/.local/bin/omablade`.
3. Installs and generates the Omarchy menu extension pack in `~/.config/switchblade/extensions/omarchy`. Omablade keeps upstream Switchblade's `~/.config/switchblade` directory so existing settings remain compatible.
4. Installs and enables the Omarchy shell plugin (`io.github.bteixeira691.omablade`) into `~/.config/omarchy/plugins` and rescans the shell. This provides the bar widget and service. `--no-plugin` skips it; the step is also skipped if `~/.config/omarchy` does not exist (Omarchy not detected).
5. Adds a managed `-- omablade: begin` block to `~/.config/hypr/bindings.lua` binding **Alt+Space** to `omablade --toggle`, and to `~/.config/hypr/autostart.lua` for the daemon and the Omarchy menu watcher. Existing bindings are never overwritten; if Alt+Space is already bound, the installer prints the line to add. Pass `--no-bind` to skip this step.
6. Restarts an existing Omablade daemon so the installed binary is loaded, then starts the background daemon and reloads Hyprland.

After installation, press **Alt+Space**.

### Install as an Omarchy plugin (bar widget + service)

The repository root is a publishable Omarchy plugin (`manifest.json`, `BarWidget.qml`, `Service.qml`, `icon.png`, `bin/omablade-ctl`, `preview.png`, `LICENSE`). Install it directly from GitHub:

```sh
omarchy plugin add https://github.com/bteixeira691/omablade.git --enable --yes
```

The plugin enables the bar widget and service. The service starts the daemon and adds a managed Omablade entry so Super+Space can find Omablade. The binary and menu extension pack still need the one-command installer once:

```sh
git clone https://github.com/bteixeira691/omablade.git ~/omablade
cd ~/omablade
./scripts/install-omarchy.sh --no-plugin
```

`--no-plugin` skips copying the plugin because `omarchy plugin add` already installed it; the installer still sets up the Alt+Space binding, daemon autostart and live Omarchy menu watcher. Drop `--no-bind` only if you intend to add the Alt+Space binding and `watch.sh` autostart entry yourself.

Or run `./scripts/install-omarchy.sh` without flags and let it install both the binary and the plugin. On Omarchy, run `omarchy plugin list --json` to verify the plugin is enabled.

To enable the bar widget after `omarchy plugin add`:

```sh
omarchy plugin enable io.github.bteixeira691.omablade --section right
omarchy-shell shell rescanPlugins
```

The widget shows a magnifier button in the bar. Left-click toggles Omablade.

## Themes and appearance

Omablade has three appearance modes in **Settings → Appearance**: **System**, **Dark**, **Light**.

- **System** on Omarchy: uses the active Omarchy theme. The panel background comes from `[menu] background` / `background-alpha`, text from `[menu] text`, selected-row text from `[menu] selected-text`, and selected-row fill/rim from `[menu] selected-background` / `selected-background-alpha` / `selected-border-alpha`. If `shell.toml` lacks a token, Omablade falls back to `colors.toml` (`background`, `foreground`, `accent`, …) and its built-in palette.
- **Dark** / **Light**: use Omablade's built-in palettes and ignore Omarchy's colors.
- **Live changes**: Omablade re-reads `colors.toml` and `shell.toml` on every summon (and when the host reports an appearance change), so changing Omarchy's theme takes effect the next time Omablade opens — no restart is needed.

The launcher and theme sync only read Omarchy's theme and menu files and never change your Omarchy theme. The installer adds the shell plugin under `~/.config/omarchy/plugins/io.github.bteixeira691.omablade` (removed by the uninstaller), and the plugin service manages `~/.local/share/applications/omablade.desktop`.

## Usage

| Action | Key / command |
| --- | --- |
| Toggle launcher | `Alt+Space` or `omablade --toggle` |
| Toggle from bar | Click the Omablade button |
| Start hidden/background process | `omablade --background` |
| Control socket | `omablade ctl status`, `omablade ctl show`, `omablade ctl inspect`, `omablade ctl quit` |
| Open settings | Type `settings` in Omablade or open the gear icon |
| Omarchy menu in Omablade | Type `theme`, `background`, `bar`, `appearance`, `power`, … |

Press `Esc` to close, `Up`/`Down` to move, `Return` to run/open, `Tab`/`Shift+Tab` for actions, and `Cmd/Ctrl+K` for the action panel. Press `Backspace` on an empty query to leave an Omarchy submenu.

> **Note:** Omablade is a launcher, not an Omarchy menu replacement. Super+Space still opens Omarchy's own menu. Use Omablade if you prefer a search-first launcher with the same theme and actions.

## Updating

```sh
cd ~/omablade
git pull
./scripts/install-omarchy.sh --build
```

The installer replaces the binary, refreshes the extension pack, updates a git-managed Omarchy plugin with `omarchy plugin update` (or replaces a script-installed copy; pass `--force-plugin` to overwrite a git-managed checkout from this clone), and restarts an existing Omablade daemon so the rebuilt binary is loaded. Your settings and usage history in `~/.config/switchblade` are preserved.

Validate the plugin before publishing:

```sh
./scripts/validate-plugin.sh
```

## Removal

Run the uninstaller from the repository:

```sh
./scripts/uninstall-omarchy.sh
```

It stops the daemon, removes the plugin (`omarchy plugin remove`), the `~/.local/bin/omablade` binary, the Omarchy extension pack, the managed desktop entry, and the managed `-- omablade` blocks from `~/.config/hypr/bindings.lua` and `autostart.lua`. Your other Omablade settings under `~/.config/switchblade` are kept.

Manual removal:

```sh
omablade ctl quit 2>/dev/null || true
omarchy plugin remove io.github.bteixeira691.omablade --yes
rm -rf ~/.config/omarchy/plugins/io.github.bteixeira691.omablade
rm -rf ~/.config/switchblade/extensions/omarchy
rm -f ~/.local/bin/omablade
rm -f ~/.local/share/applications/omablade.desktop   # only if X-Omablade-Managed=true
# Delete the `-- omablade: begin` … `-- omablade: end` blocks from
# ~/.config/hypr/bindings.lua and ~/.config/hypr/autostart.lua, then:
pkill -f 'switchblade-omarchy-watch|extensions/omarchy/watch' 2>/dev/null || true
hyprctl reload
```

## Security and privacy

- **Local-only.** Omablade is a native local launcher. It does not send telemetry, analytics, search queries, clipboard data, or files anywhere.
- **Clipboard and history** stay in files only your user can read (`0600`), and password managers are skipped by default.
- **Omarchy integration is read-only for theme and menu state.** Theme and menu sync read `~/.local/state/omarchy/current/theme` and Omarchy's menu files; theme/font/menu actions are executed by Omarchy's own `omarchy-*` commands only when you explicitly run them from the launcher.
- **No auto-overwrite of configuration.** Hyprland bindings and autostart are only appended inside marked blocks by the installer, and an existing Alt+Space binding is left untouched. The uninstaller removes only those marked blocks.
- **Plugin files.** Omarchy plugin QML runs unsandboxed in `omarchy-shell`; inspect `BarWidget.qml`, `Service.qml`, `bin/omablade-ctl` and this repository before installing. The service only starts the daemon and manages one marked `~/.local/share/applications/omablade.desktop` entry.
- **No secrets in the repository.** No API keys, credentials or personal paths are committed; the preview image is a static branding/demo render.

## Development and tests

Omablade follows the upstream Switchblade tree (written in [Blood](https://github.com/anomalyco/blood)):

```sh
./scripts/style-lint.sh
./scripts/test.sh src/ui/omarchy_theme_tests.blood src/settings/appearance_tests.blood src/extensions/ext_menu_tests.blood src/extensions/ext_manifest_tests.blood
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

The full upstream docs remain in [docs/](docs): [architecture](docs/ARCHITECTURE.md), [extensions](docs/EXTENSIONS.md), [plugins](docs/PLUGINS.md), [deep links](docs/DEEP-LINKS.md), [syncing settings](docs/SYNC.md).

## Credits and license

Omablade is a fork of [Switchblade](https://github.com/anomalyco/switchblade) by Anomaly, used under the [MIT License](LICENSE). Switchblade is written in [Blood](https://github.com/anomalyco/blood). Omarchy is a separate project; Omablade is not affiliated with or endorsed by the Omarchy project.

The MIT license applies to all code in this repository, including the Omarchy integration, extension pack and plugin files.
