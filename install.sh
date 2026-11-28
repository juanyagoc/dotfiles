#!/usr/bin/env bash
#
# install.sh (AI-generated, human-reviewed)
# Automatic dotfiles installer for macOS (Apple Silicon)
#
# Usage:
#   cd ~/dotfiles
#   chmod +x install.sh (execute permissions)
#   ./install.sh
#
# What it does:
#   1. Verifies that you are on macOS Apple Silicon (arm64)
#   2. Installs Homebrew if it doesn't exist
#   3. Installs everything listed in the Brewfile (brew bundle)
#   4. Installs what Homebrew can't provide: Alacritty, Sioyek and
#      JuliaMono Nerd Font (downloaded from their official GitHub releases)
#   5. Backs up your current configs before changing anything
#   6. Creates symlinks from .config/* to the dotfiles repo, and links the
#      personal LaTeX package juan.sty into the user-level TeX tree (TEXMFHOME)
#   7. Synchronizes LazyVim plugins in headless mode
#   8. Clones Powerlevel10k if not already present in oh-my-zsh/custom/themes
#
set -euo pipefail

# ────────────────────────────────────────────────────────────
# General Configuration
# ────────────────────────────────────────────────────────────
DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_SRC="$DOTFILES_DIR/.config"
CONFIG_DST="$HOME/.config"
BACKUP_DIR="$HOME/.dotfiles_backup_$(date +%Y%m%d_%H%M%S)"
TMP_DIR="$(mktemp -d)"
SUDO_KEEPALIVE_PID=""

