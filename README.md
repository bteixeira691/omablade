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
- **wgpu-native SDK** at `/usr/local` or `~/.local/wgpu-native` (`include/webgpu/webgpu.h` and `lib/libwgpu_native.a`), or pointed to by `WGPU_NATIVE_PREFIX`. If it is missing, `omablade-ctl install` downloads the pinned `wgpu-linux-x86_64` release into `~/.local/wgpu-native` with `curl` and `unzip` and verifies its SHA-256.
- **Node.js** (for regenerating the live Omarchy menu pack). `omablade-ctl install` copies the pack without Node, but Omarchy actions need Node to regenerate `switchblade.toml`. `nodejs` is included above; `jq` is optional. If Node is missing, install it (for example `omarchy pkg add nodejs`) and run `node ~/.config/switchblade/extensions/omarchy/sync.js`, then re-run `omablade-ctl install`. Sync uses Omarchy's menu model at `/usr/share/omarchy/shell/plugins/menu/MenuModel.js`; override the root with `OMARCHY_PATH` if needed.

## Install on Omarchy

Requires Omarchy 4 (Lua-configured Hyprland, `omarchy-shell`). Install the plugin from GitHub:

```sh
omarchy plugin add https://github.com/bteixeira691/omablade.git --enable
~/.config/omarchy/plugins/io.github.bteixeira691.omablade/bin/omablade-ctl install
omablade-ctl setup hyprland
omablade-ctl doctor
```

Press **Alt+Space**. Super+Space stays the Omarchy menu.

`omablade-ctl install` builds the native launcher with the pinned Blood toolchain (first build installs the toolchain and, when missing, the pinned wgpu-native SDK), installs `~/.local/bin/omablade`, generates the live Omarchy menu pack in `~/.config/switchblade/extensions/omarchy`, links `omablade-ctl` into `~/.local/bin`, and enables the plugin. Pass `--build` to force a rebuild; `--no-plugin` skips plugin linking and enablement. `install` refuses to overwrite an unmanaged `~/.local/bin/omablade`, records the installed SHA-256 in `~/.local/state/omablade/install.state`, and keeps the previous managed binary in `~/.local/state/omablade/previous-omablade` during upgrades; `uninstall` removes the binary only when it still matches that record.

`omablade-ctl setup hyprland` lists what it will change and asks before changing it. It writes `~/.config/hypr/omablade.lua` (binding Alt+Space and starting the daemon and menu watcher at login) and appends one `require("hypr.omablade")` line to `~/.config/hypr/hyprland.lua`; it never edits Omarchy's own files. To use another key, edit `omablade.lua`; setup never overwrites one that already exists and migrates old `-- omablade` blocks out of `bindings.lua`/`autostart.lua`. If Alt+Space is already bound elsewhere, setup stops and shows the conflict. Pass `--yes` to skip the confirmation.

The widget shows a magnifier button in the bar. Left-click toggles Omablade.

### From a development checkout

```sh
git clone https://github.com/bteixeira691/omablade.git ~/omablade
cd ~/omablade
./bin/omablade-ctl install
./bin/omablade-ctl setup hyprland
```

`install` links the checkout into `~/.config/omarchy/plugins/io.github.bteixeira691.omablade`, enables the plugin, and links `omablade-ctl` into `~/.local/bin`. The bar widget and service need the plugin installed in `~/.config/omarchy/plugins`; `--no-plugin` skips that step. On Omarchy, run `omarchy plugin list --json` to verify the plugin is enabled.

## Themes and appearance

Omablade has three appearance modes in **Settings → Appearance**: **System**, **Dark**, **Light**.

- **System** on Omarchy: uses the active Omarchy theme. The panel background comes from `[menu] background` / `background-alpha`, text from `[menu] text`, selected-row text from `[menu] selected-text`, and selected-row fill/rim from `[menu] selected-background` / `selected-background-alpha` / `selected-border-alpha`. If `shell.toml` lacks a token, Omablade falls back to `colors.toml` (`background`, `foreground`, `accent`, …) and its built-in palette.
- **Dark** / **Light**: use Omablade's built-in palettes and ignore Omarchy's colors.
- **Live changes**: Omablade re-reads `colors.toml` and `shell.toml` on every summon (and when the host reports an appearance change), so changing Omarchy's theme takes effect the next time Omablade opens — no restart is needed.

The launcher and theme sync only read Omarchy's theme and menu files and never change your Omarchy theme. `omablade-ctl install` links or installs the shell plugin under `~/.config/omarchy/plugins/io.github.bteixeira691.omablade` (removed by `omablade-ctl uninstall`), and the plugin service manages `~/.local/share/applications/omablade.desktop`.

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

For a plugin install:

```sh
omarchy plugin update io.github.bteixeira691.omablade
omablade-ctl install
```

For a development checkout:

```sh
cd ~/omablade
git pull
./bin/omablade-ctl install --build
```

`install` replaces the binary, refreshes the extension pack, restarts an existing Omablade daemon so the rebuilt binary is loaded, and enables the plugin. Your settings and usage history in `~/.config/switchblade` are preserved.

Validate the plugin before publishing:

```sh
./scripts/validate-plugin.sh
```

## Removal

```sh
omablade-ctl uninstall      # asks to remove the hotkey, then runs: omarchy plugin remove io.github.bteixeira691.omablade
```

It stops the daemon and watcher, offers to remove `~/.config/hypr/omablade.lua` and its `require("hypr.omablade")` line (pass `--yes` to skip the prompt), removes the plugin, the `~/.local/bin/omablade` binary, the `~/.local/bin/omablade-ctl` link, the Omarchy extension pack, and the managed desktop entry. Your other Omablade settings under `~/.config/switchblade` are kept.

Or remove it by hand:

```sh
omablade ctl quit 2>/dev/null || true
omarchy plugin remove io.github.bteixeira691.omablade --yes
rm -rf ~/.config/omarchy/plugins/io.github.bteixeira691.omablade
rm -rf ~/.config/switchblade/extensions/omarchy
rm -f ~/.local/bin/omablade ~/.local/bin/omablade-ctl
rm -f ~/.local/share/applications/omablade.desktop   # only if X-Omablade-Managed=true
# Delete ~/.config/hypr/omablade.lua and the require("hypr.omablade") line
# in ~/.config/hypr/hyprland.lua, then:
pkill -f 'switchblade-omarchy-watch|extensions/omarchy/watch' 2>/dev/null || true
hyprctl reload
```

Your data stays until you delete it: `~/.config/switchblade`.

## Security and privacy

- **Local-only.** Omablade is a native local launcher. It does not send telemetry, analytics, search queries, clipboard data, or files anywhere.
- **Clipboard and history** stay in files only your user can read (`0600`), and password managers are skipped by default.
- **Omarchy integration is read-only for theme and menu state.** Theme and menu sync read `~/.local/state/omarchy/current/theme` and Omarchy's menu files; theme/font/menu actions are executed by Omarchy's own `omarchy-*` commands only when you explicitly run them from the launcher.
- **No auto-overwrite of configuration.** `omablade-ctl setup hyprland` lists its plan and asks before writing `~/.config/hypr/omablade.lua` and appending `require("hypr.omablade")` to `hyprland.lua`; it never overwrites an existing `omablade.lua` and stops if Alt+Space is already bound elsewhere. `omablade-ctl uninstall` asks before removing the hotkey.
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
