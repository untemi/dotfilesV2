#!/usr/bin/env bash
set -euo pipefail

DOTFILES_REPO="https://github.com/andro404-MC/dotfilesV2"
DOTFILES_DIR="$HOME/.local/share/dotfiles"
BACKUP_DIR="$HOME/.dotfiles-backup"
RUMPOWERED_KEY="cc7a2968b28a04b3"

PACKAGES=(
  # Base & system
  base base-devel git dash zsh uwsm flatpak fuse2 man-db pacman-contrib
  realtime-privileges gamemode at wget aria2 unzip 7zip unrar ouch
  networkmanager network-manager-applet nm-connection-editor
  hostapd dnsmasq geoclue gnome-keyring udiskie libayatana-appindicator

  # Wayland / Sway / Hyprland / Noctalia
  sway swaybg swayidle sway-contrib autotiling
  hyprland hypridle hyprlock hyprpaper
  noctalia waybar rofi bemenu-wayland
  wl-clipboard wl-clip-persist cliphist slurp
  xorg-xwayland xorg-xrdb xorg-xev
  xdg-desktop-portal-wlr xdg-desktop-portal-gtk xdg-user-dirs
  brightnessctl opentabletdriver

  # Theming, GTK, Qt & fonts
  nwg-look adw-gtk-theme papirus-icon-theme
  qt6ct-kde breeze qt5-wayland
  otf-font-awesome ttf-jetbrains-mono-nerd ttf-ubuntu-font-family
  noto-fonts noto-fonts-cjk ttf-apple-emoji

  # Terminals, shell & CLI tools
  foot alacritty starship zoxide fzf ripgrep fd bat eza less
  zsh-autosuggestions zsh-history-substring-search zsh-fast-syntax-highlighting
  neovim vim yazi btop htop fastfetch cfonts mdcat wiki-tui mprocs-bin
  trashy caligula dragon-drop perl-image-exiftool resvg imagemagick
  hunspell-en_us glance-bin

  # Dev toolchains
  go nodejs npm pnpm luarocks tree-sitter-cli

  # Audio & media
  pipewire-alsa pipewire-jack pipewire-pulse alsa-utils pavucontrol
  noise-suppression-for-voice espeak-ng
  gst-plugins-{base,good,bad,ugly} gst-libav
  mpd mpc mpd-mpris rmpc ncmpcpp
  mpv mpv-mpris yt-dlp imv nsxiv tumbler ffmpegthumbnailer

  # GUI apps
  helium-browser-bin luciole-git nemo nemo-engrampa engrampa
  keepassxc qbittorrent
  zathura zathura-cb zathura-ps zathura-djvu zathura-pdf-poppler
)

step() { printf '\n\033[1;34m==>\033[0m \033[1m%s\033[0m\n' "$1"; }
info() { printf '  \033[32m->\033[0m %s\n' "$1"; }
warn() { printf '  \033[33m[!]\033[0m %s\n' "$1"; }

config() {
  git --git-dir="$DOTFILES_DIR" --work-tree="$HOME" "$@"
}

setup_dotfiles() {
  step "Dotfiles"
  sudo pacman --needed -S --noconfirm git

  if [[ ! -d "$DOTFILES_DIR" ]]; then
    info "Cloning $DOTFILES_REPO"
    git clone --bare "$DOTFILES_REPO" "$DOTFILES_DIR"
  else
    info "Dotfiles repo already exists, skipping clone"
  fi

  if config checkout 2>/dev/null; then
    info "Checked out dotfiles"
  else
    warn "Backing up conflicting files to $BACKUP_DIR"
    mkdir -p "$BACKUP_DIR"
    local conflicts
    conflicts="$(config checkout 2>&1 | sed -n 's/^\t//p' || true)"
    while IFS= read -r f; do
      [[ -z "$f" ]] && continue
      mkdir -p "$BACKUP_DIR/$(dirname "$f")"
      mv "$HOME/$f" "$BACKUP_DIR/$f"
    done <<< "$conflicts"
    config checkout
  fi

  config config status.showUntrackedFiles no
}

setup_pacman_and_paru() {
  step "Pacman repos & paru"
  if ! grep -q '^\[rumpowered\]' /etc/pacman.conf; then
    info "Adding [rumpowered] repo"
    printf '\n[rumpowered]\nServer = https://jc141x.github.io/rumpowered-packages/$arch\n' | sudo tee -a /etc/pacman.conf >/dev/null
    sudo pacman-key --recv-keys "$RUMPOWERED_KEY"
    sudo pacman-key --lsign-key "$RUMPOWERED_KEY"
  else
    info "[rumpowered] repo already configured"
  fi

  info "Enabling [multilib] and updating system"
  sudo sed -i "/\[multilib\]/,/Include/"'s/^#//' /etc/pacman.conf
  sudo pacman -Syyu --noconfirm

  info "Installing paru"
  sudo pacman --needed -S --noconfirm paru
}

setup_rust() {
  step "Rust toolchain"
  paru --needed -S --noconfirm rustup
  rustup install stable
  rustup default stable
}

install_packages() {
  step "Packages (${#PACKAGES[@]})"
  paru --needed -S --noconfirm "${PACKAGES[@]}"
}

setup_user_env() {
  step "User environment"
  info "Adding $USER to realtime group"
  sudo gpasswd -a "$USER" realtime

  info "Enabling gamemoded user service"
  systemctl --user enable --now gamemoded.service

  info "Installing Yazi plugins & flavors"
  ya pkg install

  info "Initializing zsh history & mpd playlists"
  mkdir -p "$HOME/.local/share/zsh" "$HOME/.local/share/mpd/playlists"
  touch "$HOME/.local/share/zsh/history"

  info "Refreshing font cache & XDG user dirs"
  fc-cache -fr
  xdg-user-dirs-update

  info "Disabling GTK middle-click paste"
  gsettings set org.gnome.desktop.interface gtk-enable-primary-paste false
}

setup_system_links() {
  step "System symlinks"
  info "Pointing /usr/bin/sh to dash (+ pacman hook)"
  sudo ln -sfT dash /usr/bin/sh
  sudo mkdir -p /etc/pacman.d/hooks
  sudo tee /etc/pacman.d/hooks/bash-update.hook >/dev/null <<'EOF'
[Trigger]
Type = Package
Operation = Install
Operation = Upgrade
Target = bash

[Action]
Description = Re-pointing /bin/sh symlink to dash...
When = PostTransaction
Exec = /usr/bin/ln -sfT dash /usr/bin/sh
Depends = dash
EOF

  info "Linking foot -> xterm and trashy -> trash"
  sudo ln -sf /usr/bin/foot /usr/bin/xterm
  sudo ln -sf /usr/bin/trashy /usr/bin/trash
}

setup_doas() {
  step "doas"
  info "Installing opendoas & doasedit-alternative"
  paru --needed -S --noconfirm opendoas doasedit-alternative

  info "Writing /etc/doas.conf"
  echo 'permit persist setenv {PATH=/usr/local/bin:/usr/local/sbin:/usr/bin:/usr/sbin} :wheel' | sudo tee /etc/doas.conf >/dev/null

  info "Replacing sudo with doas-sudo-shim"
  paru --needed -S doas-sudo-shim
}

main() {
  cd "$HOME"
  setup_dotfiles
  setup_pacman_and_paru
  setup_rust
  install_packages
  setup_user_env
  setup_system_links
  setup_doas
  step "Done"
}

main "$@"
