#!/usr/bin/env bash
set -euo pipefail

REMOVE_PACKAGES=0
REMOVE_GNOME=0
SETUP_GREETER=0
for arg in "$@"; do
    case "$arg" in
        --remove-packages) REMOVE_PACKAGES=1 ;;
        --remove-gnome)    REMOVE_GNOME=1 ;;
        --setup-greeter)   SETUP_GREETER=1 ;;
        --all)
            REMOVE_PACKAGES=1
            REMOVE_GNOME=1
            SETUP_GREETER=1
            ;;
        -h|--help)
            echo "Usage: switch-to-dumbshell.sh [--all] [--remove-packages] [--remove-gnome] [--setup-greeter]"
            echo "  Cleans up Noctalia/GNOME theme & autostart leftovers, installs DumbShell,"
            echo "  rewires ~/.config/umbriel/config.toml for DumbShell, and sets it as default."
            echo "  --remove-packages  Remove noctalia, noctalia-greeter, system dux-shell, and stock quickshell."
            echo "  --remove-gnome     Remove GNOME shell/session desktop packages (keeps GTK portals/libs)."
            echo "  --setup-greeter    Configure greetd + tuigreet to launch Umbriel by default."
            echo "  --all              Enable --remove-packages, --remove-gnome, and --setup-greeter."
            exit 0
            ;;
    esac
done

# If removing noctalia-greeter, automatically configure greetd so login is never left broken.
if [[ "$REMOVE_PACKAGES" -eq 1 ]]; then
    SETUP_GREETER=1
fi

info() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mWARN:\033[0m %s\n' "$*"; }

# 1. Stop running Noctalia / legacy DMS / Rust dumbshell instances & disable user units
info "Stopping running Noctalia / old shell processes..."
pkill -x noctalia 2>/dev/null || true
pkill -x dms 2>/dev/null || true
pkill -x qs 2>/dev/null || true
for unit in noctalia.service dms.service dumbshell.service; do
    systemctl --user disable --now "$unit" 2>/dev/null || true
done

# 2. Clean Noctalia GTK3/GTK4 CSS & config leftovers
info "Removing Noctalia GTK CSS and config leftovers..."
for dir in "$HOME/.config/gtk-3.0" "$HOME/.config/gtk-4.0"; do
    if [[ -f "$dir/gtk.css" ]]; then
        sed -i '/noctalia/d' "$dir/gtk.css"
        [[ -s "$dir/gtk.css" ]] || rm -f "$dir/gtk.css"
    fi
    rm -rf "$dir/noctalia.css" "$dir/noctalia-extensions.css" "$dir/noctalia-extensions"
done
rm -rf "$HOME/.config/noctalia" "$HOME/.config/umbriel/noctalia.toml"

# 3. Reset GNOME desktop theme/shell customizations to clean defaults
if command -v gsettings >/dev/null 2>&1; then
    info "Resetting GNOME interface & shell overrides..."
    for schema in org.gnome.desktop.interface org.gnome.desktop.wm.preferences org.gnome.shell; do
        if gsettings list-schemas 2>/dev/null | grep -qx "$schema"; then
            gsettings reset-recursively "$schema" 2>/dev/null || true
        fi
    done
fi

# 4. Optionally uninstall Noctalia / stock DMS / GNOME shell packages
if command -v pacman >/dev/null 2>&1; then
    to_remove=()
    if [[ "$REMOVE_PACKAGES" -eq 1 ]]; then
        for pkg in noctalia noctalia-greeter dux-shell quickshell; do
            pacman -Q "$pkg" >/dev/null 2>&1 && to_remove+=("$pkg")
        done
    fi
    if [[ "$REMOVE_GNOME" -eq 1 ]]; then
        for pkg in gdm gnome-shell gnome-session gnome-control-center gnome-tweaks gnome-settings-daemon gnome-keybindings gnome-color-manager; do
            pacman -Q "$pkg" >/dev/null 2>&1 && to_remove+=("$pkg")
        done
    fi
    if ((${#to_remove[@]} > 0)); then
        info "Removing old shell/GNOME packages: ${to_remove[*]}"
        sudo pacman -Rns --noconfirm "${to_remove[@]}" || warn "Some packages could not be removed automatically (dependency check); continuing."
    fi
fi

# 4b. Configure greetd + tuigreet for Umbriel (so removing noctalia-greeter/gdm leaves a working login screen)
if [[ "$SETUP_GREETER" -eq 1 ]]; then
    if command -v pacman >/dev/null 2>&1; then
        info "Installing greetd and greetd-tuigreet..."
        sudo pacman -S --needed --noconfirm greetd greetd-tuigreet
    fi
    if [[ -f /etc/greetd/config.toml ]]; then
        GREETD_BAK="/etc/greetd/config.toml.bak.$(date +%Y%m%d-%H%M%S)"
        sudo cp /etc/greetd/config.toml "$GREETD_BAK"
        info "Backed up /etc/greetd/config.toml to $GREETD_BAK"
    fi
    info "Writing /etc/greetd/config.toml (tuigreet -> Umbriel)..."
    sudo mkdir -p /etc/greetd
    sudo tee /etc/greetd/config.toml >/dev/null <<'GREETDEOF'
[terminal]
vt = 1

[default_session]
command = "tuigreet --time --remember --remember-user-session --asterisks --sessions /usr/share/wayland-sessions --cmd umbriel"
user = "greeter"
GREETDEOF
    sudo systemctl disable gdm.service sddm.service lightdm.service 2>/dev/null || true
    sudo systemctl enable greetd.service
fi

# 5. Install or update DumbShell from github.com/thatmechguy/dumbshell
info "Installing DumbShell..."
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd || true)"
if [[ -n "$SCRIPT_DIR" && -x "$SCRIPT_DIR/../install.sh" ]]; then
    bash "$SCRIPT_DIR/../install.sh"
else
    curl -fsSL https://raw.githubusercontent.com/thatmechguy/dumbshell/main/install.sh | bash
fi

export PATH="$HOME/.local/bin:$PATH"

# 6. Rewire ~/.config/umbriel/config.toml to launch DumbShell & use DumbShell keybinds/colors
UMBRIEL_CFG="$HOME/.config/umbriel/config.toml"
if [[ -f "$UMBRIEL_CFG" ]]; then
    BACKUP="${UMBRIEL_CFG}.bak.$(date +%Y%m%d-%H%M%S)"
    cp "$UMBRIEL_CFG" "$BACKUP"
    info "Backed up Umbriel config to $BACKUP"

    python3 - "$UMBRIEL_CFG" "$HOME/.local/bin/dumbshell" <<'PYEOF'
import pathlib, re, sys

p = pathlib.Path(sys.argv[1])
bin_path = sys.argv[2]
text = p.read_text()

replacements = [
    ('"noctalia.toml"', '"dms/colors.toml"'),
    ('"noctalia"', f'"{bin_path} run"'),
    ('spawn noctalia msg panel-toggle launcher', f'spawn {bin_path} ipc call spotlight toggle'),
    ('spawn noctalia msg volume-up 1', f'spawn {bin_path} ipc call audio increment 5'),
    ('spawn noctalia msg volume-down 1', f'spawn {bin_path} ipc call audio decrement 5'),
    ('spawn noctalia msg volume-mute', f'spawn {bin_path} ipc call audio mute'),
    ('spawn noctalia msg brightness-up', f"spawn {bin_path} ipc call brightness increment 5 ''"),
    ('spawn noctalia msg brightness-down', f"spawn {bin_path} ipc call brightness decrement 5 ''"),
    ('spawn noctalia msg media toggle', f'spawn {bin_path} ipc call mpris playPause'),
    ('spawn noctalia msg media next', f'spawn {bin_path} ipc call mpris next'),
    ('spawn noctalia msg media previous', f'spawn {bin_path} ipc call mpris previous'),
    ('spawn noctalia msg screenshot-region', f'spawn {bin_path} screenshot'),
    ('spawn noctalia msg screenshot-fullscreen', f'spawn {bin_path} screenshot full'),
    ('spawn noctalia msg power-cycle', f'spawn {bin_path} ipc call powermenu toggle'),
    ('match.app_id = "^dev\\\\.noctalia\\\\.Noctalia$"', 'match.app_id = "^dev\\\\.duxlabs\\\\.shell$"'),
    ('match.namespace = "^noctalia-(bar-[^\\"]+|notification|dock|panel|attached-panel|osd|desktop-widget-[^\\"]*)$"', 'match.namespace = "^(dms:|quickshell).*"'),
]

for old, new in replacements:
    text = text.replace(old, new)

# Ensure dumbshell is in autostart if no autostart line had noctalia
if 'dumbshell run' not in text and 'autostart' in text:
    text = re.sub(r'(autostart\s*=\s*\[)', r'\1"dumbshell run", ', text, count=1)

p.write_text(text)
PYEOF

    if command -v umbriel >/dev/null 2>&1; then
        umbriel config validate -c "$UMBRIEL_CFG" >/dev/null 2>&1 \
            && info "Validated $UMBRIEL_CFG successfully." \
            || warn "umbriel config validate reported warnings; check $UMBRIEL_CFG (backup at $BACKUP)."
        umbriel msg config-reload 2>/dev/null || true
    fi
fi

# 6b. Ensure Qt6 uses gtk3 platform theme (avoids qt6ct ABI mismatch) and wire Firefox Matugen CSS
mkdir -p "$HOME/.config/environment.d"
printf 'QT_QPA_PLATFORMTHEME=gtk3\n' > "$HOME/.config/environment.d/qt.conf"

for ff_root in "$HOME/.config/mozilla/firefox" "$HOME/.mozilla/firefox"; do
    [[ -d "$ff_root" ]] || continue
    for prof in "$ff_root"/*.default-release "$ff_root"/*.default; do
        [[ -d "$prof" ]] || continue
        mkdir -p "$prof/chrome"
        ln -sfn "$HOME/.config/dms/firefox.css" "$prof/chrome/dms-colors.css"
        if [[ ! -f "$prof/chrome/userChrome.css" ]]; then
            cat > "$prof/chrome/userChrome.css" <<'FFEOF'
@import url("dms-colors.css");
:root {
  --lwt-accent-color: var(--md-sys-color-surface-container-lowest) !important;
  --lwt-text-color: var(--md-sys-color-on-surface) !important;
  --toolbar-bgcolor: var(--md-sys-color-surface-container) !important;
  --toolbar-color: var(--md-sys-color-on-surface) !important;
  --toolbar-field-background-color: var(--md-sys-color-surface-container-high) !important;
  --toolbar-field-color: var(--md-sys-color-on-surface) !important;
  --toolbar-field-focus-border-color: var(--md-sys-color-primary) !important;
  --tab-selected-bgcolor: var(--md-sys-color-surface-container-high) !important;
  --tab-selected-textcolor: var(--md-sys-color-on-surface) !important;
  --arrowpanel-background: var(--md-sys-color-surface-container) !important;
  --arrowpanel-color: var(--md-sys-color-on-surface) !important;
  --sidebar-background-color: var(--md-sys-color-surface-container-low) !important;
  --sidebar-text-color: var(--md-sys-color-on-surface) !important;
}
FFEOF
        fi
        for pref in \
            'user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);' \
            'user_pref("svg.context-properties.content.enabled", true);' \
            'user_pref("userChrome.theme-material", true);'; do
            grep -Fq "$pref" "$prof/user.js" 2>/dev/null || echo "$pref" >> "$prof/user.js"
        done
    done
done

# 7. Start DumbShell via systemd user service (or fallback to daemon)
info "Starting DumbShell..."
if systemctl --user is-active graphical-session.target >/dev/null 2>&1 && [[ -f "$HOME/.config/systemd/user/dms.service" ]]; then
    systemctl --user daemon-reload
    systemctl --user enable --now dms.service
else
    nohup "$HOME/.local/bin/dumbshell" run -d >/dev/null 2>&1 &
fi

info "Done! DumbShell is now your default shell on Umbriel."
echo "  Update anytime:  dms update        (or: dms update --upstream)"
