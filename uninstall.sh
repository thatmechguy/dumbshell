#!/usr/bin/env bash
set -euo pipefail

PURGE_CONFIG=0
REMOVE_GREETER=0
REMOVE_PROJECT=0

for arg in "$@"; do
    case "$arg" in
        --purge-config)   PURGE_CONFIG=1 ;;
        --remove-greeter) REMOVE_GREETER=1 ;;
        --remove-project) REMOVE_PROJECT=1 ;;
        --all)
            PURGE_CONFIG=1
            REMOVE_GREETER=1
            ;;
        -h|--help)
            echo "Usage: uninstall.sh [--all] [--purge-config] [--remove-greeter] [--remove-project]"
            echo "  Stops DumbShell and removes binaries, systemd unit, desktop entries, caches,"
            echo "  Matugen drop-ins, Firefox dms-colors symlink, and Umbriel dms includes."
            echo "  --purge-config    Also delete ~/.config/dms, ~/.local/state/dms, and Ghostty dankcolors."
            echo "  --remove-greeter  Also remove system /usr/local/bin/dumbshell & dms-greeter (uses sudo)."
            echo "  --remove-project  Also delete ~/Projects/dumbshell and ~/.gemini/antigravity/scratch/dumbshell."
            echo "  --all             Enable --purge-config and --remove-greeter."
            exit 0
            ;;
    esac
done

info() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mWARN:\033[0m %s\n' "$*"; }

# 1. Stop and disable DumbShell service & processes
info "Stopping DumbShell service and processes..."
systemctl --user disable --now dms.service 2>/dev/null || true
rm -f "$HOME/.config/systemd/user/dms.service"
systemctl --user daemon-reload 2>/dev/null || true
pkill -x dumbshell 2>/dev/null || true
pkill -x dms 2>/dev/null || true

# 2. Remove user binaries, source checkout, and Noctalia template cache
info "Removing DumbShell binaries and data..."
rm -f "$HOME/.local/bin/dumbshell"
if [[ -L "$HOME/.local/bin/dms" ]]; then
    rm -f "$HOME/.local/bin/dms"
fi
rm -rf "$HOME/.local/share/dumbshell" "$HOME/.cache/dms" "$HOME/.config/matugen/dms"

# 3. Remove desktop entries and icon
info "Removing DumbShell desktop entries and icons..."
rm -f \
    "$HOME/.local/share/applications/dev.duxlabs.shell.desktop" \
    "$HOME/.local/share/applications/dev.duxlabs.shell.notepad.desktop" \
    "$HOME/.local/share/applications/dms-open.desktop" \
    "$HOME/.local/share/icons/hicolor/scalable/apps/dev.duxlabs.shell.svg"
update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true
gtk-update-icon-cache -q "$HOME/.local/share/icons/hicolor" 2>/dev/null || true

# 4. Clean environment.d Qt override if it was created by DumbShell
if [[ -f "$HOME/.config/environment.d/qt.conf" ]] && [[ "$(cat "$HOME/.config/environment.d/qt.conf")" == "QT_QPA_PLATFORMTHEME=gtk3" ]]; then
    rm -f "$HOME/.config/environment.d/qt.conf"
fi

# 5. Clean Firefox DMS theme files
info "Cleaning Firefox DMS theme symlinks..."
for ff_root in "$HOME/.config/mozilla/firefox" "$HOME/.mozilla/firefox"; do
    [[ -d "$ff_root" ]] || continue
    for prof in "$ff_root"/*; do
        [[ -d "$prof/chrome" ]] || continue
        rm -f "$prof/chrome/dms-colors.css"
        if [[ -f "$prof/chrome/userChrome.css" ]] && grep -q 'dms-colors.css' "$prof/chrome/userChrome.css"; then
            rm -f "$prof/chrome/userChrome.css"
        fi
    done
done

# 6. Clean Umbriel dms includes & files (with backup)
UMBRIEL_CFG="$HOME/.config/umbriel/config.toml"
rm -rf "$HOME/.config/umbriel/dms"
if [[ -f "$UMBRIEL_CFG" ]]; then
    BAK="${UMBRIEL_CFG}.pre-uninstall.$(date +%Y%m%d-%H%M%S)"
    cp "$UMBRIEL_CFG" "$BAK"
    info "Backed up $UMBRIEL_CFG to $BAK"
    python3 - "$UMBRIEL_CFG" <<'PYEOF'
import pathlib, re, sys
p = pathlib.Path(sys.argv[1])
txt = p.read_text()
txt = re.sub(r',?\s*"dms/(colors|rules)\.toml"', '', txt)
txt = txt.replace('[, ', '[').replace(', ]', ']')
p.write_text(txt)
PYEOF
    command -v umbriel >/dev/null 2>&1 && umbriel msg config-reload 2>/dev/null || true
fi

# 7. Optional full config purge
if [[ "$PURGE_CONFIG" -eq 1 ]]; then
    info "Purging DMS config, state, and Ghostty dankcolors..."
    rm -rf "$HOME/.config/dms" "$HOME/.local/state/dms"
    rm -f "$HOME/.config/ghostty/themes/dankcolors"
    if [[ -f "$HOME/.config/ghostty/config" ]]; then
        sed -i '/^theme = dankcolors$/d' "$HOME/.config/ghostty/config"
    fi
fi

# 8. Optional system-wide greeter removal
if [[ "$REMOVE_GREETER" -eq 1 ]]; then
    info "Removing system DumbShell greeter files (requires sudo)..."
    sudo rm -rf \
        /usr/local/bin/dumbshell \
        /usr/local/bin/dms \
        /usr/local/bin/dms-greeter-session \
        /usr/local/bin/dms-greeter-ui \
        /usr/share/dumbshell-greeter \
        /var/cache/dms-greeter
    if [[ -f /etc/greetd/config.toml ]] && grep -q 'dms-greeter-session' /etc/greetd/config.toml; then
        latest_bak="$(ls -1t /etc/greetd/config.toml.bak.* 2>/dev/null | head -n1 || true)"
        if [[ -n "$latest_bak" ]]; then
            info "Restoring /etc/greetd/config.toml from $latest_bak"
            sudo cp "$latest_bak" /etc/greetd/config.toml
        else
            warn "/etc/greetd/config.toml still references dms-greeter-session; update it before rebooting."
        fi
    fi
fi

# 9. Optional project repo removal
if [[ "$REMOVE_PROJECT" -eq 1 ]]; then
    info "Removing project directories..."
    rm -rf "$HOME/Projects/dumbshell" "$HOME/.gemini/antigravity/scratch/dumbshell"
fi

info "DumbShell has been cleared from your system."
