#!/usr/bin/env bash
set -euo pipefail

REPO_URL="${DUMBSHELL_REPO_URL:-https://github.com/thatmechguy/dumbshell.git}"
BRANCH="${DUMBSHELL_BRANCH:-main}"
SRC_DIR="${DUMBSHELL_SRC_DIR:-$HOME/.local/share/dumbshell/src}"
BIN_DIR="${DUMBSHELL_BIN_DIR:-$HOME/.local/bin}"

info() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mWARN:\033[0m %s\n' "$*"; }
err()  { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

need_cmd() {
    command -v "$1" >/dev/null 2>&1
}

missing=()
for cmd in git go cmake ninja make; do
    need_cmd "$cmd" || missing+=("$cmd")
done

if ((${#missing[@]} > 0)); then
    warn "Missing required build tool(s): ${missing[*]}"
    if need_cmd pacman; then
        echo "Install on Arch/CachyOS:"
        echo "  sudo pacman -S --needed git go cmake ninja make qt6-shadertools cli11 vulkan-headers"
    fi
    err "Install the missing dependencies and re-run install.sh."
fi

mkdir -p "$(dirname "$SRC_DIR")" "$BIN_DIR"

if [[ -d "$SRC_DIR/.git" ]]; then
    info "Updating existing DumbShell checkout at $SRC_DIR..."
    git -C "$SRC_DIR" fetch origin "$BRANCH"
    git -C "$SRC_DIR" checkout "$BRANCH"
    git -C "$SRC_DIR" pull --ff-only origin "$BRANCH"
    git -C "$SRC_DIR" submodule update --init --recursive --depth 1
else
    info "Cloning DumbShell ($REPO_URL) into $SRC_DIR..."
    git clone --branch "$BRANCH" --recurse-submodules --shallow-submodules "$REPO_URL" "$SRC_DIR"
fi

if ! git -C "$SRC_DIR" remote get-url upstream >/dev/null 2>&1; then
    git -C "$SRC_DIR" remote add upstream https://github.com/duxlabs-dev/dux-shell.git
fi

info "Building DumbShell (with embedded QML UI and dux-qt-runtime)..."
make -C "$SRC_DIR" build

mkdir -p "$HOME/.cache/dms"
chmod 700 "$HOME/.cache/dms"

info "Installing binaries to $BIN_DIR..."
install -m 755 "$SRC_DIR/core/bin/dms" "$BIN_DIR/dumbshell"
ln -sfn "$BIN_DIR/dumbshell" "$BIN_DIR/dms"

info "Installing desktop entries, icon, and systemd user service..."
mkdir -p "$HOME/.local/share/applications" "$HOME/.local/share/icons/hicolor/scalable/apps" "$HOME/.config/systemd/user"
for desk in dev.duxlabs.shell.desktop dev.duxlabs.shell.notepad.desktop dms-open.desktop; do
    if [[ -f "$SRC_DIR/assets/$desk" ]]; then
        sed -e "s|/usr/bin/dms|$BIN_DIR/dumbshell|g" -e "s|Exec=dms |Exec=$BIN_DIR/dumbshell |g" \
            "$SRC_DIR/assets/$desk" > "$HOME/.local/share/applications/$desk"
    fi
done
if [[ -f "$SRC_DIR/assets/dev.duxlabs.shell.svg" ]]; then
    install -m 644 "$SRC_DIR/assets/dev.duxlabs.shell.svg" "$HOME/.local/share/icons/hicolor/scalable/apps/dev.duxlabs.shell.svg"
fi
if [[ -f "$SRC_DIR/assets/systemd/dms.service" ]]; then
    sed -e "s|Description=Dux Modular Shell (DMS)|Description=DumbShell (DMS for Umbriel)|" \
        -e "s|Environment=QS_DISABLE_CRASH_HANDLER=1|Environment=QS_DISABLE_CRASH_HANDLER=1\nEnvironment=LC_CTYPE=en_US.UTF-8\nEnvironment=QT_QPA_PLATFORMTHEME=gtk3\nEnvironment=PATH=$BIN_DIR:/usr/local/bin:/usr/bin:/bin|" \
        -e "s|ExecStart=/usr/bin/dms run --session|ExecStart=$BIN_DIR/dumbshell run --session|" \
        "$SRC_DIR/assets/systemd/dms.service" > "$HOME/.config/systemd/user/dms.service"
fi
update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true
gtk-update-icon-cache -q "$HOME/.local/share/icons/hicolor" 2>/dev/null || true

info "DumbShell installed successfully!"
echo
echo "  Binary:   $BIN_DIR/dumbshell (symlinked as $BIN_DIR/dms)"
echo "  Source:   $SRC_DIR"
echo "  Start:    dumbshell run   (or: dms run)"
echo "  Update:   dms update      (or: dumbshell update)"
echo
if [[ ":$PATH:" != *":$BIN_DIR:"* ]]; then
    warn "$BIN_DIR is not in your PATH. Add this to your shell rc:"
    echo "  export PATH=\"$BIN_DIR:\$PATH\""
fi
