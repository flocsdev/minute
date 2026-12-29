#!/usr/bin/env bash
# Proves each rule of tool/check_no_secrets.sh and both hooks, in a throwaway
# repository. Every key here is made up, and put together while this runs, so
# that this file holds nothing the check would refuse.
#
# Usage: tool/check_no_secrets_test.sh
set -euo pipefail

tool="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/check-no-secrets-test.XXXXXX")"
trap 'rm -rf "$work"' EXIT

# Nothing of the caller's git setup reaches the throwaway repositories, and
# nothing here can change it: the home folder and the global config are made up.
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE GUARD_SKIP
export HOME="$work/home" XDG_CONFIG_HOME="$work/home/.config"
export GIT_CONFIG_GLOBAL="$HOME/.gitconfig" GIT_CONFIG_SYSTEM=/dev/null
mkdir -p "$XDG_CONFIG_HOME/git"
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.com

git init -q "$work/repo"
cd "$work/repo"
mkdir -p tool ios/Flutter
cp "$tool/check_no_secrets.sh" tool/
cp -R "$tool/githooks" tool/
git add . && git commit -qm "Start"
git config core.hooksPath tool/githooks

failed=0
ok() { echo "ok      $1"; }
fail() {
  echo "FAILED  $1"
  sed 's/^/          /' "$work/output"
  failed=1
}

stage() { # path; content on stdin
  mkdir -p "$(dirname "$1")"
  cat >"$1"
  git add -f "$1"
}

clear_stage() {
  git reset -q --hard
}

# Runs a command that has to be refused with this finding, and only this one.
refused() { # what, finding, command…
  local what="$1" finding="$2" status=0
  shift 2
  "$@" >"$work/output" 2>&1 || status=$?
  if [ "$status" -ne 0 ] && grep -qxF -- "  $finding" "$work/output" &&
    [ "$(grep -c '^  ' "$work/output")" -eq 1 ]; then
    ok "refused: $what"
  else
    fail "should be refused with '$finding': $what"
  fi
}

passes() { # what, command…
  local what="$1"
  shift
  if "$@" >"$work/output" 2>&1; then ok "passes:  $what"; else fail "should pass: $what"; fi
}

check=(tool/check_no_secrets.sh --staged)

refuse_file() { # path, reason; content on stdin
  stage "$1"
  refused "$1" "$1: $2" "${check[@]}"
  clear_stage
}

refuse_line() { # what, reason, line
  printf 'first line, with an é\n%s\n' "$3" | stage notes.txt
  refused "$1" "notes.txt: $2, line 2" "${check[@]}"
  clear_stage
}

pass_line() { # what, line
  printf '%s\n' "$2" | stage notes.txt
  passes "$1" "${check[@]}"
  clear_stage
}

fake() { # length, character
  printf "%${1}s" '' | tr ' ' "$2"
}

echo "--- by name"
while read -r path reason; do
  echo x | refuse_file "$path" "$reason"
done <<'NAMES'
signing_keys_android/readme.txt is in the signing keys folder
docs/store/title.txt is a local store listing file
a/upload.jks is a keystore, certificate or key by its name
upload.KEYSTORE is a keystore, certificate or key by its name
cert.p12 is a keystore, certificate or key by its name
cert.pfx is a keystore, certificate or key by its name
cert.pem is a keystore, certificate or key by its name
server.key is a keystore, certificate or key by its name
app.mobileprovision is an Apple provisioning profile
app.provisionprofile is an Apple provisioning profile
android/key.properties holds the Android signing passwords
ios/Flutter/Signing.xcconfig holds the Apple team ID
.env is an environment file
.env.local is an environment file
minute.sqlite is a database, which may be somebody's archive
minute.sqlite-wal is a database, which may be somebody's archive
minute.db is a database, which may be somebody's archive
meeting.wav is audio, which may be somebody's recording
gemma.litertlm is a model file; the app downloads those
vad.onnx is a model file; the app downloads those
NAMES
echo x | refuse_file "a folder/é.m4a" "is audio, which may be somebody's recording"
echo x | stage .env.example
echo x | stage ios/Flutter/Signing.xcconfig.example
passes "the .example files" "${check[@]}"
clear_stage

