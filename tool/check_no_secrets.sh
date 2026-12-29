#!/usr/bin/env bash
# Fails when a file that must stay private is about to leave this machine:
# signing keys, API keys, recordings, databases, model files, personal details.
#
# Usage: tool/check_no_secrets.sh [--rules <set>] [<mode>]
#   --staged            what the next commit holds; the default
#   --tree [<rev>]      every file at <rev> (HEAD)
#   --range <rev-list>… what each commit in the range adds or changes
#   --push <remote>     the range a push sends, from what git tells a pre-push
#                       hook on stdin
#   --rules project     every rule here; the default
#   --rules universal   only what is wrong in any repository: not the rules on
#                       audio, databases, model files, docs/store and size,
#                       which are Minute's own
#
# The hooks in tool/githooks run --staged and --push, CI runs --tree. A range
# is read commit by commit because a key added in one commit and deleted in the
# next is still in the history that gets pushed.
#
# tool/install_global_guard.sh puts a copy of this script, with the universal
# rules, in front of every commit and push on the machine.
#
# Some checks need values this repository must not contain. They are read when
# the script runs, are never printed, and do nothing where the file is missing:
#   ios/Flutter/Signing.xcconfig   the Apple team ID
#   .git/info/private-strings      anything else of yours that must not appear:
#                                  an email address, a device serial, a real
#                                  name. One exact string per line; a line that
#                                  starts with # is a comment. Six characters
#                                  or more: a shorter one turns up in a binary
#                                  by chance.
#   ~/.config/git/private-strings  the same, for every repository on this
#                                  machine (or under $XDG_CONFIG_HOME)
#
# A false alarm in a text file is silenced by `secret-scan:allow` on the same
# line, with the reason beside it. It does not silence these private checks,
# and there is no marker for a binary.
#
# Binary files are searched for the same strings as text. A zip (also .aar,
# .jar, .apk, .aab), a tar and a gzip are unpacked, and every file inside is
# checked by name, first bytes and content. One that cannot be unpacked, or
# that has a password, is refused.
#
# What it does not see:
#   an archive inside an archive, such as classes.jar in an .aar
#   what a submodule points at: it is a repository of its own
#   other archives and compressions: 7z, xz, bzip2, zstd, a disk image, a zip
#     with something in front of it, compressed parts of a PDF or a PNG
#   what a picture shows, text in UTF-16, a key in base64 or cut in pieces
#   a password in a sentence, or a key whose shape is not listed below
#   file names, commit messages and authors, except for the rules on names
#
# bash 3.2 and the options BSD and GNU tools share, so it runs on macOS and CI.
set -euo pipefail
# Bytes, not characters: otherwise GNU grep takes invalid UTF-8 for binary.
export LC_ALL=C

max_bytes=$((5 * 1024 * 1024))

work="$(mktemp -d "${TMPDIR:-/tmp}/check-no-secrets.XXXXXX")"
trap 'rm -rf "$work"' EXIT

if [ "$(git rev-parse --is-bare-repository)" = true ]; then
  # Git writes files out only where there is a working tree, so it gets one.
  GIT_DIR="$(git rev-parse --absolute-git-dir)"
  GIT_WORK_TREE="$work/tree"
  export GIT_DIR GIT_WORK_TREE
  mkdir "$GIT_WORK_TREE"
  cd "$GIT_WORK_TREE"
else
  cd "$(git rev-parse --show-toplevel)"
fi
private_strings="$(git rev-parse --git-path info/private-strings)"
[[ $private_strings == /* ]] || private_strings="$PWD/$private_strings"
global_private_strings="${XDG_CONFIG_HOME:-${HOME:-}/.config}/git/private-strings"

paths="$work/paths"       # what to check, NUL-separated
files="$work/files"       # their content; an archive a.zip is unpacked in a.zip!
hits="$work/hits"
findings="$work/findings"
touch "$findings"

commit=""                 # set while a range is read, to name the commit

report() { # path below $files, reason
  # The folder a.zip! holds what was in a.zip: a.zip!/b is shown as a.zip!b.
  printf '%s: %s%s\n' "${1/!\//!}" "$2" "${commit:+ (commit $commit)}" >>"$findings"
}

# --- Rule sets ---------------------------------------------------------------

# Names the checks that differ between the sets. Every other check is in both.
use_rules() { # project or universal
  name_checks="check_key_name"
  file_checks=""
  case "$1" in
    universal) ;;
    project)
      name_checks+=" check_minute_name"
      file_checks+=" check_size"
      ;;
    *) usage ;;
  esac
}

# --- By name -----------------------------------------------------------------

# No file tracked today matches a rule here, so there is no list of exceptions.
# The two that come close are meant to be committed: the llama.cpp build in
# native/android/*.aar is a library, and the *.f16 vectors under
# test/support/agent_eval were computed from invented recordings.
check_name() { # path below $files
  local check
  shopt -s nocasematch
  for check in $name_checks; do
    "$check" "$1" "${1#*!/}" "${1##*/}"
  done
  shopt -u nocasematch
}

