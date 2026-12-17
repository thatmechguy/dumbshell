#!/usr/bin/env bash
set -euo pipefail

REMOVE_PACKAGES=0
for arg in "$@"; do
    case "$arg" in
        --remove-packages) REMOVE_PACKAGES=1 ;;
        -h|--help)
            echo "Usage: switch-to-dumbshell.sh [--remove-packages]"
            echo "  Cleans up Noctalia/GNOME theme & autostart leftovers, installs DumbShell,"
            echo "  rewires ~/.config/umbriel/config.toml for DumbShell, and sets it as default."
            echo "  --remove-packages  Also remove noctalia and system dux-shell via pacman."
            exit 0
            ;;
    esac
done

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

# 4. Optionally uninstall conflicting packages (keeps xdg-desktop-portal-gnome & gnome utilities intact)
if [[ "$REMOVE_PACKAGES" -eq 1 ]] && command -v pacman >/dev/null 2>&1; then
    to_remove=()
    for pkg in noctalia noctalia-greeter dux-shell quickshell; do
        pacman -Q "$pkg" >/dev/null 2>&1 && to_remove+=("$pkg")
    done
    if ((${#to_remove[@]} > 0)); then
        info "Removing old shell packages: ${to_remove[*]}"
        sudo pacman -Rns --noconfirm "${to_remove[@]}" || warn "Could not remove some packages; continuing."
    fi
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

    python3 - "$UMBRIEL_CFG" <<'PYEOF'
import pathlib, re, sys

p = pathlib.Path(sys.argv[1])
text = p.read_text()

replacements = [
    ('"noctalia.toml"', '"dms/colors.toml"'),
    ('"noctalia"', '"dumbshell run"'),
    ('spawn noctalia msg panel-toggle launcher', 'spawn dumbshell ipc call spotlight toggle'),
    ('spawn noctalia msg volume-up 1', 'spawn dumbshell ipc call audio increment 5'),
    ('spawn noctalia msg volume-down 1', 'spawn dumbshell ipc call audio decrement 5'),
    ('spawn noctalia msg volume-mute', 'spawn dumbshell ipc call audio mute'),
    ('spawn noctalia msg brightness-up', 'spawn dumbshell ipc call brightness increment 5'),
    ('spawn noctalia msg brightness-down', 'spawn dumbshell ipc call brightness decrement 5'),
    ('spawn noctalia msg media toggle', 'spawn dumbshell ipc call mpris playPause'),
    ('spawn noctalia msg media next', 'spawn dumbshell ipc call mpris next'),
    ('spawn noctalia msg media previous', 'spawn dumbshell ipc call mpris previous'),
    ('spawn noctalia msg screenshot-region', 'spawn dumbshell screenshot'),
    ('spawn noctalia msg screenshot-fullscreen', 'spawn dumbshell screenshot full'),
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

# 7. Start DumbShell in the background
info "Starting DumbShell..."
nohup "$HOME/.local/bin/dumbshell" run -d >/dev/null 2>&1 &

info "Done! DumbShell is now your default shell on Umbriel."
echo "  Update anytime:  dms update        (or: dms update --upstream)"
