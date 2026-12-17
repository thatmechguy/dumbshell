# DumbShell

A desktop shell for the **Umbriel** Wayland compositor — forked from [Dux Shell (DMS)](https://github.com/duxlabs-dev/dux-shell) with first-class Umbriel IPC, a native Umbriel Settings GUI (presets, layout, borders, blur, animations, input, and all 674 schema options), and dynamic Umbriel Matugen color theming.

## Quick Install

```bash
curl -fsSL https://raw.githubusercontent.com/thatmechguy/dumbshell/main/install.sh | bash
```

### Clean Switch from Noctalia / GNOME / Stock DMS

Removes Noctalia GTK CSS & config leftovers, resets GNOME interface/shell overrides, rewires `~/.config/umbriel/config.toml` (with a timestamped backup) to autostart and bind DumbShell, installs DumbShell, and launches it:

```bash
curl -fsSL https://raw.githubusercontent.com/thatmechguy/dumbshell/main/scripts/switch-to-dumbshell.sh | bash
```

Pass `--all` to also uninstall Noctalia, stock DMS/Quickshell, and GNOME desktop shell/session packages via `pacman`, and configure `greetd` + `tuigreet` to launch Umbriel by default:

```bash
curl -fsSL https://raw.githubusercontent.com/thatmechguy/dumbshell/main/scripts/switch-to-dumbshell.sh | bash -s -- --all
```

### Arch / CachyOS Build Dependencies

```bash
sudo pacman -S --needed git go cmake ninja make qt6-shadertools cli11 vulkan-headers
```

## Usage

```bash
# Start DumbShell (with embedded QML UI + dux-qt-runtime)
dumbshell run
# or
dms run

# Check for DumbShell + upstream DMS updates
dms update check

# Auto-update DumbShell from github.com/thatmechguy/dumbshell and restart
dms update
# Non-interactive:
dms update -y

# Merge latest upstream DMS (duxlabs-dev/dux-shell) directly, rebuild, and restart
dms update --upstream -y
# Optionally also push the merged commit to your origin fork:
dms update --upstream --push -y
```

You can also trigger **Check Updates**, **Update DumbShell**, and **Sync Upstream DMS** directly from the **Umbriel Settings** panel inside the shell UI.

## Umbriel Features

- **Full Umbriel IPC (`UmbrielService.qml` & `CompositorService.qml`)**: Subscribes to `workspaces`, `windows`, `overview`, `keyboard_layout`, `submap`, and `outputs`; supports native overview toggle, layout switching, config reload, and live `umbriel config set/get/unset`.
- **Native Umbriel Settings UI (`UmbrielSettingsSection.qml` & `UmbrielRulesSection.qml`)**:
  - One-click presets (`DMS Glass`, `Noctalia Soft`, `Sharp Tiling`, `Gaming / Zero FX`)
  - Live controls for `layout.*`, `appearance.*` (corner radius, borders, shadows, `umbrielfx` blur), `animation.*`, and `input.*`
  - Managed **Keybinds (`[keybinds]`)**, **Workspace Rules (`[[workspace]]`)**, and **Layer Rules (`[[layer_rule]]`)** editor (`~/.config/umbriel/dms/rules.toml`) with automatic `umbriel config validate` and live reload
  - Searchable **All-674-Options** live schema browser backed by `umbriel config schema --json`
- **Noctalia Official & Community Matugen Templates**:
  - Browse, sync, and toggle 20 official + 193 community Noctalia Matugen templates in **Settings → Theme → App Theming** or via `dms matugen noctalia sync|list|enable|disable`
- **Custom Graphical Greeter (`greeter/`)**:
  - Fullscreen Wayland `greetd` greeter powered by `dumbshell qs` + `Quickshell.Services.Greetd` + Umbriel with synced Matugen colors and wallpaper (`greeter/install-greeter.sh`)
- **Dynamic Umbriel & Firefox Color Theming**: Matugen template generating `~/.config/umbriel/dms/colors.toml` plus automatic Firefox `userChrome.css` theming.

## Credits

Forked from [duxlabs-dev/dux-shell](https://github.com/duxlabs-dev/dux-shell) (Dux Modular Shell).
