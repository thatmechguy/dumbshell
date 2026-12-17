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

SKIP_DEPS=0
OVERWRITE_UMBRIEL_CFG=0
for arg in "$@"; do
    case "$arg" in
        --no-deps) SKIP_DEPS=1 ;;
        --overwrite-umbriel-config) OVERWRITE_UMBRIEL_CFG=1 ;;
        -h|--help)
            echo "Usage: install.sh [--no-deps] [--overwrite-umbriel-config]"
            echo "  Installs required dependencies, clones/updates DumbShell, builds with embedded"
            echo "  QML UI + dux-qt-runtime, creates ~/.config/umbriel/config.toml (if missing),"
            echo "  and installs ~/.local/bin/dumbshell (symlinked as dms)."
            exit 0
            ;;
    esac
done

install_dependencies() {
    if need_cmd pacman; then
        local required_pkgs=(
            git go cmake ninja make pkgconf
            qt6-base qt6-declarative qt6-wayland qt6-shadertools qt6-svg
            spirv-tools cli11 vulkan-headers wayland wayland-protocols
            libdrm libxkbcommon libpipewire pam polkit
        )
        local optional_pkgs=(
            matugen adw-gtk3 cava cups-pk-helper gnome-keyring papirus-icon-theme
        )
        local to_install=()
        for pkg in "${required_pkgs[@]}"; do
            pacman -Q "$pkg" >/dev/null 2>&1 || to_install+=("$pkg")
        done
        for pkg in "${optional_pkgs[@]}"; do
            if ! pacman -Q "$pkg" >/dev/null 2>&1 && pacman -Si "$pkg" >/dev/null 2>&1; then
                to_install+=("$pkg")
            fi
        done
        if ((${#to_install[@]} > 0)); then
            info "Installing Arch/CachyOS dependencies: ${to_install[*]}"
            sudo pacman -S --needed --noconfirm "${to_install[@]}"
        else
            info "All Arch/CachyOS dependencies are already installed."
        fi
    elif need_cmd dnf; then
        info "Installing Fedora build & runtime dependencies..."
        sudo dnf install -y \
            git golang cmake ninja-build make pkgconf-pkg-config \
            qt6-qtbase-devel qt6-qtbase-private-devel \
            qt6-qtdeclarative-devel qt6-qtdeclarative-private-devel \
            qt6-qtwayland-devel qt6-qtshadertools-devel qt6-qtsvg \
            spirv-tools cli11-devel vulkan-headers wayland-devel wayland-protocols-devel \
            libdrm-devel libxkbcommon-devel pipewire-devel pam-devel polkit-devel
    elif need_cmd apt-get; then
        info "Installing Debian/Ubuntu build & runtime dependencies..."
        sudo apt-get update
        sudo apt-get install -y \
            git golang-go cmake ninja-build make pkg-config \
            qt6-base-dev qt6-base-private-dev qt6-declarative-dev qt6-declarative-private-dev \
            qt6-wayland-dev qt6-wayland-private-dev qt6-shadertools-dev libqt6svg6 \
            spirv-tools libcli11-dev libvulkan-dev libwayland-dev wayland-protocols \
            libdrm-dev libxkbcommon-dev libpipewire-0.3-dev libpam0g-dev libpolkit-gobject-1-dev
    else
        warn "Unsupported package manager; skipping automatic dependency installation."
    fi
}

if [[ "$SKIP_DEPS" -eq 0 ]]; then
    install_dependencies
fi

missing=()
for cmd in git go cmake ninja make; do
    need_cmd "$cmd" || missing+=("$cmd")
done

if ((${#missing[@]} > 0)); then
    err "Still missing required build tool(s): ${missing[*]}. Install them and re-run install.sh."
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

UMBRIEL_DIR="$HOME/.config/umbriel"
UMBRIEL_CFG="$UMBRIEL_DIR/config.toml"
mkdir -p "$UMBRIEL_DIR/dms"
if [[ -f "$SRC_DIR/assets/umbriel/config.toml" ]]; then
    if [[ ! -f "$UMBRIEL_CFG" || "$OVERWRITE_UMBRIEL_CFG" -eq 1 ]]; then
        if [[ -f "$UMBRIEL_CFG" ]]; then
            BAK="${UMBRIEL_CFG}.bak.$(date +%Y%m%d-%H%M%S)"
            cp "$UMBRIEL_CFG" "$BAK"
            info "Backed up existing Umbriel config to $BAK"
        fi
        info "Creating Umbriel config at $UMBRIEL_CFG..."
        sed "s|@DUMBSHELL_BIN@|$BIN_DIR/dumbshell|g" "$SRC_DIR/assets/umbriel/config.toml" > "$UMBRIEL_CFG"
        if need_cmd umbriel; then
            umbriel config validate -c "$UMBRIEL_CFG" >/dev/null 2>&1 \
                && info "Validated $UMBRIEL_CFG successfully." \
                || warn "umbriel config validate reported warnings; check $UMBRIEL_CFG."
        fi
    else
        info "Keeping existing $UMBRIEL_CFG (pass --overwrite-umbriel-config to replace it)."
    fi
fi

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