echo "--- by content, whatever the name"
keystore="is a keystore by its content"
data_id='\x06\x09\x2a\x86\x48\x86\xf7\x0d\x01\x07\x01'
printf '\xfe\xed\xfe\xed\x00\x00\x00\x02\x00\x00\x00\x01' | refuse_file keys/upload-signing-key "$keystore"
printf '\xce\xce\xce\xce\x00\x00\x00\x02' | refuse_file jceks "$keystore"
printf '\x00\x00\x00\x02\x00\x00\x00\x14salt' | refuse_file bks "$keystore"
printf '\x30\x82\x0a\x50\x02\x01\x03\x30\x82\x0a\x06'"$data_id" | refuse_file pkcs12 "$keystore"
printf '\x30\x80\x02\x01\x03\x30\x80'"$data_id" | refuse_file pkcs12-streamed "$keystore"
printf '\x30\x82\x03\x4f\x30\x82\x02\x37\xa0\x03\x02\x01\x02' | stage certificate.der
printf '\xfe\xed\xfa\xce\x00\x00\x00\x02' | stage mach-o
passes "a certificate and a Mach-O file, which start alike" "${check[@]}"
clear_stage
head -c $((5 * 1024 * 1024 + 1)) /dev/zero | refuse_file big.bin "is larger than 5 MB"

echo "--- by text"
for kind in "" "RSA " "EC " "OPENSSH " "DSA " "ENCRYPTED "; do
  refuse_line "a PEM ${kind}private key" "contains a private key" "-----BEGIN ${kind}PRIVATE"" KEY-----"
done
refuse_line "Anthropic" "contains an Anthropic API key" "key: 'sk-ant-""api03-$(fake 40 a)'"
refuse_line "OpenRouter" "contains an OpenRouter API key" "sk-or-""v1-$(fake 64 0)"
refuse_line "OpenAI" "contains an OpenAI API key" "KEY=sk-""$(fake 48 a)"
refuse_line "OpenAI project" "contains an OpenAI API key" "sk-proj-""$(fake 40 a)"
for prefix in ghp gho ghs; do
  refuse_line "GitHub $prefix" "contains a GitHub token" "${prefix}_$(fake 36 a)"
done
refuse_line "GitHub fine-grained" "contains a GitHub token" "github_pat""_$(fake 40 a)"
refuse_line "Google" "contains a Google API key" "AIza""$(fake 35 a)"
refuse_line "AWS" "contains an AWS access key ID" "AKIA""$(fake 16 A)"
refuse_line "Slack" "contains a Slack token" "xoxb-""$(fake 12 1)-abc"
refuse_line "Hugging Face" "contains a Hugging Face token" "hf_""$(fake 34 a)"
refuse_line "a password in a properties file" "contains a signing password" "storePassword""=hunter2"
refuse_line "a quoted password" "contains a signing password" "keyPassword"" = \"hunter2\""
refuse_line "a macOS home path" "contains a home folder path" "cd /Users/""jane/dev"
refuse_line "a Linux home path" "contains a home folder path" "cd /home/""jane/dev"
refuse_line "a real home path beside a placeholder" "contains a home folder path" "/Users/you/a /Users/""jane/a"
printf 'storePassword'' = "hunter2"\n' | refuse_file app/build.gradle.kts "contains a signing password, line 1"

echo "--- placeholders"
pass_line "the key hints in the app" "'sk-ant-…' 'sk-…' 'sk-or-…'"
pass_line "the fake keys in the tests" "'sk-ant-secret-do-not-leak' 'sk-secret-do-not-leak' 'sk-ant-test' 'sk-test-2'"
pass_line "words that end in sk-" "ValueKey('ask-$(fake 40 a)')"
pass_line "an empty password" "storePassword="
pass_line "a password that is a placeholder" "storePassword=<yours> keyPassword""=\$KEY_PASSWORD"
pass_line "placeholder home paths" "/Users/you/dev /home/runner/work"
pass_line "a line marked as a false alarm" "sk-ant-""$(fake 40 a) // secret-scan:allow made up"
printf 'storePassword'' = keystoreProperties.getProperty("storePassword")\n' | stage app/build.gradle.kts
passes "Gradle code that reads the password" "${check[@]}"
clear_stage

echo "--- private values"
private="$(fake 12 q)"
printf '# mine\n\n%s\n' "$private" >.git/info/private-strings
refuse_line "a private string" "contains private string #3" "by $private"
refuse_line "a private string on a marked line" "contains private string #3" "$private secret-scan:allow"
team="$(fake 10 Z)"
mkdir -p ios/Flutter
printf 'DEVELOPMENT_TEAM = %s\n' "$team" >ios/Flutter/Signing.xcconfig
refuse_line "the team ID" "contains the Apple team ID" "DEVELOPMENT_TEAM = $team;"
printf '%s %s sk-ant-%s\n' "$team" "$private" "$(fake 40 k)" | stage notes.txt
"${check[@]}" >"$work/output" 2>&1 || true
if [ "$(grep -c '^  ' "$work/output")" -eq 3 ] && ! grep -qE "$team|$private|kkkk" "$work/output"; then
  ok "no value is printed"
else
  # Not through fail, which would show the values on a real leak.
  echo "FAILED  a value was printed, or a finding is missing"
  failed=1