# Private in any repository.
check_key_name() { # path below $files, path inside its archive, file name
  local path="$1" inside="$2" name="$3"
  case "$inside" in
    signing_keys_android/*) report "$path" "is in the signing keys folder" ;;
  esac
  case "$name" in
    *.jks | *.keystore | *.p12 | *.pfx | *.pem | *.key)
      report "$path" "is a keystore, certificate or key by its name" ;;
    *.mobileprovision | *.provisionprofile)
      report "$path" "is an Apple provisioning profile" ;;
    key.properties) report "$path" "holds the Android signing passwords" ;;
    Signing.xcconfig) report "$path" "holds the Apple team ID" ;;
    # Templates, which hold no values, and direnv's script, which is meant to
    # be committed. What they contain is still searched. .env.defaults is not
    # here, because an app loads it: its values are real.
    .env.example | .env.sample | .env.template | .env.dist | .envrc) ;;
    .env*) report "$path" "is an environment file" ;;
  esac
}

# Fine elsewhere, but never in Minute.
check_minute_name() { # as check_key_name
  local path="$1" inside="$2" name="$3"
  case "$inside" in
    docs/store/*) report "$path" "is a local store listing file" ;;
  esac
  case "$name" in
    *.sqlite | *.sqlite3 | *.db | *-wal | *-shm)
      report "$path" "is a database, which may be somebody's archive" ;;
    *.wav | *.m4a | *.mp3 | *.ogg | *.opus | *.flac | *.aac)
      report "$path" "is audio, which may be somebody's recording" ;;
    *.onnx | *.gguf | *.litertlm | *.tflite | *.task | *.safetensors)
      report "$path" "is a model file; the app downloads those" ;;
  esac
}

# --- By first bytes ----------------------------------------------------------

# A keystore is one whatever it is called. Each format is told by its header:
#   JKS     fe ed fe ed (a Mach-O binary starts fe ed fa ce, so no clash)
#   JCEKS   ce ce ce ce
#   BKS     version 1 or 2, then the length of its salt, always 20
#   PKCS#12 a DER sequence holding version 3, then a sequence that opens with
#           the PKCS#7 `data` or `signedData` identifier. `30 82` alone would
#           match every certificate. `file` is not asked: it calls this "data".
der_length='(80|[0-7][0-9a-f]|81..|82.{4}|83.{6}|84.{8})'
keystore_header="^(feedfeed|cececece|0000000[12]00000014"
keystore_header+="|30${der_length}02010330${der_length}06092a864886f70d01070[12])"

# Enough bytes to reach the mark that a tar carries at byte 257.
read_header() { # file
  header="$(od -An -v -tx1 -N262 "$1" | tr -d ' \n')"
}

check_header() { # path below $files; sets $header
  read_header "$files/$1"
  if [[ $header =~ $keystore_header ]]; then
    report "$1" "is a keystore by its content"
  fi
}

# --- By size -----------------------------------------------------------------

check_size() {
  local bytes
  bytes="$(wc -c <"$files/$1")"
  if ((bytes > max_bytes)); then
    report "$1" "is larger than 5 MB"
  fi
}

# --- Inside archives ---------------------------------------------------------

is_tar() { [[ ${header:514:10} == 7573746172 ]]; } # "ustar"

# Unpacks an archive into a folder beside it, and fails unless every file in it
# came out: two names that differ only in case would hide one on a Mac.
unpack() { # path below $files; reads $header
  local archive="$files/$1" into="$files/$1!" name listed unpacked
  name="${1##*/}"
  mkdir "$into" || return 1
  if [[ $header == 1f8b* ]]; then
    gzip -dc <"$archive" >"$work/unzipped" || return 1
    read_header "$work/unzipped"
    if ! is_tar; then
      mv "$work/unzipped" "$into/${name%.gz}"
      return
    fi
    archive="$work/unzipped"
  fi
  if is_tar; then
    tar -xf "$archive" -C "$into" || return 1
    tar -tf "$archive" >"$work/listed" || return 1
  else
    # An empty password, so that unzip does not stop to ask for one. It exits 1
    # for a warning; whether something is missing is settled by the count.
    unzip -qq -o -P '' "$archive" -d "$into" </dev/null || [ $? -eq 1 ] || return 1
    unzip -Z1 "$archive" >"$work/listed" || return 1
  fi
  # A member can arrive without the right to read it, or to delete it later.
  chmod -R u+rwX "$into" || return 1
  listed="$(grep -vc '/$' "$work/listed" || true)"
  unpacked="$(find "$into" ! -type d | wc -l)"
  ((listed == unpacked))
}

