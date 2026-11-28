#!/usr/bin/env bash
# init.sh - bootstrap a fresh Arch Linux install from this repo.
# Usage (as your normal user, from the cloned repo):  sudo ./init.sh
set -euo pipefail

G='\033[0;32m'; Y='\033[1;33m'; R='\033[0;31m'; N='\033[0m'
info()  { echo -e "${G}[+]${N} $*"; }
warn()  { echo -e "${Y}[!]${N} $*"; }
error() { echo -e "${R}[✗]${N} $*"; exit 1; }

[[ $EUID -eq 0 ]] || error "Run with sudo:  sudo ./init.sh"
U="${SUDO_USER:-}"
[[ -n "$U" && "$U" != root ]] || error "Run via sudo from your normal user, not as root directly."
H="$(getent passwd "$U" | cut -d: -f6)"
DOTFILES="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# run a command as the target user, ignoring the repo's ssh-rewriting .gitconfig
# so https clones work before ssh keys exist
as_user() { sudo -u "$U" -H env GIT_CONFIG_GLOBAL=/dev/null "$@"; }

# AUR helpers call sudo themselves; allow it without a password until we exit
SUDOERS_TMP=/etc/sudoers.d/99-dotfiles-init
echo "$U ALL=(ALL) NOPASSWD: ALL" > "$SUDOERS_TMP"
chmod 440 "$SUDOERS_TMP"
trap 'rm -f "$SUDOERS_TMP"' EXIT

# ---------------------------------------------------------------- packages
PACMAN_PKGS=(
    base-devel git curl wget unzip
    # Compositor & bar
    niri xwayland-satellite waybar
    # Notifications
    mako libnotify
    # Launcher
    rofi-wayland
    # Clipboard history
    cliphist wl-clipboard
    # Wallpaper & lock
    swaybg swaylock wlsunset
    # Terminal & shell
    ghostty zsh tmux fzf
    # Editor + tooling for nvim plugins / mason
    neovim tree-sitter-cli ripgrep fd gcc make nodejs npm python python-pip go
    # CLI tools
    lazygit btop k9s kubectl
    # Tray, clipboard & phone link
    kdeconnect
    networkmanager network-manager-applet wl-clipboard cliphist
    # Media & audio
    pipewire pipewire-pulse wireplumber playerctl pavucontrol
    # Brightness & sensors
    brightnessctl lm_sensors
    # Portals (screenshots, file pickers)
    xdg-desktop-portal xdg-desktop-portal-gnome
    # Fonts & icons
    ttf-jetbrains-mono-nerd noto-fonts noto-fonts-emoji papirus-icon-theme
    # Login screen & bluetooth
    ly terminus-font bluez bluez-utils blueman
    # Wallpaper palette + node version manager (sourced by .zshrc)
    matugen nvm
    # Misc
    polkit-gnome
)

AUR_PKGS=(
    wlogout   # waybar power button
    python-pywalfox  # live firefox colors from wallpaper (+ Pywalfox addon)
    zen-browser-bin  # firefox-based, workspaces + split view
)