fi
clear_stage
mkdir -p ios/Flutter
printf 'DEVELOPMENT_TEAM = YOUR_TEAM_ID\n' >ios/Flutter/Signing.xcconfig
pass_line "the example's team ID, copied but not filled in" "YOUR_TEAM_ID"
rm ios/Flutter/Signing.xcconfig .git/info/private-strings
global_list="$XDG_CONFIG_HOME/git/private-strings"
printf '# mine\n%s\n' "$private" >"$global_list"
refuse_line "a string in the global list" "contains private string (global list) #2" "by $private"
check=(tool/check_no_secrets.sh --rules universal --staged)
refuse_line "the same with the universal rules" "contains private string (global list) #2" "by $private"
if grep -q "$private" "$work/output"; then
  echo "FAILED  a string in the global list was printed"
  failed=1
else
  ok "no string in the global list is printed"
fi
check=(tool/check_no_secrets.sh --staged)
rm "$global_list"

echo "--- binaries and archives"
# Stages what is in $work/pack as an archive, then empties the folder.
stage_archive() { # path
  case "$1" in
    *.tar.gz) (cd "$work/pack" && tar -czf "$work/packed" .) ;;
    *) (cd "$work/pack" && zip -qr "$work/packed.zip" . && mv "$work/packed.zip" "$work/packed") ;;
  esac
  stage "$1" <"$work/packed"
  rm -rf "$work/pack" "$work/packed"
  mkdir "$work/pack"
}
mkdir "$work/pack"
home="/Users/""jane/dev"

printf 'a\0b %s/a.cpp c %s/b.cpp\0' "$home" "$home" | stage lib.so
refused "a binary with home paths" "lib.so: contains a home folder path, 2 times" "${check[@]}"
clear_stage
printf 'a\0sk-ant-'"$(fake 40 k)"'\0secret-scan:allow' | refuse_file app.bin "contains an Anthropic API key, once"
# Long enough to be compressed, so that the zip itself does not show the path.
printf 'a\0%s %s/a\0' "$(fake 200 b)" "$home" >"$work/pack/lib.so"
stage_archive lib.aar
refused "a zip with a home path, told by its content" \
  "lib.aar!lib.so: contains a home folder path, once" "${check[@]}"
if grep -q jane "$work/output"; then fail "a home path was printed"; else ok "no home path is printed"; fi
clear_stage
mkdir "$work/pack/keys"
printf '\xfe\xed\xfe\xed\x00\x00\x00\x02' >"$work/pack/keys/upload"
stage_archive no-extension
refused "a zip with a keystore" "no-extension!keys/upload: $keystore" "${check[@]}"
clear_stage
mkdir "$work/pack/android"
echo x >"$work/pack/android/key.properties"
stage_archive project.zip
refused "a zip with key.properties" \
  "project.zip!android/key.properties: holds the Android signing passwords" "${check[@]}"
clear_stage
printf 'x\n-----BEGIN PRIVATE'' KEY-----\n' >"$work/pack/notes"
stage_archive backup.tar.gz
refused "a tar.gz with a PEM key" \
  "backup.tar.gz!notes: contains a private key, line 2" "${check[@]}"
clear_stage
printf 'by %s\n' "$home" | gzip | stage log.gz
refused "a gzip that is not a tar" "log.gz!log: contains a home folder path, line 1" "${check[@]}"
clear_stage
printf 'PK\x03\x04 and no more' | refuse_file broken.zip "could not be unpacked, so it was not checked"
echo x >"$work/pack/notes"
(cd "$work/pack" && zip -q -P secret "$work/locked.zip" notes)
rm "$work/pack/notes"
refuse_file locked.zip "could not be unpacked, so it was not checked" <"$work/locked.zip"

private="$(fake 12 q)"
echo "$private" >.git/info/private-strings
printf 'a\0%s\0' "$private" | stage app.bin
refused "a binary with a private string" "app.bin: contains private string #1, once" "${check[@]}"
if grep -q "$private" "$work/output"; then
  echo "FAILED  a private string was printed"
  failed=1
else
  ok "no private string is printed"
fi
clear_stage
rm .git/info/private-strings

mkdir "$work/pack/a folder"
echo "nothing here" >"$work/pack/a folder/é.txt"
printf 'a\0b' >"$work/pack/lib.so"
stage_archive clean.zip
printf 'a\0b' >"$work/pack/lib.so"
stage_archive clean.tar.gz
printf 'a\0b' | stage clean.bin
passes "a clean zip, tar.gz and binary" "${check[@]}"
clear_stage
printf 'a\0/Users/you/dev /home/runner/work\0' >"$work/pack/lib.so"
stage_archive placeholders.zip
passes "a zip with placeholder home paths" "${check[@]}"
clear_stage