check_members() { # path below $files; reads $header
  local member
  [[ $header == 504b0304* || $header == 1f8b* ]] || is_tar || return 0
  if ! unpack "$1" 2>/dev/null; then
    report "$1" "could not be unpacked, so it was not checked"
  fi
  [ -d "$files/$1!" ] || return 0
  find "$files/$1!" -type f -print0 >"$work/members"
  while IFS= read -r -d '' member; do
    member="${member#"$files/"}"
    check_name "$member"
    check_header "$member"
  done <"$work/members"
}

# --- By content --------------------------------------------------------------

# Home folders that are nobody's: examples, and GitHub's build machines, whose
# path is in many published libraries.
nobody='^[0-9]+:/(Users|home)/(you|user|username|runner|Shared)/?$'

# Lists the files that match, text or binary, as NUL-separated paths in $hits.
# grep exits 1 for "no match"; anything above is a failure and ends the script.
find_files() { # grep options
  (cd "$files" && grep -rla --null "$@" .) >"$hits" || [ $? -eq 1 ]
}

# Reports what a file contains: by line in a text, by count in a binary. The
# matches themselves stay in here, because they are the secret.
report_matches() { # path below $files, reason, line filter, grep options
  local path="$1" reason="$2" filter="$3" binary="" numbers number
  shift 3
  if ! grep -qI '' "$files/$path"; then
    binary=yes
    filter=""
  fi
  numbers="$(sed "$filter" <"$files/$path" | grep -noa "$@" | grep -vaE "$nobody" | cut -d : -f 1)" || true
  [ -n "$numbers" ] || return 0
  if [ -z "$binary" ]; then
    while IFS= read -r number; do
      report "$path" "contains $reason, line $number"
    done < <(uniq <<<"$numbers")
  else
    number="$(grep -c '' <<<"$numbers")"
    if [ "$number" -eq 1 ]; then number=once; else number="$number times"; fi
    report "$path" "contains $reason, $number"
  fi
}

# Matches a pattern in text and binaries, except on lines marked in a text.
check_pattern() { # reason, pattern, grep options that limit the files
  local reason="$1" pattern="$2" path
  shift 2
  find_files "$@" -E -e "$pattern"
  while IFS= read -r -d '' path; do
    report_matches "${path#./}" "$reason" '/secret-scan:allow/s/.*//' -E -e "$pattern"
  done <"$hits"
}

# Matches a private value. No marker silences it, and it is never printed.
check_private() { # reason, value
  local path
  find_files -F -e "$2"
  while IFS= read -r -d '' path; do
    report_matches "${path#./}" "$1" '' -F -e "$2"
  done <"$hits"
}

# Lengths are part of the patterns, so `sk-ant-…` in a hint and `sk-test` in a
# test are not keys.
check_tokens() {
  check_pattern "a private key" \
    '-----BEGIN ([A-Z]+ )?PRIVATE KEY-----'
  check_pattern "an Anthropic API key" \
    'sk-ant-[A-Za-z0-9_-]{20,}'
  check_pattern "an OpenRouter API key" \
    'sk-or-(v[0-9]+-)?[A-Za-z0-9]{32,}'
  # The character before it keeps words that end in "sk-" out.
  check_pattern "an OpenAI API key" \
    '(^|[^A-Za-z0-9])sk-([A-Za-z0-9]{32,}|(proj|svcacct|admin)-[A-Za-z0-9_-]{20,})'
  check_pattern "a GitHub token" \
    'gh[opsur]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{22,}'
  check_pattern "a Google API key" \
    'AIza[A-Za-z0-9_-]{35}'
  check_pattern "an AWS access key ID" \
    'AKIA[A-Z0-9]{16}'
  check_pattern "a Slack token" \
    'xox[abprs]-[A-Za-z0-9-]{10,}'
  check_pattern "a Hugging Face token" \
    'hf_[A-Za-z0-9]{30,}'
}

