#!/usr/bin/env bash
# Every git hook on this machine, once tool/install_global_guard.sh has set it
# up: that installs this file under the name of each hook, and git calls it by
# that name.
#
# Before a commit and before a push it runs the guard, check_no_secrets.sh, and
# refuses what the guard refuses. A repository that has a guard of its own at
# tool/check_no_secrets.sh is checked by that one, whose rules may be stricter.
# That runs a script out of the repository, as its build and its tests do.
# To skip the guard once, for a false alarm:
#
#   GUARD_SKIP=1 git commit …
#
# Then it hands over to the repository's own hook in .git/hooks, which git
# itself no longer looks at while core.hooksPath is set.
set -euo pipefail

hook="${0##*/}"

run_guard() { # mode and its arguments
  local guard=("$(dirname "$(dirname "$0")")/check_no_secrets.sh" --rules universal)
  if [ "${GUARD_SKIP:-}" = 1 ]; then
    echo "GUARD_SKIP=1: nothing was checked for secrets." >&2
    return
  fi
  if [ -x tool/check_no_secrets.sh ]; then
    guard=(tool/check_no_secrets.sh)
  fi
  if ! "${guard[@]}" "$@"; then
    echo "To go ahead anyway, once: GUARD_SKIP=1 git ${hook#pre-} …" >&2
    exit 1
  fi
}

# Git describes a push on stdin, and both the guard and the repository's own
# hook read it. The dot keeps the last line break, which $( ) would drop.
pushed=""
case "$hook" in
  pre-commit) run_guard --staged ;;
  pre-push)
    pushed="$(cat && echo .)"
    pushed="${pushed%.}"
    run_guard --push "$1" < <(printf '%s' "$pushed")
    ;;
esac

# Not `git rev-parse --git-path hooks`: that follows core.hooksPath back here.
own="$(git rev-parse --git-common-dir)/hooks/$hook"
[ -f "$own" ] && [ -x "$own" ] || exit 0
if [ "$hook" = pre-push ]; then
  exec "$own" "$@" < <(printf '%s' "$pushed")
fi
exec "$own" "$@"