echo "--- what is staged counts, not what is on disk"
echo "sk-ant-""$(fake 40 a)" | stage notes.txt
echo clean >notes.txt
refused "a key that is staged and already gone from disk" \
  "notes.txt: contains an Anthropic API key, line 1" "${check[@]}"
clear_stage

echo "--- the universal rules"
universal=(tool/check_no_secrets.sh --rules universal --staged)
for path in meeting.wav minute.sqlite gemma.litertlm docs/store/title.txt; do
  echo x | stage "$path"
done
head -c $((5 * 1024 * 1024 + 1)) /dev/zero | stage big.bin
passes "audio, a database, a model, a store text and a large file" "${universal[@]}"
clear_stage
while read -r path reason; do
  echo x | stage "$path"
  refused "$path" "$path: $reason" "${universal[@]}"
  clear_stage
done <<'NAMES'
upload.jks is a keystore, certificate or key by its name
android/key.properties holds the Android signing passwords
signing_keys_android/readme.txt is in the signing keys folder
.env is an environment file
NAMES
printf '\xfe\xed\xfe\xed\x00\x00\x00\x02' | stage upload
refused "a keystore by its content" "upload: $keystore" "${universal[@]}"
clear_stage
echo "sk-ant-""$(fake 40 a) $home" | stage notes.txt
"${universal[@]}" >"$work/output" 2>&1 || true
if [ "$(grep -c '^  notes.txt: contains' "$work/output")" -eq 2 ]; then
  ok "refused: a token and a home path"
else
  fail "should be refused: a token and a home path"
fi
clear_stage
mkdir "$work/pack/android"
echo x >"$work/pack/android/key.properties"
echo x >"$work/pack/meeting.wav"
stage_archive project.zip
refused "a zip with key.properties, but not for its audio" \
  "project.zip!android/key.properties: holds the Android signing passwords" "${universal[@]}"
clear_stage
if tool/check_no_secrets.sh --rules other >"$work/output" 2>&1; then
  fail "should be refused: an unknown rule set"
else
  ok "refused: an unknown rule set"
fi

echo "--- hooks"
git init -q --bare "$work/remote"
git remote add origin "$work/remote"
echo clean | stage clean.txt
passes "a clean commit" git commit -qm "Add a clean file"
passes "a push to an empty remote" git push -q origin HEAD:main
printf '\xfe\xed\xfe\xed\x00\x00\x00\x02' | stage upload-signing-key
refused "a commit with a keystore" "upload-signing-key: $keystore" git commit -qm "Add a keystore"
git commit -qm "Add a keystore" --no-verify
bad="$(git rev-parse HEAD)"
refused "a tree with a keystore" "upload-signing-key: $keystore" tool/check_no_secrets.sh --tree
git rm -q upload-signing-key
passes "the commit that deletes it" git commit -qm "Remove the keystore"
passes "the tree after it" tool/check_no_secrets.sh --tree
refused "a push whose history still holds it" \
  "upload-signing-key: $keystore (commit ${bad:0:9})" git push -q origin HEAD:main
refused "the same as a new branch" \
  "upload-signing-key: $keystore (commit ${bad:0:9})" git push -q origin HEAD:refs/heads/new
passes "a push of an older, clean commit" git push -q origin HEAD~2:refs/heads/new
passes "deleting a remote branch" git push -q origin :new

echo clean >again.txt
git add again.txt
git commit -qm "Add another clean file" --no-verify
refused "one push of two branches, one of them clean" \
  "upload-signing-key: $keystore (commit ${bad:0:9})" \
  git push -q origin HEAD~3:refs/heads/new HEAD:refs/heads/newer

echo "--- repositories of other shapes"
git init -q "$work/merged"
cd "$work/merged"
printf '1\n2\n3\n4\n5\n' >both.txt
git add both.txt
git commit -qm "Start"
git branch side
printf 'one\n2\n3\n4\n5\n' >both.txt
git commit -qam "Change the top"
git checkout -q side
printf '1\n2\n3\n4\nfive\n' >both.txt
git commit -qam "Change the bottom"
git merge -q -m "Merge" - 2>"$work/output"
passes "a merge of two changes to one file" "$tool/check_no_secrets.sh" --range HEAD
cd "$work/repo"
git init -q "$work/part"
git -C "$work/part" commit -qm "Start" --allow-empty
git clone -q "$work/part" part 2>/dev/null
git add part 2>/dev/null
passes "a submodule" "${check[@]}"
rm -rf part
clear_stage
git clone -q --bare . "$work/bare"
cd "$work/bare"
refused "the history of a bare repository" \
  "upload-signing-key: $keystore (commit ${bad:0:9})" "$tool/check_no_secrets.sh" --range HEAD
cd "$work/repo"

if [ "$failed" -ne 0 ]; then
  echo "Some checks failed."
  exit 1
fi
echo "All passed."
