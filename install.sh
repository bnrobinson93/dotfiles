#!/bin/bash
# Fresh-machine setup: system packages and mise, then `mise run bootstrap` does the rest.
# CI runs this same script with stdin closed, which skips every prompt.
set -euo pipefail

repo="$HOME/.dotfiles"
if [[ ! -d "$repo" ]]; then
  echo "Clone this repo to $repo first; the mise tasks run from there." >&2
  exit 1
fi

echo Installing system packages...
packages=(git zsh fish ripgrep tmux stow curl wget jq)
if type apt >/dev/null 2>&1; then
  sudo apt-get update -q
  sudo apt-get install -y -q "${packages[@]}"
elif type pacman >/dev/null 2>&1; then
  sudo pacman -S --noconfirm --needed "${packages[@]}" mise
else
  echo "Couldn't detect package manager; install ${packages[*]} manually and re-run." >&2
  exit 1
fi

if [[ "$(uname -a)" == *WSL* ]]; then
  echo "Detected WSL, installing build dependencies..."
  sudo apt-get install -y -q build-essential libssl-dev libffi-dev python3-dev
fi

export PATH="$HOME/.local/bin:$HOME/.local/share/mise/shims:$PATH"
if ! command -v mise >/dev/null 2>&1; then
  echo Installing mise...
  curl -fsSL https://mise.run | sh
fi
mise trust "$repo/mise/config.toml"

echo Clearing install files to avoid stow conflicts...
for path in fish ghostty git kitty nvim mise tmux starship.toml; do
  rm -rf "${HOME:?}/.config/$path"
done

# Debian-family homes get /etc/skel's ~/.profile, and a real file there makes
# `stow -t ~ zsh` refuse the whole package. It may hold the user's own PATH
# lines, so move it aside rather than deleting it.
if [[ -f "$HOME/.profile" && ! -L "$HOME/.profile" ]]; then
  backup="$HOME/.profile.bak.$(date +%s)"
  echo "Existing ~/.profile moved to $backup"
  mv "$HOME/.profile" "$backup"
fi

# The stowed git config rewrites https GitHub URLs to ssh, and a machine whose SSH key
# was skipped (or CI, which has none) would fail every clone in bootstrap.
cd "$repo"
GIT_CONFIG_GLOBAL=/dev/null mise run bootstrap
