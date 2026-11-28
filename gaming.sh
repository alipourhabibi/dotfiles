#!/usr/bin/env bash
# gaming.sh, nvidia driver, steam and gaming tools.
# Usage (as your normal user, from the cloned repo):  sudo ./gaming.sh
set -euo pipefail

G='\033[0;32m'; Y='\033[1;33m'; R='\033[0;31m'; N='\033[0m'
info()  { echo -e "${G}[+]${N} $*"; }
warn()  { echo -e "${Y}[!]${N} $*"; }
error() { echo -e "${R}[✗]${N} $*"; exit 1; }

[[ $EUID -eq 0 ]] || error "Run with sudo:  sudo ./gaming.sh"
U="${SUDO_USER:-}"
[[ -n "$U" && "$U" != root ]] || error "Run via sudo from your normal user, not as root directly."

# ---------------------------------------------------------------- multilib
if ! grep -q '^\[multilib\]' /etc/pacman.conf; then
    info "Enabling multilib..."
    cp /etc/pacman.conf /etc/pacman.conf.bak
    sed -i '/^#\[multilib\]/,/^#Include/ s/^#//' /etc/pacman.conf
fi

# ---------------------------------------------------------------- packages
PACMAN_PKGS=(
    # Nvidia
    nvidia-open nvidia-utils lib32-nvidia-utils nvidia-prime
    # Intel
    vulkan-intel lib32-vulkan-intel lib32-mesa intel-media-driver
    # Gaming
    steam gamemode lib32-gamemode mangohud lib32-mangohud gamescope
    # Wine & launchers
    lutris wine winetricks umu-launcher protontricks
    # Fonts
    ttf-liberation
)

AUR_PKGS=(
    heroic-games-launcher-bin  # epic/gog
    protonup-qt                # proton-ge
)

info "Installing pacman packages..."
pacman -Syu --needed --noconfirm "${PACMAN_PKGS[@]}"
usermod -aG gamemode "$U"

info "Installing AUR packages..."
sudo -u "$U" -H yay -S --needed --noconfirm "${AUR_PKGS[@]}" || warn "AUR install failed, rerun later: yay -S ${AUR_PKGS[*]}"

# ---------------------------------------------------------------- games folder
H="$(getent passwd "$U" | cut -d: -f6)"
DOTFILES="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
info "Creating $H/Games..."
sudo -u "$U" mkdir -p "$H"/Games/{steam,lutris,prefixes}
# installers and backups live on the hdd when it is mounted
if mountpoint -q /mnt/data; then
    sudo -u "$U" mkdir -p /mnt/data/Games/{installers,backups}
    [[ -e "$H/Games/installers" ]] || sudo -u "$U" ln -s /mnt/data/Games/installers "$H/Games/installers"
    [[ -e "$H/Games/backups" ]]    || sudo -u "$U" ln -s /mnt/data/Games/backups "$H/Games/backups"
else
    sudo -u "$U" mkdir -p "$H"/Games/{installers,backups}
fi
install -m 755 "$DOTFILES/scripts/game" /usr/local/bin/game

# lutris defaults: install into ~/Games/lutris, run on the nvidia gpu (same env as prime-run)
LUTRIS_CONF="$H/.local/share/lutris/system.yml"
if [[ ! -f "$LUTRIS_CONF" ]]; then
    sudo -u "$U" mkdir -p "$(dirname "$LUTRIS_CONF")"
    sudo -u "$U" tee "$LUTRIS_CONF" >/dev/null <<EOF
system:
  game_path: $H/Games/lutris
  gamemode: true
  env:
    __NV_PRIME_RENDER_OFFLOAD: '1'
    __GLX_VENDOR_LIBRARY_NAME: nvidia
    __VK_LAYER_NV_optimus: NVIDIA_only
EOF
fi

# ---------------------------------------------------------------- nvidia power
# gpu sleeps when no game uses it; less heat, fan noise and battery drain
install -m 644 "$DOTFILES/nvidia/nvidia-pm.conf" /etc/modprobe.d/nvidia-pm.conf
install -m 644 "$DOTFILES/nvidia/80-nvidia-pm.rules" /etc/udev/rules.d/80-nvidia-pm.rules

# ---------------------------------------------------------------- ly
"$DOTFILES/ly.sh" --no-initramfs

# ---------------------------------------------------------------- initramfs
# kms hook loads nouveau early and blocks nvidia
if grep -qE '^HOOKS=.*\bkms\b' /etc/mkinitcpio.conf; then
    cp /etc/mkinitcpio.conf /etc/mkinitcpio.conf.bak
    sed -i -E '/^HOOKS=/ s/ kms\b//' /etc/mkinitcpio.conf
fi
info "Rebuilding initramfs..."
mkinitcpio -P

echo ""
info "Done! Next steps:"
echo "  1. Reboot"
echo "  2. Check:  nvidia-smi"
echo "  3. Steam: Settings → Storage → add $H/Games/steam, make it default"
echo "  4. Steam launch options:  prime-run gamemoderun mangohud %command%"
echo "  5. Your own exes:  game new <name>  then  game run <name> setup.exe"
