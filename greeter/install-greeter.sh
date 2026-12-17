#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC_BIN="${DUMBSHELL_BIN:-$HOME/.local/bin/dumbshell}"
GREETER_SHARE="/usr/share/dumbshell-greeter"
GREETER_CACHE="/var/cache/dms-greeter"

info() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
err()  { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

[[ -x "$SRC_BIN" ]] || err "DumbShell binary not found at $SRC_BIN. Install DumbShell first."

info "Installing DumbShell binary to /usr/local/bin/dumbshell (accessible by greeter user)..."
sudo install -D -m 755 "$SRC_BIN" /usr/local/bin/dumbshell
sudo ln -sfn /usr/local/bin/dumbshell /usr/local/bin/dms

info "Installing DumbShell Greeter QML & Umbriel config to $GREETER_SHARE..."
sudo install -d -m 755 "$GREETER_SHARE"
sudo install -m 644 "$SCRIPT_DIR/shell.qml" "$GREETER_SHARE/shell.qml"
sudo install -m 644 "$SCRIPT_DIR/umbriel-greeter.toml" "$GREETER_SHARE/umbriel-greeter.toml"

info "Installing greeter launcher scripts to /usr/local/bin..."
sudo install -m 755 "$SCRIPT_DIR/dms-greeter-session" /usr/local/bin/dms-greeter-session
sudo install -m 755 "$SCRIPT_DIR/dms-greeter-ui" /usr/local/bin/dms-greeter-ui

info "Syncing current DMS colors and wallpaper into $GREETER_CACHE..."
sudo install -d -m 755 "$GREETER_CACHE"
if [[ -f "$HOME/.cache/dms/dms-colors.json" ]]; then
    sudo install -m 644 "$HOME/.cache/dms/dms-colors.json" "$GREETER_CACHE/colors.json"
fi
if [[ -f "$HOME/.local/state/dms/session.json" ]]; then
    WP="$(python3 -c 'import json, pathlib
s = json.loads(pathlib.Path.home().joinpath(".local/state/dms/session.json").read_text())
print(s.get("wallpaperPath") or "")' 2>/dev/null || true)"
    if [[ -n "$WP" && -f "$WP" ]]; then
        sudo rm -f "$GREETER_CACHE"/wallpaper "$GREETER_CACHE"/wallpaper.*
        EXT="${WP##*.}"
        sudo install -m 644 "$WP" "$GREETER_CACHE/wallpaper.$EXT"
    fi
fi

info "Configuring /etc/greetd/config.toml..."
if [[ -f /etc/greetd/config.toml ]]; then
    BAK="/etc/greetd/config.toml.bak.$(date +%Y%m%d-%H%M%S)"
    sudo cp /etc/greetd/config.toml "$BAK"
    info "Backed up previous greetd config to $BAK"
fi

sudo tee /etc/greetd/config.toml >/dev/null <<'EOF'
[terminal]
vt = 1

[default_session]
command = "/usr/local/bin/dms-greeter-session"
user = "greeter"
EOF

sudo systemctl enable greetd.service
info "Validating greeter Umbriel config..."
umbriel config validate -c "$GREETER_SHARE/umbriel-greeter.toml"

info "DumbShell Greeter (dms-greeter) installed and enabled!"
echo "  Preview live (safe, without logging out):"
echo "    /usr/local/bin/dumbshell qs -p $GREETER_SHARE/shell.qml"
echo "  Re-sync wallpaper/colors anytime by re-running: $SCRIPT_DIR/install-greeter.sh"