# Single, idempotent cleanup: stop the sudo keep-alive, drop the cached sudo
# credentials and remove temp files. It is also called by hand before the final
# `exec`, because exec replaces the process and the EXIT trap would never run.
cleanup() {
  if [[ -n "$SUDO_KEEPALIVE_PID" ]]; then
    kill "$SUDO_KEEPALIVE_PID" 2>/dev/null || true
    SUDO_KEEPALIVE_PID=""
  fi
  sudo -k 2>/dev/null || true
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

# Colors for messages
c_info()  { printf "\033[1;34m[INFO]\033[0m %s\n" "$1"; }
c_ok()    { printf "\033[1;32m[ OK ]\033[0m %s\n" "$1"; }
c_warn()  { printf "\033[1;33m[WARN]\033[0m %s\n" "$1"; }
c_err()   { printf "\033[1;31m[ERR ]\033[0m %s\n" "$1"; }

# ────────────────────────────────────────────────────────────
# 1. Platform Check
# ────────────────────────────────────────────────────────────
c_info "Checking platform..."

if [[ "$(uname -s)" != "Darwin" ]]; then
  c_err "This script is intended for macOS only."
  exit 1
fi

if [[ "$(uname -m)" != "arm64" ]]; then
  c_err "This script is intended for Apple Silicon (arm64). Detected: $(uname -m)."
  exit 1
fi

c_ok "macOS Apple Silicon detected."

c_info "sudo for unattended installation..."
if ! sudo -v; then
  c_err "Administrator access is required (your user must be an admin)."
  exit 1
fi
while true; do sudo -n true; sleep 60; kill -0 "$$" || exit; done 2>/dev/null &
SUDO_KEEPALIVE_PID=$!

# ────────────────────────────────────────────────────────────
# 2. Homebrew
# ────────────────────────────────────────────────────────────
if [[ ! -x /opt/homebrew/bin/brew ]]; then
  c_info "Homebrew not found. Installing (non-interactive)..."
  NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  c_ok "Homebrew installed."
else
  c_ok "Homebrew is already installed."
fi
eval "$(/opt/homebrew/bin/brew shellenv)"

# ────────────────────────────────────────────────────────────
# 3. Brewfile
# ────────────────────────────────────────────────────────────
if [[ -f "$DOTFILES_DIR/Brewfile" ]]; then
  c_info "Installing packages from Brewfile (this might take a while)..."
  brew bundle --file="$DOTFILES_DIR/Brewfile"
  c_ok "Homebrew packages installed/updated."
else
  c_warn "Brewfile not found in $DOTFILES_DIR. Skipping this step."
fi

# ────────────────────────────────────────────────────────────
# 4. Apps and fonts that Homebrew can't provide
#     - Alacritty: the Homebrew cask is disabled
#     - Sioyek and JuliaMono Nerd Font: no cask available
#     All are downloaded from their official GitHub releases.
# ────────────────────────────────────────────────────────────
APPS_DST="/Applications"
FONTS_DST="$HOME/Library/Fonts"
SIOYEK_VERSION="v2.0.0"

download() {
  curl -fL --retry 3 --progress-bar -o "$2" "$1"
}

github_latest_tag() {
  local final
  final="$(curl -fsSL -o /dev/null -w '%{url_effective}' "https://github.com/$1/releases/latest")"
  printf '%s' "${final##*/}"
}

INSTALLED_APP=""
install_app_from_dmg() {
  local dmg="$1" mnt app
  mnt="$(mktemp -d "$TMP_DIR/mnt.XXXXXX")"
  hdiutil attach "$dmg" -nobrowse -readonly -quiet -mountpoint "$mnt"
  app="$(find "$mnt" -maxdepth 2 -name '*.app' -print -quit)"
  if [[ -z "$app" ]]; then
    hdiutil detach "$mnt" -quiet || true
    c_err "No .app found inside $(basename "$dmg")"
    return 1
  fi
  INSTALLED_APP="$APPS_DST/$(basename "$app")"
  rm -rf "$INSTALLED_APP"
  ditto "$app" "$INSTALLED_APP"
  hdiutil detach "$mnt" -quiet || true
  xattr -cr "$INSTALLED_APP"
}

# ---- Alacritty ----
if [[ -d "$APPS_DST/Alacritty.app" ]]; then
  c_ok "Alacritty is already installed."
else
  c_info "Installing Alacritty from GitHub releases..."
  ALACRITTY_TAG="$(github_latest_tag alacritty/alacritty)"
  download "https://github.com/alacritty/alacritty/releases/download/$ALACRITTY_TAG/Alacritty-$ALACRITTY_TAG.dmg" "$TMP_DIR/alacritty.dmg"
  install_app_from_dmg "$TMP_DIR/alacritty.dmg"
  c_ok "Alacritty $ALACRITTY_TAG installed."
fi

# ---- Sioyek ----
if [[ -d "$APPS_DST/sioyek.app" || -d "$APPS_DST/Sioyek.app" ]]; then
  c_ok "Sioyek is already installed."
else
  c_info "Installing Sioyek $SIOYEK_VERSION from GitHub releases..."
  download "https://github.com/ahrm/sioyek/releases/download/v2.0.0/sioyek-release-mac.zip" "$TMP_DIR/sioyek.zip"
  unzip -q "$TMP_DIR/sioyek.zip" -d "$TMP_DIR/sioyek"
  install_app_from_dmg "$(find "$TMP_DIR/sioyek" -name '*.dmg' -print -quit)"
  c_ok "Sioyek installed at $INSTALLED_APP."
fi

# ---- JuliaMono Nerd Font (Mono variant -> "JuliaMono Nerd Font Mono") ----
if compgen -G "$FONTS_DST/JuliaMonoNerdFontMono-*.ttf" > /dev/null; then
  c_ok "JuliaMono Nerd Font is already installed."
else
  c_info "Installing JuliaMono Nerd Font..."
  mkdir -p "$FONTS_DST"
  download "https://github.com/mietzen/juliamono-nerd-font/releases/latest/download/fonts.zip" "$TMP_DIR/fonts.zip"
  unzip -q -o "$TMP_DIR/fonts.zip" 'JuliaMonoNerdFontMono-*.ttf' -d "$FONTS_DST"
  c_ok "JuliaMono Nerd Font Mono installed in $FONTS_DST."
fi

# ────────────────────────────────────────────────────────────
# 5. Safe symlink function with backup
# ────────────────────────────────────────────────────────────
link_item() {
  local src="$1"
  local dst="$2"

  if [[ ! -e "$src" ]]; then
    c_warn "Source does not exist: $src (skipping)"
    return
  fi

  # If it is already exactly the correct symlink, do nothing
  if [[ -L "$dst" && "$(readlink "$dst")" == "$src" ]]; then
    c_ok "Already correctly linked: $dst"
    return
  fi

  # If something exists (broken symlink, real folder, real file) -> backup
  if [[ -e "$dst" || -L "$dst" ]]; then
    mkdir -p "$BACKUP_DIR"
    mkdir -p "$(dirname "$BACKUP_DIR/${dst#$HOME/}")"
    mv "$dst" "$BACKUP_DIR/$(basename "$dst")_$(date +%s)" 2>/dev/null || mv "$dst" "$BACKUP_DIR/"
    c_warn "Backup created for: $dst"
  fi

  mkdir -p "$(dirname "$dst")"
  ln -s "$src" "$dst"
  c_ok "Symlink: $dst -> $src"
}

# ────────────────────────────────────────────────────────────
# 6. Configuration Symlinks
# ────────────────────────────────────────────────────────────
c_info "Creating configuration symlinks..."

mkdir -p "$CONFIG_DST"

link_item "$CONFIG_SRC/alacritty"     "$CONFIG_DST/alacritty"
link_item "$CONFIG_SRC/fastfetch"     "$CONFIG_DST/fastfetch"
link_item "$CONFIG_SRC/nvim"          "$CONFIG_DST/nvim"
link_item "$CONFIG_SRC/tmux"          "$CONFIG_DST/tmux"
link_item "$CONFIG_SRC/zsh"           "$CONFIG_DST/zsh"
link_item "$CONFIG_SRC/homebrew"      "$CONFIG_DST/homebrew"

# ────────────────────────────────────────────────────────────
# 6b. ~/.zshenv - required for zsh (and the Oh My Zsh installer)
#     to know where ZDOTDIR is BEFORE touching .zshrc
# ────────────────────────────────────────────────────────────
ZSHENV_PATH="$HOME/.zshenv"

read -r -d '' XDG_BLOCK << 'EOF' || true

# --- XDG Base Directory Specification ---
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_CACHE_HOME="$HOME/.cache"
export XDG_DATA_HOME="$HOME/.local/share"
export XDG_STATE_HOME="$HOME/.local/state"
export ZDOTDIR="$HOME/.config/zsh"
EOF

if [[ -f "$ZSHENV_PATH" ]]; then
  if grep -qF 'ZDOTDIR' "$ZSHENV_PATH"; then
    c_ok "$HOME/.zshenv already defines ZDOTDIR."
  else
    mkdir -p "$BACKUP_DIR"
    cp "$ZSHENV_PATH" "$BACKUP_DIR/.zshenv_$(date +%s)"
    c_warn "Backup of existing ~/.zshenv created."
    
    echo "$XDG_BLOCK" >> "$ZSHENV_PATH"
    c_ok "$HOME/.zshenv updated with XDG variables and ZDOTDIR."
  fi
else
  echo "$XDG_BLOCK" > "$ZSHENV_PATH"
  c_ok "$HOME/.zshenv created with XDG variables and ZDOTDIR."
fi

# Export ZDOTDIR in THIS session of the script as well (the file above
# is only read when launching a new shell, not in this process)
export ZDOTDIR="$CONFIG_DST/zsh"

# ─────────────────────────────────────────────────────────────────
# 6c. Oh My Zsh - official installation + versioned custom/ overlay
# ─────────────────────────────────────────────────────────────────
OMZ_DST="$CONFIG_DST/oh-my-zsh"

if [[ ! -d "$OMZ_DST" ]]; then
  c_info "Installing Oh My Zsh (official)..."
  ZSH="$OMZ_DST" RUNZSH=no CHSH=no KEEP_ZSHRC=yes \
    sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"
  c_ok "Oh My Zsh installed in $OMZ_DST"
else
  c_ok "Oh My Zsh is already installed in $OMZ_DST"
fi

# Replace the default custom/ with our versioned folder from the repo
if [[ -d "$OMZ_DST/custom" && ! -L "$OMZ_DST/custom" ]]; then
  mkdir -p "$BACKUP_DIR"
  mv "$OMZ_DST/custom" "$BACKUP_DIR/oh-my-zsh-custom_$(date +%s)"
  c_warn "Default Oh My Zsh custom/ folder moved to backup."
fi
link_item "$CONFIG_SRC/oh-my-zsh/custom" "$OMZ_DST/custom"

# ────────────────────────────────────────────────────────────
# 6d. Personal LaTeX package (juan.sty) in the user-level TeX tree
#     TEXMFHOME is the personal tree TeX searches automatically (no sudo,
#     no texhash), so pdflatex, latexmk, VimTeX and TeXShop all find
#     \usepackage{juan} without extra configuration.
#     Repo layout mirrors the tree: texmf/tex/latex/juan/juan.sty
# ────────────────────────────────────────────────────────────
# kpsewhich may not be on the PATH yet (shell opened before TeX was installed)
KPSEWHICH="$(command -v kpsewhich || true)"
if [[ -z "$KPSEWHICH" && -x /Library/TeX/texbin/kpsewhich ]]; then
  KPSEWHICH="/Library/TeX/texbin/kpsewhich"
fi

# Ask TeX where the personal tree is; fall back to the MacTeX default
TEXMFHOME_DIR=""
if [[ -n "$KPSEWHICH" ]]; then
  TEXMFHOME_DIR="$("$KPSEWHICH" -var-value TEXMFHOME 2>/dev/null || true)"
fi
TEXMFHOME_DIR="${TEXMFHOME_DIR:-$HOME/Library/texmf}"
TEXMFHOME_DIR="${TEXMFHOME_DIR/#\~/$HOME}"

# Symlink (like everything else here) so edits in the repo apply immediately.
# link_item creates the missing folders and backs up anything already there.
link_item "$DOTFILES_DIR/texmf/tex/latex/juan" "$TEXMFHOME_DIR/tex/latex/juan"

if [[ -n "$KPSEWHICH" ]]; then
  JUAN_STY="$("$KPSEWHICH" juan.sty 2>/dev/null || true)"
  if [[ -n "$JUAN_STY" ]]; then
    c_ok "TeX finds juan.sty at: $JUAN_STY"
  else
    c_warn "TeX does not find juan.sty yet. Check: kpsewhich -var-value TEXMFHOME"
  fi
else
  c_info "No TeX distribution found yet: juan.sty will be picked up as soon as one is installed."
fi

# ────────────────────────────────────────────────────────────
# 7. Third-party themes/frameworks not versioned (vendored)
# ────────────────────────────────────────────────────────────

# Powerlevel10k
P10K_DIR="$CONFIG_DST/oh-my-zsh/custom/themes/powerlevel10k"
if [[ ! -d "$P10K_DIR" ]]; then
  c_info "Powerlevel10k not found in custom/themes. Cloning..."
  git clone --depth=1 https://github.com/romkatv/powerlevel10k.git "$P10K_DIR"
  c_ok "Powerlevel10k cloned."
else
  c_ok "Powerlevel10k already present."
fi

# zsh-autosuggestions
AUTOSUGGESTIONS_DIR="$CONFIG_DST/oh-my-zsh/custom/plugins/zsh-autosuggestions"
if [[ ! -d "$AUTOSUGGESTIONS_DIR" ]]; then
  c_info "Cloning zsh-autosuggestions..."
  git clone --depth=1 https://github.com/zsh-users/zsh-autosuggestions.git "$AUTOSUGGESTIONS_DIR"
  c_ok "zsh-autosuggestions cloned."
else
  c_ok "zsh-autosuggestions already present."
fi

# zsh-syntax-highlighting
SYNTAX_HL_DIR="$CONFIG_DST/oh-my-zsh/custom/plugins/zsh-syntax-highlighting"
if [[ ! -d "$SYNTAX_HL_DIR" ]]; then
  c_info "Cloning zsh-syntax-highlighting..."
  git clone --depth=1 https://github.com/zsh-users/zsh-syntax-highlighting.git "$SYNTAX_HL_DIR"
  c_ok "zsh-syntax-highlighting cloned."
else
  c_ok "zsh-syntax-highlighting already present."
fi

# ────────────────────────────────────────────────────────────
# 8. LazyVim: headless sync of plugins using lazy-lock.json
# ────────────────────────────────────────────────────────────
if command -v nvim &>/dev/null; then
  c_info "Synchronizing LazyVim plugins (headless)..."
  nvim --headless "+Lazy! sync" +qa || c_warn "Lazy sync completed with warnings, check manually with :Lazy"
  c_ok "Neovim plugins synchronized."
else
  c_warn "nvim is not available in the PATH yet (did brew bundle install it? check the Brewfile). Run ':Lazy sync' manually the first time you open nvim."
fi

# ────────────────────────────────────────────────────────────
# Final Summary
# ────────────────────────────────────────────────────────────
echo ""
c_ok "Installation completed."
if [[ -d "$BACKUP_DIR" ]]; then
  c_info "A backup of your previous configs was created at: $BACKUP_DIR"
fi
c_info "Open Alacritty and select the 'JuliaMono Nerd Font Mono' font in alacritty.toml if it is not already configured."
c_info "Verify inside .config/zsh/.zshrc that ZSH=\"$CONFIG_DST/oh-my-zsh\""

# ────────────────────────────────────────────────────────────
# 9. Load the new environment
#    This script runs in a CHILD process, so it cannot change the PATH or the
#    variables of the terminal that launched it. ~/.zshenv (ZDOTDIR, XDG_*),
#    Homebrew's PATH, Oh My Zsh, the theme and the plugins are only read when
#    a zsh process STARTS. So we replace this process with a fresh login zsh.
# ────────────────────────────────────────────────────────────
if [[ -t 0 && -t 1 ]]; then
  c_info "Starting a fresh login zsh to load everything (type 'exit' to go back to the previous shell)..."
  cleanup   # exec replaces this process: the EXIT trap would never run
  exec /bin/zsh -l
else
  c_info "Run 'exec zsh -l' (or open a NEW terminal) to load ~/.zshenv, Homebrew's PATH and Oh My Zsh."
fi

