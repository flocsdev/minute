#!/usr/bin/env bash
# Puts the guard of this repository, check_no_secrets.sh, in front of every
# commit and push on this machine, in repositories that exist and in those that
# do not exist yet.
#
# Usage: tool/install_global_guard.sh               install, or update
#        tool/install_global_guard.sh --uninstall
#
# It copies the guard and global_hook.sh to ~/.config/git/guard (or under
# $XDG_CONFIG_HOME), so they keep working when this checkout moves or changes,
# and points git's global core.hooksPath there. Run it again after a change to
# either script. Your own private strings go in ~/.config/git/private-strings,
# which is created empty and never overwritten or removed.
#
# What it does not reach:
#   a repository with a core.hooksPath of its own, which wins over the global
#     one. Husky sets that, and so does Minute when its hooks are turned on
#   --no-verify, an app that does not run git's hooks, an edit on github.com,
#     and any other machine
#
# What it changes elsewhere:
#   Hooks in .git/hooks still run, called from here, except the few that are
#   named and explained below.
#   A tool that installs hooks (git lfs, pre-commit, lefthook) looks where
#   core.hooksPath points, and finds this folder, which is read-only. Let it
#   see none, once, and its hooks land in .git/hooks and run from there:
#     GIT_CONFIG_GLOBAL=/dev/null git lfs install --local
#   The first push to a remote reads every commit that git does not know to be
#   there. For a fork of a large project, run `git fetch <remote>` first.
set -euo pipefail

# Every hook that git looks up in core.hooksPath, because one that is missing
# here no longer runs in any repository. Left out on purpose:
#   push-to-checkout, proc-receive   being there changes what git does, even
#                                    if they do nothing
#   reference-transaction, post-index-change
#                                    run at almost every git command, several
#                                    times in a fetch, and would slow all of it
#   p4-*                             only for git p4
hook_names=(
  applypatch-msg pre-applypatch post-applypatch
  pre-commit pre-merge-commit prepare-commit-msg commit-msg post-commit
  pre-rebase post-checkout post-merge post-rewrite
  pre-push pre-auto-gc sendemail-validate
  pre-receive update post-receive post-update
)

source_dir="$(cd "$(dirname "$0")" && pwd)"
config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/git"
guard_dir="$config_dir/guard"
hooks_dir="$guard_dir/hooks"
private_strings="$config_dir/private-strings"
current="$(git config --global --type=path --get core.hooksPath || true)"

remove_guard_dir() {
  [ -d "$guard_dir" ] || return 0
  chmod -R u+w "$guard_dir"
  rm -rf "$guard_dir"
}

install_guard() {
  local name
  if [ -n "$current" ] && [ "$current" != "$hooks_dir" ]; then
    cat >&2 <<REFUSAL
Nothing was changed: git's global core.hooksPath is already set, to
  $current
Git reads one such folder, so installing would turn those hooks off. Either
  - move them into the .git/hooks of the repositories that need them, run
    git config --global --unset core.hooksPath, and run this again; or
  - keep them, and call the guard from their pre-commit and pre-push:
    $source_dir/check_no_secrets.sh --rules universal --staged
    $source_dir/check_no_secrets.sh --rules universal --push "\$1"
REFUSAL
    exit 1
  fi

  remove_guard_dir
  mkdir -p "$hooks_dir"
  cp "$source_dir/check_no_secrets.sh" "$source_dir/global_hook.sh" "$guard_dir/"
  for name in "${hook_names[@]}"; do
    ln -s ../global_hook.sh "$hooks_dir/$name"
  done
  # Read-only, so that a tool that installs hooks cannot put its own here, for
  # every repository, in place of the guard.
  chmod 555 "$guard_dir"/*.sh "$hooks_dir" "$guard_dir"
  git config --global core.hooksPath "$hooks_dir"
  echo "Installed the guard in $guard_dir"
  echo "Set git's global core.hooksPath to $hooks_dir"

  if [ -e "$private_strings" ]; then
    echo "Kept your private strings in $private_strings"
  else
    (umask 077 && cat >"$private_strings") <<'TEMPLATE'
# Strings of yours that must not appear in any repository on this machine: an
# email address, a phone number, a device serial, a real name.
#
# One exact string per line, six characters or more. A line that starts with #
# is a comment. A refused commit names the line in this file, never the string.
TEMPLATE
    echo "Created $private_strings: add what is private to you"
  fi
  echo "From now on every commit and push is checked, except in a repository that sets its own core.hooksPath."
}

uninstall_guard() {
  if [ "$current" = "$hooks_dir" ]; then
    git config --global --unset core.hooksPath
    echo "Unset git's global core.hooksPath"
  elif [ -n "$current" ]; then
    echo "Left git's global core.hooksPath alone, because it is set to $current"
  fi
  if [ -d "$guard_dir" ]; then
    remove_guard_dir
    echo "Removed $guard_dir"
  else
    echo "The guard is not installed in $guard_dir"
  fi
  if [ -e "$private_strings" ]; then
    echo "Kept your private strings in $private_strings"
  fi
}

case "$#:${1:-}" in
  0:) install_guard ;;
  1:--uninstall) uninstall_guard ;;
  *)
    echo "usage: $0 [--uninstall]" >&2
    exit 2
    ;;
esac