info "Installing pacman packages..."
# pipewire-pulse replaces pulseaudio; --noconfirm answers "No" to the conflict prompt and aborts
mapfile -t PULSE < <(pacman -Qq | grep -E '^pulseaudio(-|$)' || true)
[[ ${#PULSE[@]} -eq 0 ]] || pacman -Rdd --noconfirm "${PULSE[@]}"
pacman -Syu --needed --noconfirm "${PACMAN_PKGS[@]}"

# AUR is best-effort: a broken AUR package must not stop the shell/config setup below
install_aur() {
    if ! command -v yay &>/dev/null && ! command -v paru &>/dev/null; then
        info "Installing yay..."
        local tmp; tmp="$(as_user mktemp -d)"
        as_user git clone --depth 1 https://aur.archlinux.org/yay-bin.git "$tmp/yay-bin" &&
            (cd "$tmp/yay-bin" && as_user makepkg -si --noconfirm)
        rm -rf "$tmp"
    fi
    local helper; helper="$(command -v yay || command -v paru)" || return 1
    info "Installing AUR packages via $(basename "$helper")..."
    as_user "$helper" -S --needed --noconfirm "${AUR_PKGS[@]}"
}
install_aur || warn "AUR install failed - rerun later: yay -S ${AUR_PKGS[*]}"

install -m 755 "$DOTFILES/scripts/tmux-sessionizer" /usr/local/bin/tmux-sessionizer

# ---------------------------------------------------------------- configs
info "Copying configs into $H..."
for d in niri waybar rofi mako ghostty gtk-3.0 gtk-4.0 nvim lazygit btop k9s git wallpapers; do
    as_user mkdir -p "$H/.config/$d"
    as_user cp -rT "$DOTFILES/$d" "$H/.config/$d"
    echo "  $d → $H/.config/$d"
done
as_user chmod +x "$H"/.config/niri/{wallpaper-picker,volume-osd,brightness-osd} "$H"/.config/waybar/modules/*.sh
as_user mkdir -p "$H/Pictures/Screenshots" "$H/scripts"
as_user cp -rT "$DOTFILES/scripts/tmux" "$H/scripts/tmux"

# browser profiles only exist after first launch
install_userjs() {  # $1 profile glob, $2 browser-specific user.js
    local prof; prof=$(ls -d $1 2>/dev/null | head -1)
    [[ -n "$prof" ]] || { warn "No profile for $2 yet - open the browser once, rerun"; return; }
    cat "$DOTFILES/$2" "$DOTFILES/firefox/privacy.js" | as_user tee "$prof/user.js" >/dev/null
    echo "  $2 + firefox/privacy.js → $prof/user.js"
}
install_userjs "$H/.mozilla/firefox/*.default-release" firefox/user.js
install_userjs "$H/.config/zen/*release*" zen/user.js
as_user pywalfox install || warn "pywalfox install failed"

# ---------------------------------------------------------------- shell
if [[ ! -d "$H/.oh-my-zsh" ]]; then
    info "Installing oh-my-zsh..."
    as_user git clone --depth 1 https://github.com/ohmyzsh/ohmyzsh.git "$H/.oh-my-zsh"
fi
ZC="$H/.oh-my-zsh/custom/plugins"
for repo in zsh-users/zsh-autosuggestions zsh-users/zsh-syntax-highlighting jocelynmallon/zshmarks; do
    [[ -d "$ZC/${repo#*/}" ]] || as_user git clone --depth 1 "https://github.com/$repo.git" "$ZC/${repo#*/}"
done
chsh -s /usr/bin/zsh "$U"

# ---------------------------------------------------------------- tmux / nvim
[[ -d "$H/.tmux/plugins/tpm" ]] || as_user git clone --depth 1 https://github.com/tmux-plugins/tpm "$H/.tmux/plugins/tpm"
as_user cp "$DOTFILES/.zshrc" "$DOTFILES/.tmux.conf" "$H/"
# install_plugins needs a running server to read tmux.conf; use a throwaway one
as_user tmux -L tpminit new-session -d -s init &&
    as_user tmux -L tpminit run-shell "$H/.tmux/plugins/tpm/bin/install_plugins" ||
    warn "tmux plugins failed - press prefix+I inside tmux"
as_user tmux -L tpminit kill-server 2>/dev/null || true

info "Installing nvim plugins..."
as_user nvim --headless "+Lazy! restore" +qa || warn "nvim plugin install failed - open nvim and run :Lazy"

# copied last: it rewrites https github/gitlab URLs to ssh, which breaks the clones above until keys exist
as_user cp "$DOTFILES/.gitconfig" "$H/.gitconfig"

# ---------------------------------------------------------------- system
info "Enabling services & dark mode..."
systemctl enable --now NetworkManager bluetooth
# ly login screen on tty2 (replaces the plain getty there); starts on next boot
systemctl disable getty@tty2.service 2>/dev/null || true
systemctl enable ly@tty2.service 2>/dev/null || systemctl enable ly.service
"$DOTFILES/ly.sh"
as_user dbus-run-session gsettings set org.gnome.desktop.interface color-scheme prefer-dark 2>/dev/null || true
as_user dbus-run-session gsettings set org.gnome.desktop.interface gtk-theme   Adwaita-dark 2>/dev/null || true
as_user dbus-run-session gsettings set org.gnome.desktop.interface icon-theme  Papirus-Dark 2>/dev/null || true
sensors-detect --auto >/dev/null 2>&1 || true

echo ""
info "Done! Next steps:"
echo "  1. Add your ssh key (~/.ssh) - .gitconfig pulls/pushes github/gitlab over ssh"
echo "  2. Reboot: ly login screen appears, pick niri, log in"
echo "  3. Pick wallpaper + apply palette:  Mod+Shift+W"
echo "  4. Firefox: install the Pywalfox addon (addons.mozilla.org/firefox/addon/pywalfox), click Fetch Pywal colors"
