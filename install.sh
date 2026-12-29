#!/bin/bash

# Get the absolute path of the directory where install.sh is located
DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"

# Pinned for both the Mac and containers, so they can't drift: nvim plugins are locked against this Neovim,
# and both sides share each project's .jj folder. To upgrade, bump here, rerun install.sh on the Mac, then `devc -r`
NVIM_VERSION=0.12.5
JJ_VERSION=0.45.1

link_dotfiles() {
  mkdir -p ~/.config/git ~/.config/jj

  # Clean up old target links/directories
  rm -rf ~/.config/nvim ~/.zshrc ~/.tmux.conf ~/.config/starship.toml ~/.devcontainer_template ~/.config/git/config ~/.config/jj/config.toml

  # Create symlinks using exact current path
  ln -sfn "$DIR/nvim" ~/.config/nvim
  ln -sf "$DIR/starship.toml" ~/.config/starship.toml
  ln -sf "$DIR/.tmux.conf" ~/.tmux.conf
  ln -sf "$DIR/.zshrc" ~/.zshrc
  ln -sf "$DIR/.devcontainer_template" ~/.devcontainer_template
  ln -sf "$DIR/git/config" ~/.config/git/config
  ln -sf "$DIR/jj/config.toml" ~/.config/jj/config.toml

  # Claude Code: link individual items only, since ~/.claude also holds credentials, history and sessions
  CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
  mkdir -p "$CLAUDE_DIR"
  for item in settings.json CLAUDE.md commands themes; do
    rm -rf "$CLAUDE_DIR/$item"
    ln -sfn "$DIR/claude/$item" "$CLAUDE_DIR/$item"
  done

  # Antigravity: link individual items only, since ~/.gemini/config also holds local config and state
  mkdir -p ~/.gemini/config
  rm -rf ~/.gemini/config/GEMINI.md
  ln -sf "$DIR/gemini/GEMINI.md" ~/.gemini/config/GEMINI.md

  # Antigravity CLI: merge shared settings into settings.json without overwriting machine-local keys (e.g. trustedWorkspaces)
  if command -v python3 >/dev/null 2>&1; then
    mkdir -p ~/.gemini/antigravity-cli
    python3 - ~/.gemini/antigravity-cli/settings.json <<'PY'
import json, os, stat, sys, tempfile

path = sys.argv[1]
data = {}
mode = 0o600
if os.path.exists(path):
    mode = stat.S_IMODE(os.stat(path).st_mode)
    with open(path, "r", encoding="utf-8") as f:
        raw = f.read().strip()
    if raw:
        try:
            data = json.loads(raw)
        except json.JSONDecodeError as e:
            print(f"Warning: skipping {path} (invalid JSON: {e})", file=sys.stderr)
            sys.exit(0)
        if not isinstance(data, dict):
            print(f"Warning: skipping {path} (expected JSON object)", file=sys.stderr)
            sys.exit(0)

if data.get("notifications") is True:
    sys.exit(0)

data["notifications"] = True
fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".settings.", suffix=".tmp")
try:
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2)
        f.write("\n")
    os.chmod(tmp, mode)
    os.replace(tmp, path)
except Exception:
    os.unlink(tmp)
    raise
PY
  fi
}

if [[ "${1:-}" == "--links" ]]; then
  link_dotfiles
  exit 0
fi

