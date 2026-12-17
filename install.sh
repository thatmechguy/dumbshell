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
