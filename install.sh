#!/usr/bin/env bash
#
# install.sh — set up these dotfiles on a fresh machine.
#
#   ./install.sh            # install deps + symlink everything
#   ./install.sh --no-brew  # symlink only, skip Homebrew/package install
#   ./install.sh --help
#
# Safe to re-run: anything real in the way (file, dir, or foreign symlink) is
# moved to <file>.bak-<timestamp> once, and links already pointing where we
# want are left alone.

set -euo pipefail

# Resolve the directory this script lives in (the repo root), even via symlink.
DOTFILES="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STAMP="$(date +%Y%m%d%H%M%S)"

WITH_BREW=1
for arg in "$@"; do
    case "$arg" in
        --no-brew) WITH_BREW=0 ;;
        -h|--help)
            sed -n '3,11p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
            exit 0 ;;
        *) printf 'Unknown option: %s\n' "$arg" >&2; exit 2 ;;
    esac
done

bold()  { printf '\033[1m%s\033[0m\n' "$*"; }
info()  { printf '  \033[36m→\033[0m %s\n' "$*"; }
ok()    { printf '  \033[32m✓\033[0m %s\n' "$*"; }
warn()  { printf '  \033[33m!\033[0m %s\n' "$*" >&2; }

# ---------------------------------------------------------------------------
# 1. Homebrew + packages
# ---------------------------------------------------------------------------
if [[ "$WITH_BREW" -eq 1 ]]; then
    bold "Installing packages"
    if ! command -v brew >/dev/null 2>&1; then
        warn "Homebrew not found."
        if [[ "$(uname -s)" == "Darwin" ]]; then
            info "Installing Homebrew…"
            /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
            # Make brew available for the rest of this run (Apple Silicon path).
            [[ -x /opt/homebrew/bin/brew ]] && eval "$(/opt/homebrew/bin/brew shellenv)"
        else
            warn "Not macOS — install Homebrew manually, then re-run, or use --no-brew."
        fi
    fi

    if command -v brew >/dev/null 2>&1; then
        info "brew bundle (from Brewfile)…"
        brew bundle --file="$DOTFILES/Brewfile"
        ok "Packages installed"
    else
        warn "Skipping package install (no brew)."
    fi

    # Oh My Zsh: the framework behind the prompt (theme: candy). Not a Homebrew
    # formula, so it is cloned here. It sits inside the package step, so
    # --no-brew (and the smoke test) stays offline.
    if [[ -s "$HOME/.oh-my-zsh/oh-my-zsh.sh" ]]; then
        ok "Oh My Zsh already installed"
    elif command -v git >/dev/null 2>&1; then
        info "Cloning Oh My Zsh into ~/.oh-my-zsh…"
        git clone --depth=1 https://github.com/ohmyzsh/ohmyzsh.git "$HOME/.oh-my-zsh"
        ok "Oh My Zsh installed"
    else
        warn "Skipping Oh My Zsh (no git)."
    fi
else
    bold "Skipping package install (--no-brew)"
fi

# ---------------------------------------------------------------------------
# 2. Symlinks
# ---------------------------------------------------------------------------
bold "Linking dotfiles"

# Ghostty config path differs by OS.
if [[ "$(uname -s)" == "Darwin" ]]; then
    GHOSTTY_DEST="$HOME/Library/Application Support/com.mitchellh.ghostty/config"
else
    GHOSTTY_DEST="${XDG_CONFIG_HOME:-$HOME/.config}/ghostty/config"
fi

# Is $1 a symlink pointing somewhere inside this repo?
ours() {
    [[ -L "$1" ]] || return 1
    local dest; dest="$(readlink "$1")"
    [[ "$dest" == "$DOTFILES"/* ]]
}

# source -> destination pairs
link() {
    local src="$DOTFILES/$1" dest="$2"
    if [[ ! -e "$src" ]]; then warn "missing source: $1"; return; fi
    mkdir -p "$(dirname "$dest")"

    # Already linked correctly?
    if [[ -L "$dest" && "$(readlink "$dest")" == "$src" ]]; then
        ok "$dest (already linked)"
        return
    fi
    # Move aside anything in the way: a real file/dir, or a symlink that is
    # not ours. A stale link of ours can simply be replaced.
    if [[ -L "$dest" ]] && ours "$dest"; then
        :
    elif [[ -e "$dest" || -L "$dest" ]]; then
        local backup="$dest.bak-$STAMP"
        mv "$dest" "$backup"
        warn "backed up existing $dest -> $(basename "$backup")"
    fi
    ln -sfn "$src" "$dest"
    ok "$dest"
}

link ".zshrc"            "$HOME/.zshrc"
link ".functions"        "$HOME/.local/bin/.functions"
link ".gitconfig"        "$HOME/.gitconfig"
link ".gitignore_global" "$HOME/.gitignore_global"
link ".editorconfig"     "$HOME/.editorconfig"
link "ghostty_config"    "$GHOSTTY_DEST"

# Use the repo's tracked hooks (pre-push runs check.sh).
if [[ -z "${DOTFILES_SMOKE_TEST:-}" ]] && command -v git >/dev/null 2>&1 \
   && git -C "$DOTFILES" rev-parse --git-dir >/dev/null 2>&1 \
   && [[ "$(git -C "$DOTFILES" config --get core.hooksPath 2>/dev/null || true)" != ".githooks" ]]; then
    git -C "$DOTFILES" config core.hooksPath .githooks
    ok "enabled repo git hooks (.githooks)"
fi

# ---------------------------------------------------------------------------
# 3. App config that cannot be symlinked
# ---------------------------------------------------------------------------
# Handy rewrites its settings store on every change, so a symlink would be
# clobbered; it is applied instead. No-op when Handy is not installed.
bold "Applying app config"
"$DOTFILES/handy/apply.sh"

# ---------------------------------------------------------------------------
# 4. Git identity (kept out of the tracked, public .gitconfig)
# ---------------------------------------------------------------------------
bold "Git identity"
LOCAL_GITCONFIG="$HOME/.gitconfig.local"
if [[ -f "$LOCAL_GITCONFIG" ]]; then
    ok "$LOCAL_GITCONFIG already exists"
else
    cat > "$LOCAL_GITCONFIG" <<'EOF'
# Machine-local git identity. Not tracked.
# Name: your real name. Email: prefer GitHub's noreply address so commits
# attribute to you without publishing a personal inbox:
#   <numeric-id>+<username>@users.noreply.github.com
# (visible in any commit you've pushed; or GitHub -> Settings -> Emails).
[user]
    name = YOUR NAME
    email = YOU@users.noreply.github.com
    # signingkey = <ssh-or-gpg-key>
EOF
    ok "Created $LOCAL_GITCONFIG"
fi

# ---------------------------------------------------------------------------
bold "Done."
info "Open a new terminal, or run:  exec zsh"