# A value that starts with < or $ is a placeholder or a variable. One without
# quotes counts too, except in a Gradle file, where it is code that reads the
# password from somewhere else.
check_signing_passwords() {
  check_pattern "a signing password" \
    '(store|key)Password([[:space:]]*[=:][[:space:]]*|[[:space:]]+)["'\''][^"'\''<$]'
  check_pattern "a signing password" \
    '(store|key)Password[[:space:]]*[=:][[:space:]]*[^[:space:]"'\''<$`]' \
    --exclude='*.gradle' --exclude='*.gradle.kts'
}

# Names its owner. /home needs the closing slash, because /home is also what
# people call a route.
check_home_paths() {
  check_pattern "a home folder path" \
    '/Users/[A-Za-z0-9._-]+|/home/[A-Za-z0-9._-]+/'
}

check_team_id() {
  local signing="ios/Flutter/Signing.xcconfig" team
  [ -f "$signing" ] || return 0
  team="$(sed -nE 's/^[[:space:]]*DEVELOPMENT_TEAM[[:space:]]*=[[:space:]]*([A-Z0-9]{10})([^A-Z0-9_].*)?$/\1/p' "$signing" | tail -n 1)"
  # Empty while the copied example still holds its placeholder.
  [ -n "$team" ] || return 0
  check_private "the Apple team ID" "$team"
}

check_private_list() { # file, what to call an entry
  local value number=0
  [ -f "$1" ] || return 0
  while IFS= read -r value || [ -n "$value" ]; do
    number=$((number + 1))
    value="${value%$'\r'}"
    [[ -z $value || $value == \#* ]] && continue
    check_private "$2 #$number" "$value"
  done <"$1"
}

# --- What to check -----------------------------------------------------------

# Checks the files named in $paths, with their content from the current index.
check_paths() {
  local path check
  rm -rf "$files"
  mkdir "$files"
  # Symlinks become plain files that hold their target, so they are read too.
  git -c core.symlinks=false checkout-index -z --stdin --prefix="$files/" <"$paths"
  while IFS= read -r -d '' path; do
    if ! [ -f "$files/$path" ]; then
      # A submodule is a commit ID, with no content of its own to read.
      [[ "$(git --literal-pathspecs ls-files -s -- "$path")" == 160000* ]] && continue
      report "$path" "could not be read, so it was not checked"
      continue
    fi
    check_name "$path"
    check_header "$path"
    for check in $file_checks; do
      "$check" "$path"
    done
    check_members "$path"
  done <"$paths"
  check_tokens
  check_signing_passwords
  check_home_paths
  check_team_id
  check_private_list "$private_strings" "private string"
  check_private_list "$global_private_strings" "private string (global list)"
}

check_staged() {
  git diff --cached --name-only --no-renames --diff-filter=ACMT -z >"$paths"
  check_paths
}

check_tree() { # rev
  export GIT_INDEX_FILE="$work/index"
  git read-tree "$1"
  git ls-files -z >"$paths"
  check_paths
}

check_range() { # rev-list arguments
  local sha count
  export GIT_INDEX_FILE="$work/index"
  git rev-list "$@" >"$work/commits"
  count="$(grep -c '' "$work/commits" || true)"
  # Long enough to look like a push that hangs.
  if ((count > 50)); then echo "Checking $count commits for secrets…" >&2; fi
  while IFS= read -r sha; do
    commit="${sha:0:9}"
    git read-tree "$sha"
    # -m compares a merge with each parent, --root the first commit with nothing.
    # A file that differs from both parents is then named twice.
    git diff-tree -r -m --root --no-commit-id --name-only --no-renames \
      --diff-filter=ACMT -z "$sha" | sort -zu >"$paths"
    check_paths
  done <"$work/commits"
}

# Checks what the remote does not have yet. Git gives one line for each ref:
# local ref, local commit, remote ref, remote commit.
check_push() { # remote
  local local_sha remote_sha new=() known=("--remotes=$1")
  while read -r _ local_sha _ remote_sha; do
    # All zeros is git's "nothing": a branch being deleted, or one that is new.
    [[ $local_sha =~ ^0+$ ]] && continue
    new+=("$local_sha")
    # Not known here when somebody else pushed and nothing was fetched since.
    if git cat-file -e "$remote_sha" 2>/dev/null; then
      known+=("$remote_sha")
    fi
  done
  [ ${#new[@]} -eq 0 ] || check_range "${new[@]}" --not "${known[@]}"
}

usage() {
  echo "usage: $0 [--rules project | universal]" \
    "[--staged | --tree [<rev>] | --range <rev-list arguments> | --push <remote>]" >&2
  exit 2
}

rules=project
if [ "${1:-}" = --rules ]; then
  [ $# -ge 2 ] || usage
  rules="$2"
  shift 2
fi
use_rules "$rules"
mode="${1:---staged}"
[ $# -eq 0 ] || shift
case "$mode" in
  --staged) [ $# -eq 0 ] || usage; check_staged ;;
  --tree) [ $# -le 1 ] || usage; check_tree "${1:-HEAD}" ;;
  --range) [ $# -ge 1 ] || usage; check_range "$@" ;;
  --push) [ $# -eq 1 ] || usage; check_push "$1" ;;
  *) usage ;;
esac

if [ -s "$findings" ]; then
  {
    echo "Refused: these must not be in the repository."
    sort -u "$findings" | sed 's/^/  /'
    echo "Take them out (git restore --staged <path>; a commit that already holds one has to be rewritten). For a false alarm, see the top of $0."
  } >&2
  exit 1
fi
