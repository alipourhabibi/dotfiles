#!/usr/bin/env bash
# ly.sh - ly login screen theme and console font.
# Usage:  sudo ./ly.sh  (--no-initramfs when the caller rebuilds it)
set -euo pipefail

G='\033[0;32m'; Y='\033[1;33m'; R='\033[0;31m'; N='\033[0m'
info()  { echo -e "${G}[+]${N} $*"; }
warn()  { echo -e "${Y}[!]${N} $*"; }
error() { echo -e "${R}[✗]${N} $*"; exit 1; }

[[ $EUID -eq 0 ]] || error "Run with sudo:  sudo ./ly.sh"
DOTFILES="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

info "Installing ly theme..."
pacman -S --needed --noconfirm ly terminus-font
install -m 644 "$DOTFILES/ly/config.ini" /etc/ly/config.ini
# bigger console font for ly; sd-vconsole bakes it into the initramfs
install -m 644 "$DOTFILES/vconsole.conf" /etc/vconsole.conf

if [[ "${1:-}" != --no-initramfs ]]; then
    info "Rebuilding initramfs..."
    mkinitcpio -P
fi
