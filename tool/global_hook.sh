#!/usr/bin/env bash
# Every git hook on this machine, once tool/install_global_guard.sh has set it
# up: that installs this file under the name of each hook, and git calls it by
# that name.
#
# Before a commit and before a push it runs the guard, check_no_secrets.sh, and
# refuses what the guard refuses. A repository that has the guard itself, at
# tool/check_no_secrets.sh, gets the project rules instead of the universal
# ones. Its copy is never run: a commit in somebody else's clone would run
# their code, and an empty script there would switch the guard off.
# To skip the guard once, for a false alarm:
#
#   GUARD_SKIP=1 git commit …
#
# Then it hands over to the repository's own hook in .git/hooks, which git
# itself no longer looks at while core.hooksPath is set.
set -euo pipefail

hook="${0##*/}"

run_guard() { # mode and its arguments
  local guard rules=universal
  if [ "${GUARD_SKIP:-}" = 1 ]; then
    echo "GUARD_SKIP=1: nothing was checked for secrets." >&2
    return
  fi
  guard="$(dirname "$(dirname "$0")")/check_no_secrets.sh"
  if [ -e tool/check_no_secrets.sh ]; then rules=project; fi
  if ! "$guard" --rules "$rules" "$@"; then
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
