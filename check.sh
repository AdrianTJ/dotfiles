#!/usr/bin/env bash
# Everything CI runs for this repo, in one place so the same checks can run
# before a push instead of after. CI calls this file, and so does
# .githooks/pre-push. Enable the hook once per clone:
#
#   git config core.hooksPath .githooks
#
# Runs on Linux and macOS. The zsh syntax check is skipped where zsh is absent.
set -euo pipefail
cd "$(dirname "$0")"

command -v shellcheck >/dev/null 2>&1 || { echo "shellcheck is required: brew install shellcheck" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "jq is required: brew install jq" >&2; exit 1; }

echo "== shellcheck"
shellcheck -S warning check.sh install.sh handy/*.sh

echo "== syntax"
for f in check.sh install.sh handy/*.sh; do bash -n "$f"; done
if command -v zsh >/dev/null 2>&1; then
  zsh -n .zshrc
else
  echo "zsh not installed, skipping .zshrc syntax check"
fi

echo "== json"
jq empty handy/settings.fragment.json

echo "== no credentials tracked"
if git ls-files | grep -Ei '(^|/)(auth|credentials?)[^/]*\.json$|\.local(\.json)?$|\.env$|\.pem$|\.key$'; then
  echo "credential-looking file is tracked" >&2
  exit 1
fi
if git grep -InE 'gh[pousr]_[A-Za-z0-9]{36}|AKIA[0-9A-Z]{16}|sk-ant-[A-Za-z0-9_-]{20,}|-----BEGIN [A-Z ]*PRIVATE KEY-----' -- . ':!check.sh'; then
  echo "secret-looking content is tracked" >&2
  exit 1
fi

smoke_home="$(mktemp -d)"
conflict_home="$(mktemp -d)"
trap 'rm -rf "$smoke_home" "$conflict_home"' EXIT

echo "== install smoke test (throwaway HOME)"
export DOTFILES_SMOKE_TEST=1
HOME="$smoke_home" XDG_CONFIG_HOME="$smoke_home/.config" ./install.sh --no-brew >/dev/null
for f in .zshrc .gitconfig .gitignore_global .editorconfig .local/bin/.functions; do
  [[ -L "$smoke_home/$f" && -e "$smoke_home/$f" ]] || { echo "not linked or dangling: ~/$f" >&2; exit 1; }
done
[[ -f "$smoke_home/.gitconfig.local" ]] || { echo "missing ~/.gitconfig.local" >&2; exit 1; }
second_log="$smoke_home/second-run.log"
HOME="$smoke_home" XDG_CONFIG_HOME="$smoke_home/.config" ./install.sh --no-brew >"$second_log" 2>&1
if grep -q 'backed up' "$second_log"; then
  echo "second install run was not idempotent" >&2
  exit 1
fi

echo "== conflicts are backed up, not clobbered"
printf 'real file\n' > "$conflict_home/.zshrc"
ln -s /tmp/foreign-target "$conflict_home/.gitconfig"
HOME="$conflict_home" XDG_CONFIG_HOME="$conflict_home/.config" ./install.sh --no-brew >/dev/null 2>&1
[[ -L "$conflict_home/.zshrc" ]] || { echo "real file was not replaced by a symlink" >&2; exit 1; }
[[ -L "$conflict_home/.gitconfig" ]] || { echo "foreign symlink was not replaced" >&2; exit 1; }
zsh_bak="" git_bak=""
for b in "$conflict_home"/.zshrc.bak-*; do
  if [[ -f "$b" ]]; then zsh_bak="$b"; fi
done
for b in "$conflict_home"/.gitconfig.bak-*; do
  if [[ -L "$b" ]]; then git_bak="$b"; fi
done
[[ -n "$zsh_bak" ]] || { echo "real file was not backed up" >&2; exit 1; }
[[ -n "$git_bak" ]] || { echo "foreign symlink was not backed up" >&2; exit 1; }

echo "== install rejects unknown options"
if ./install.sh --bogus 2>/dev/null; then
  echo "expected --bogus to fail" >&2
  exit 1
fi

echo "dotfiles: all checks passed"