# Linux (devcontainers): install personal tools, so any Debian/Ubuntu devcontainer image gets them
# `devc` clones this repo into every container and runs this script (see --dotfiles-repository)
if [[ "$(uname)" == "Linux" ]]; then
  sudo apt-get update && sudo apt-get install -y --no-install-recommends \
    build-essential \
    curl \
    git \
    htop \
    unzip \
    wget \
    zsh \
    figlet \
    ripgrep \
    fd-find \
    python3-pip \
    clangd \
    tmux \
    && sudo rm -rf /var/lib/apt/lists/*

  ARCH=$(uname -m)
  if [ "$ARCH" = "aarch64" ] || [ "$ARCH" = "arm64" ]; then
    NVIM_ARCH=arm64 TS_ARCH=arm64 JJ_ARCH=aarch64
  else
    NVIM_ARCH=x86_64 TS_ARCH=x64 JJ_ARCH=x86_64
  fi

  # Native Neovim binary
  curl -fsSL https://github.com/neovim/neovim/releases/download/v$NVIM_VERSION/nvim-linux-$NVIM_ARCH.tar.gz | sudo tar -C /opt -xz
  sudo ln -sf /opt/nvim-linux-$NVIM_ARCH/bin/nvim /usr/local/bin/nvim

  # tree-sitter CLI (nvim-treesitter uses it to build parsers; prebuilt binaries need glibc 2.39+)
  curl -fsSL https://github.com/tree-sitter/tree-sitter/releases/latest/download/tree-sitter-linux-$TS_ARCH.gz | gunzip | sudo tee /usr/local/bin/tree-sitter >/dev/null
  sudo chmod +x /usr/local/bin/tree-sitter

  # Jujutsu (jj)
  curl -fsSL https://github.com/jj-vcs/jj/releases/download/v$JJ_VERSION/jj-v$JJ_VERSION-$JJ_ARCH-unknown-linux-musl.tar.gz | sudo tar -xz -C /usr/local/bin ./jj

  # Starship prompt & zsh-autosuggestions
  curl -sS https://starship.rs/install.sh | sudo sh -s -- -y
  [ -d /usr/share/zsh-autosuggestions ] || sudo git clone https://github.com/zsh-users/zsh-autosuggestions /usr/share/zsh-autosuggestions

  # New Docker volumes mounted at config dirs are owned by root
  CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
  sudo mkdir -p "$CLAUDE_DIR" "$HOME/.gemini" && sudo chown "$(id -u):$(id -g)" "$CLAUDE_DIR" "$HOME/.gemini"

  # Claude Code & Antigravity CLI (native installers -> ~/.local/bin/{claude,agy})
  curl -fsSL https://claude.ai/install.sh | bash
  curl -fsSL https://antigravity.google/cli/install.sh | bash
fi

link_dotfiles

# macOS: what Claude Code's /terminal-setup does for iTerm2 (lets /copy write to the clipboard)
# Note: per-profile iTerm2 alert settings (Silence Bell, Filter Alerts) live inside New Bookmarks and
# are overwritten if edited via defaults while iTerm2 is running, so configure those in iTerm2 Settings.
if [[ "$(uname)" == "Darwin" ]]; then
  defaults write com.googlecode.iterm2 AllowClipboardAccess -bool true

  # Neovim & jj from the same pinned releases as containers, instead of Homebrew (~/.local/bin is first on PATH)
  if [ "$(uname -m)" = "arm64" ]; then
    NVIM_ARCH=arm64 TS_ARCH=arm64 JJ_ARCH=aarch64
  else
    NVIM_ARCH=x86_64 TS_ARCH=x64 JJ_ARCH=x86_64
  fi
  mkdir -p ~/.local/opt ~/.local/bin
  rm -rf ~/.local/opt/nvim-macos-$NVIM_ARCH
  curl -fsSL https://github.com/neovim/neovim/releases/download/v$NVIM_VERSION/nvim-macos-$NVIM_ARCH.tar.gz | tar -C ~/.local/opt -xz
  ln -sf ~/.local/opt/nvim-macos-$NVIM_ARCH/bin/nvim ~/.local/bin/nvim
  curl -fsSL https://github.com/tree-sitter/tree-sitter/releases/latest/download/tree-sitter-macos-$TS_ARCH.gz | gunzip > ~/.local/bin/tree-sitter
  chmod +x ~/.local/bin/tree-sitter
  curl -fsSL https://github.com/jj-vcs/jj/releases/download/v$JJ_VERSION/jj-v$JJ_VERSION-$JJ_ARCH-apple-darwin.tar.gz | tar -xz -C ~/.local/bin ./jj

  # tmux plugin manager (plugins are listed in .tmux.conf; prefix + I installs them)
  [ -d ~/.tmux/plugins/tpm ] || git clone https://github.com/tmux-plugins/tpm ~/.tmux/plugins/tpm
  ~/.tmux/plugins/tpm/bin/install_plugins

  # tmux-fingers needs its binary; fetch it now instead of via the interactive wizard
  [ -x ~/.tmux/plugins/tmux-fingers/bin/tmux-fingers ] || ~/.tmux/plugins/tmux-fingers/install-wizard.sh download-binary
fi

if [[ "$(uname)" == "Linux" ]]; then
  # Lock down the clone first so agents (and lazy.nvim) can't edit dotfiles in place
  sudo chown -R root:root "$DIR"

  # Install nvim plugins at the versions pinned in lazy-lock.json
  nvim --headless '+Lazy! restore' +qa
fi

echo "Symlinks successfully created from $DIR!"
