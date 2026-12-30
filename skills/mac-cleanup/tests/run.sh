#!/bin/bash
# Safety tests for mac-cleanup. Everything runs against a throwaway fake home
# directory, so no real cache, file or Trash is touched.
#
# usage: tests/run.sh

unset CDPATH
set -u
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$REPO/scripts"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/mac-cleanup-test.XXXXXX")" || exit 1
WORK="$(cd "$WORK" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT

export HOME="$WORK/home"
export MAC_CLEANUP_NO_FINDER=1
OUTSIDE="$WORK/outside"

PASS=0
FAIL=0

ok() {
  PASS=$((PASS + 1))
  printf 'ok    %s\n' "$1"
}

bad() {
  FAIL=$((FAIL + 1))
  printf 'FAIL  %s\n' "$1"
}

check() { # <description> <command...>
  local d="$1"
  shift
  if "$@" >/dev/null 2>&1; then ok "$d"; else bad "$d"; fi
}

check_not() { # <description> <command...>
  local d="$1"
  shift
  if "$@" >/dev/null 2>&1; then bad "$d"; else ok "$d"; fi
}

contains() { # <text> <needle>
  case "$1" in
    *"$2"*) return 0 ;;
  esac
  return 1
}

fill() { # <file> : create a 1 MB file, with parents
  mkdir -p "$(dirname "$1")"
  dd if=/dev/zero of="$1" bs=1024 count=1024 2>/dev/null
}

old() { # <path>... : make things look two years old
  touch -t 202401010000 "$@"
}

# apply <script> <args...> : the dry run, then the same request with --apply.
# --apply alone is refused, so every test that expects a deletion goes through here.
apply() {
  local s="$1"
  shift
  "$s" "$@" >/dev/null 2>&1
  "$s" --apply "$@"
}

exits() { # <code> <command...> : 0 when the command exits with exactly that code
  local want="$1" got=0
  shift
  "$@" >/dev/null 2>&1 || got=$?
  [ "$got" -eq "$want" ]
}

fails_with() { # <text> <command...> : 0 when the command fails and says <text> on stderr
  local needle="$1" err rc=0
  shift
  err="$("$@" 2>&1 >/dev/null)" || rc=$?
  [ "$rc" -ne 0 ] && contains "$err" "$needle"
}

skipped() {
  printf 'skip  %s\n' "$1"
}

# Tests that reach a folder through a differently-cased name only mean something
# on a case-insensitive volume, which is what a Mac has by default.
: >"$WORK/CaseProbe"
if [ -e "$WORK/caseprobe" ]; then CASE_INSENSITIVE=1; else CASE_INSENSITIVE=0; fi
ESC="$(printf '\033')"
# Spellings that only the file system folds: the Kelvin sign for k, an e with a
# combining accent for a precomposed one, a capital accented E, and a
# right-to-left override.
KELVIN="$(printf '\342\204\252')"
E_NFC="$(printf '\303\251')"
E_NFD="$(printf 'e\314\201')"
E_UPPER="$(printf '\303\211')"
RLO="$(printf '\342\200\256')"

STATE="$HOME/.local/state/mac-cleanup"
PREV="$STATE/previews"
LOG="$STATE/operations.log"
KEEP="$HOME/.config/mac-cleanup/keep"

clear_previews() { # forget every recorded dry run
  [ ! -d "$PREV" ] || find "$PREV" -mindepth 1 -maxdepth 1 ! -type d -delete
}

# ---- fixture ---------------------------------------------------------------
mkdir -p "$HOME/.Trash" "$HOME/Documents" "$HOME/Downloads" "$OUTSIDE"
fill "$HOME/Library/Developer/Xcode/DerivedData/App-abc/Build/big.o"
fill "$HOME/.npm/_cacache/content/blob"
fill "$HOME/Library/Caches/pip/wheel.whl"
fill "$HOME/Library/Caches/com.example.app/data.bin"
fill "$HOME/Library/Caches/com.apple.Safari/data.bin"
fill "$HOME/Library/Developer/Xcode/Archives/2024/App.xcarchive/dsym"
fill "$HOME/Documents/keep.txt"
fill "$OUTSIDE/precious.txt"
fill "$OUTSIDE/yarn/precious.txt"
ln -s "$OUTSIDE/yarn" "$HOME/Library/Caches/Yarn"
ln -s "$OUTSIDE/precious.txt" "$HOME/Library/Caches/pip/link-to-outside"
fill "$HOME/Library/Logs/old.log"
fill "$HOME/Library/Logs/new.log"
old "$HOME/Library/Logs/old.log"

# ---- scan ------------------------------------------------------------------
out="$("$S/scan.sh" 2>&1)"
check "scan lists xcode-derived-data" contains "$out" "xcode-derived-data"
check "scan lists npm-cache" contains "$out" "npm-cache"
check "scan lists review-tier xcode-archives" contains "$out" "xcode-archives"
check_not "scan never offers Apple caches" contains "$out" "cache:com.apple"
check "scan deleted nothing" test -f "$HOME/Library/Developer/Xcode/DerivedData/App-abc/Build/big.o"

# ---- clean: dry run is the default -----------------------------------------
out="$("$S/clean.sh" xcode-derived-data npm-cache 2>&1)"
check "dry run says so" contains "$out" "Dry run"
check "dry run keeps DerivedData" test -f "$HOME/Library/Developer/Xcode/DerivedData/App-abc/Build/big.o"
check "dry run keeps npm cache" test -f "$HOME/.npm/_cacache/content/blob"

out="$("$S/clean.sh" --all-safe 2>&1)"
check "--all-safe dry run keeps files" test -f "$HOME/Library/Caches/pip/wheel.whl"
check_not "--all-safe leaves review tier alone" contains "$out" "xcode-archives"
check "dry run states how long the preview is valid" contains "$out" "valid for 30 minutes"

# ---- clean: apply ----------------------------------------------------------
apply "$S/clean.sh" --force xcode-derived-data npm-cache pip-cache >/dev/null 2>&1
check_not "apply empties DerivedData" test -e "$HOME/Library/Developer/Xcode/DerivedData/App-abc"
check "apply keeps the DerivedData folder itself" test -d "$HOME/Library/Developer/Xcode/DerivedData"
check_not "apply empties npm cache" test -e "$HOME/.npm/_cacache/content"
check_not "apply removes a symlink inside a cache" test -L "$HOME/Library/Caches/pip/link-to-outside"
check "apply does not follow that symlink" test -f "$OUTSIDE/precious.txt"
check "apply leaves untargeted files alone" test -f "$HOME/Documents/keep.txt"
check "apply leaves untargeted caches alone" test -f "$HOME/Library/Caches/com.example.app/data.bin"

# ---- clean: guards ---------------------------------------------------------
apply "$S/clean.sh" yarn-cache >/dev/null 2>&1
check "symlinked cache folder is not followed" test -f "$OUTSIDE/yarn/precious.txt"

# These are refused for what they are (exit 1), not for the missing preview (exit 4),
# and stay refused when a dry run of the same request came first.
check "unknown target is rejected" exits 1 "$S/clean.sh" --apply no-such-target
check "unknown target is rejected after a dry run too" exits 1 apply "$S/clean.sh" no-such-target
check "path traversal in cache: is rejected" exits 1 apply "$S/clean.sh" "cache:../../Documents"
check "traversal did not delete anything" test -f "$HOME/Documents/keep.txt"
check "Apple caches are rejected" exits 1 apply "$S/clean.sh" "cache:com.apple.Safari"
check "Apple cache is untouched" test -f "$HOME/Library/Caches/com.apple.Safari/data.bin"
check "absolute paths are rejected" exits 1 apply "$S/clean.sh" "$HOME/Documents"
check "absolute path did not delete anything" test -f "$HOME/Documents/keep.txt"

"$S/clean.sh" --apply ios-backups docker >/dev/null 2>&1
out="$("$S/clean.sh" --apply ios-backups 2>&1)"
check "manual-only targets are never cleaned" contains "$out" "manual-only"

apply "$S/clean.sh" cache:com.example.app >/dev/null 2>&1
check_not "cache:<name> cleans a chosen app cache" test -e "$HOME/Library/Caches/com.example.app/data.bin"

apply "$S/clean.sh" old-logs >/dev/null 2>&1
check_not "old-logs removes old logs" test -e "$HOME/Library/Logs/old.log"
check "old-logs keeps recent logs" test -f "$HOME/Library/Logs/new.log"

mkdir -p "$WORK/elsewhere"
fill "$WORK/elsewhere/Xcode/DerivedData/x"
mkdir -p "$WORK/home2/Library/Developer"
ln -s "$WORK/elsewhere/Xcode" "$WORK/home2/Library/Developer/Xcode"
(
  export HOME="$WORK/home2"
  apply "$S/clean.sh" xcode-derived-data >/dev/null 2>&1
)
check "symlinked parent folder is not followed" test -f "$WORK/elsewhere/Xcode/DerivedData/x"

# ---- allowlist table -------------------------------------------------------
malformed="$(bash -c '. "$1/lib.sh"; mc_targets' _ "$S" | awk -F'|' 'NF != 6 || $2 !~ /^(safe|review|manual)$/ || $3 !~ /^(dir|cmd|info)$/')"
check "every target line has six well-formed columns" test -z "$malformed"
dupes="$(bash -c '. "$1/lib.sh"; mc_targets' _ "$S" | cut -d'|' -f1 | sort | uniq -d)"
check "target ids are unique" test -z "$dupes"

# ---- app data folders: only the cache folders inside them go ----------------
AS="$HOME/Library/Application Support"
fill "$AS/Slack/Cache/Cache_Data/blob"
fill "$AS/Slack/Code Cache/js/blob"
fill "$AS/Slack/logs/app.log"
fill "$AS/Slack/storage/root-state.json"
fill "$AS/Slack/Cookies"
fill "$AS/Notion/Partitions/notion/Cache/blob"
fill "$AS/Notion/Partitions/notion/IndexedDB/data"
fill "$AS/Notion/notion.db"
fill "$AS/Google/Chrome/Default/Code Cache/js/blob"
fill "$AS/Google/Chrome/Default/History"
fill "$AS/Google/Chrome/Default/Extensions/abc/Cache/keep-me-two-levels-down"
fill "$HOME/Library/Caches/Google/Chrome/Default/Cache/blob"

out="$("$S/clean.sh" --force slack-cache notion-cache chrome-cache 2>&1)"
check "app cache dry run keeps files" test -f "$AS/Slack/Cache/Cache_Data/blob"
check_not "app cache dry run never mentions app data" contains "$out" "storage"

apply "$S/clean.sh" --force slack-cache notion-cache chrome-cache >/dev/null 2>&1
check_not "app cache: Cache is emptied" test -e "$AS/Slack/Cache/Cache_Data"
check_not "app cache: Code Cache is emptied" test -e "$AS/Slack/Code Cache/js"
check_not "app cache: logs are emptied" test -e "$AS/Slack/logs/app.log"
check "app cache: app state is kept" test -f "$AS/Slack/storage/root-state.json"
check "app cache: cookies are kept" test -f "$AS/Slack/Cookies"
check_not "app cache: partition cache is emptied" test -e "$AS/Notion/Partitions/notion/Cache/blob"
check "app cache: partition data is kept" test -f "$AS/Notion/Partitions/notion/IndexedDB/data"
check "app cache: app database is kept" test -f "$AS/Notion/notion.db"
check_not "browser profile code cache is emptied" test -e "$AS/Google/Chrome/Default/Code Cache/js"
check "browser history is kept" test -f "$AS/Google/Chrome/Default/History"
check "folders deeper than a profile are not searched" test -f "$AS/Google/Chrome/Default/Extensions/abc/Cache/keep-me-two-levels-down"
check_not "browser cache in ~/Library/Caches is emptied" test -e "$HOME/Library/Caches/Google/Chrome/Default"

# ---- poetry keeps virtualenvs in its cache folder ---------------------------
fill "$HOME/Library/Caches/pypoetry/artifacts/a.whl"
fill "$HOME/Library/Caches/pypoetry/virtualenvs/proj-py3.12/bin/python"
apply "$S/clean.sh" poetry-cache >/dev/null 2>&1
check_not "poetry-cache removes downloads" test -e "$HOME/Library/Caches/pypoetry/artifacts/a.whl"
check "poetry-cache keeps virtualenvs" test -f "$HOME/Library/Caches/pypoetry/virtualenvs/proj-py3.12/bin/python"
check "cache:pypoetry is rejected" exits 1 apply "$S/clean.sh" cache:pypoetry
check "virtualenvs survive cache:pypoetry" test -f "$HOME/Library/Caches/pypoetry/virtualenvs/proj-py3.12/bin/python"

fill "$HOME/.ollama/models/blobs/sha256-abc"
"$S/clean.sh" --apply ai-models runtime-versions >/dev/null 2>&1
check "AI models are manual-only" test -f "$HOME/.ollama/models/blobs/sha256-abc"

check_not "HOME=/ is refused" env HOME=/ "$S/clean.sh" --all-safe
check_not "relative HOME is refused" env HOME=home "$S/clean.sh" --all-safe

# ---- suggest ---------------------------------------------------------------
fill "$HOME/code/stale-app/node_modules/pkg/index.js"
dd if=/dev/zero of="$HOME/code/stale-app/node_modules/pkg/blob" bs=1048576 count=25 2>/dev/null
echo '{}' >"$HOME/code/stale-app/package.json"
old "$HOME/code/stale-app/package.json"

fill "$HOME/code/live-app/node_modules/pkg/index.js"
dd if=/dev/zero of="$HOME/code/live-app/node_modules/pkg/blob" bs=1048576 count=25 2>/dev/null
echo '{}' >"$HOME/code/live-app/package.json"

mkdir -p "$HOME/code/not-a-project/node_modules/pkg"
dd if=/dev/zero of="$HOME/code/not-a-project/node_modules/pkg/blob" bs=1048576 count=25 2>/dev/null

dd if=/dev/zero of="$HOME/Downloads/installer.dmg" bs=1048576 count=3 2>/dev/null
dd if=/dev/zero of="$HOME/Documents/huge.bin" bs=1048576 count=6 2>/dev/null

dd if=/dev/urandom of="$HOME/Documents/video.mov" bs=1048576 count=3 2>/dev/null
cp "$HOME/Documents/video.mov" "$HOME/Downloads/video copy.mov"
ln "$HOME/Documents/video.mov" "$HOME/Documents/video-hardlink.mov"
dd if=/dev/urandom of="$HOME/Documents/other.mov" bs=1048576 count=3 2>/dev/null
mkdir -p "$HOME/.tool"
cp "$HOME/Documents/other.mov" "$HOME/.tool/other.mov"

out="$("$S/suggest.sh" --personal --min-size 5 --dup-min-size 2 --days 90 2>&1)"
dups="$(printf '%s\n' "$out" | sed -n '/^== Duplicate files/,/^== Installers/p')"
check "suggest finds duplicate files" contains "$dups" "Downloads/video copy.mov"
check_not "suggest does not count a hard link as a duplicate" contains "$dups" "video-hardlink.mov"
check_not "suggest ignores same-size files with different content" contains "$dups" "Documents/other.mov"
check_not "suggest ignores duplicates inside hidden tool folders" contains "$dups" ".tool/other.mov"
check "suggest finds a large file" contains "$out" "Documents/huge.bin"
check "suggest finds an installer" contains "$out" "Downloads/installer.dmg"
# The "(can be rebuilt" note only appears in the stale build folder section;
# the large-file section may list files inside these folders too.
check "suggest finds a stale node_modules" contains "$out" "code/stale-app/node_modules  (can be rebuilt"
check_not "suggest skips an active project" contains "$out" "code/live-app/node_modules  (can be rebuilt"
check_not "suggest skips node_modules without package.json" contains "$out" "code/not-a-project/node_modules  (can be rebuilt"
check "suggest deleted nothing" test -d "$HOME/code/stale-app/node_modules"

# ---- trash -----------------------------------------------------------------
"$S/trash.sh" "$HOME/code/stale-app/node_modules" >/dev/null 2>&1
check "trash dry run keeps the item" test -d "$HOME/code/stale-app/node_modules"

apply "$S/trash.sh" "$HOME/code/stale-app/node_modules" >/dev/null 2>&1
check_not "trash moves the item away" test -e "$HOME/code/stale-app/node_modules"
check "trash keeps it recoverable in the Trash" test -f "$HOME/.Trash/node_modules/pkg/index.js"

apply "$S/trash.sh" "$HOME/code/live-app/node_modules" >/dev/null 2>&1
check "trash never overwrites an item already in the Trash" test -f "$HOME/.Trash/node_modules/pkg/index.js"
check_not "second item with the same name is still moved" test -e "$HOME/code/live-app/node_modules"

check "trash refuses ~/Documents" exits 1 apply "$S/trash.sh" "$HOME/Documents"
# shellcheck disable=SC2088  # literal ~ in a test description
check "~/Documents is intact" test -f "$HOME/Documents/keep.txt"
check "trash refuses ~/Library contents" exits 1 apply "$S/trash.sh" "$HOME/Library/Caches"
check "trash refuses hidden home folders" exits 1 apply "$S/trash.sh" "$HOME/.npm"
check "trash refuses paths outside home" exits 1 apply "$S/trash.sh" "$OUTSIDE/precious.txt"
check "outside file is intact" test -f "$OUTSIDE/precious.txt"

ln -s "$OUTSIDE/precious.txt" "$HOME/code/link"
apply "$S/trash.sh" "$HOME/code/link" >/dev/null 2>&1
check_not "trashing a symlink moves the link" test -L "$HOME/code/link"
check "trashing a symlink leaves its target alone" test -f "$OUTSIDE/precious.txt"

# ===========================================================================
# Added in this fork
# ===========================================================================

# ---- apply needs a fresh preview of exactly the same list -------------------
fill "$HOME/Library/Caches/pip/wheel.whl"
fill "$HOME/.npm/_cacache/content/blob"
clear_previews

check "apply without a preview exits 4" exits 4 "$S/clean.sh" --apply pip-cache
check "apply without a preview deletes nothing" test -f "$HOME/Library/Caches/pip/wheel.whl"

"$S/clean.sh" npm-cache >/dev/null 2>&1
check "a preview of a different list does not unlock apply" exits 4 "$S/clean.sh" --apply pip-cache
check "a preview of a shorter list does not unlock a longer one" exits 4 "$S/clean.sh" --apply npm-cache pip-cache
check "nothing was deleted by the refused applies" test -f "$HOME/Library/Caches/pip/wheel.whl"
check "--force is part of the previewed request" exits 4 "$S/clean.sh" --apply --force npm-cache
check "the matching apply still works after refusals" exits 0 "$S/clean.sh" --apply npm-cache
check_not "the matching apply cleaned its target" test -e "$HOME/.npm/_cacache/content"

fill "$HOME/.npm/_cacache/content/blob"
check "a preview is used up by one apply" exits 4 "$S/clean.sh" --apply npm-cache
check "the second apply deleted nothing" test -f "$HOME/.npm/_cacache/content/blob"

"$S/clean.sh" pip-cache npm-cache >/dev/null 2>&1
check "order of targets does not matter" exits 0 "$S/clean.sh" --apply npm-cache pip-cache
check_not "both targets were cleaned" test -e "$HOME/Library/Caches/pip/wheel.whl"

fill "$HOME/Library/Caches/pip/wheel.whl"
clear_previews
"$S/clean.sh" pip-cache >/dev/null 2>&1
old "$PREV"/clean-*
check "a stale preview is refused" exits 4 "$S/clean.sh" --apply pip-cache
check "a stale preview deleted nothing" test -f "$HOME/Library/Caches/pip/wheel.whl"

clear_previews
"$S/clean.sh" pip-cache >/dev/null 2>&1
record="$(ls "$PREV"/clean-* 2>/dev/null | head -n 1)"
mv "$record" "$WORK/record-elsewhere"
ln -s "$WORK/record-elsewhere" "$record"
check "a symlinked preview record is refused" exits 4 "$S/clean.sh" --apply pip-cache
check "a symlinked preview deleted nothing" test -f "$HOME/Library/Caches/pip/wheel.whl"
clear_previews

# ---- audit log ---------------------------------------------------------------
check "the log has lines before the dry-run comparison" test -s "$LOG"
before="$(grep -c "" "$LOG" 2>/dev/null)"
"$S/clean.sh" pip-cache >/dev/null 2>&1
"$S/trash.sh" "$HOME/code/live-app/package.json" >/dev/null 2>&1
after="$(grep -c "" "$LOG" 2>/dev/null)"
check "dry runs add nothing to the log" test "$before" = "$after"
"$S/clean.sh" --apply pip-cache >/dev/null 2>&1
check "the log names what was cleaned" grep -q "cleaned.*pip-cache" "$LOG"
check "the log records the apply request" grep -q "apply.*clean.sh --apply pip-cache" "$LOG"
check "the log records refusals" grep -q "refused" "$LOG"
check "the log records what was trashed" grep -q "trashed.*stale-app/node_modules" "$LOG"

fill "$HOME/Library/Caches/pip/wheel.whl"
"$S/clean.sh" pip-cache >/dev/null 2>&1
mv "$STATE" "$WORK/state-elsewhere"
ln -s "$WORK/state-elsewhere" "$STATE"
check "apply exits 3 when the state folder is a symlink" exits 3 "$S/clean.sh" --apply pip-cache
check "nothing is deleted unlogged" test -f "$HOME/Library/Caches/pip/wheel.whl"
check "trash exits 3 when the state folder is a symlink" exits 3 "$S/trash.sh" --apply "$HOME/code/live-app/package.json"
rm -f "$STATE"
mv "$WORK/state-elsewhere" "$STATE"

mv "$LOG" "$WORK/log-elsewhere"
ln -s "$WORK/log-elsewhere" "$LOG"
check "apply exits 3 when the log is a symlink" exits 3 "$S/clean.sh" --apply pip-cache
check "a symlinked log deleted nothing" test -f "$HOME/Library/Caches/pip/wheel.whl"
rm -f "$LOG"
mv "$WORK/log-elsewhere" "$LOG"

# ---- keep list -----------------------------------------------------------------
mkdir -p "$(dirname "$KEEP")"
fill "$HOME/Library/Developer/Xcode/DerivedData/App-def/Build/big.o"
fill "$HOME/.npm/_cacache/content/blob"
fill "$HOME/code/group/Precious/data.bin"
fill "$HOME/code/group/other/data.bin"
cat >"$KEEP" <<'KEEPFILE'
# things this user wants left alone
pip-cache
   ~/Library/Developer/Xcode/DerivedData/
~/Code/Group/precious

# npm-cache
KEEPFILE

out="$(apply "$S/clean.sh" pip-cache xcode-derived-data npm-cache 2>&1)"
check "a kept target is reported as kept" contains "$out" "kept by your keep list"
check "a kept target id survives" test -f "$HOME/Library/Caches/pip/wheel.whl"
check "a kept path protects the target that cleans it" test -f "$HOME/Library/Developer/Xcode/DerivedData/App-def/Build/big.o"
check_not "a commented-out entry keeps nothing" test -e "$HOME/.npm/_cacache/content"
check "an apply of only kept targets needs no preview, deletes nothing and exits 5" exits 5 "$S/clean.sh" --apply pip-cache
check "kept target still there" test -f "$HOME/Library/Caches/pip/wheel.whl"

out="$("$S/scan.sh" 2>&1)"
check "scan marks kept targets" contains "$out" "kept by your keep list"

check "trash refuses an item under a kept path (any case)" exits 1 apply "$S/trash.sh" "$HOME/code/group/Precious/data.bin"
check "the kept item is intact" test -f "$HOME/code/group/Precious/data.bin"
check "trash refuses a folder that contains a kept path" exits 1 apply "$S/trash.sh" "$HOME/code/group"
check "the folder around the kept item is intact" test -f "$HOME/code/group/other/data.bin"
check "trash still moves a neighbour of a kept path" exits 0 apply "$S/trash.sh" "$HOME/code/group/other"
check_not "the neighbour was moved" test -e "$HOME/code/group/other"

fill "$HOME/Library/Caches/com.example.kept/data.bin"
printf 'cache:com.example.kept\n' >>"$KEEP"
apply "$S/clean.sh" cache:com.example.kept >/dev/null 2>&1
check "cache:<name> can be kept" test -f "$HOME/Library/Caches/com.example.kept/data.bin"

mv "$KEEP" "$WORK/keep-elsewhere"
ln -s "$WORK/keep-elsewhere" "$KEEP"
check "a symlinked keep list stops clean" fails_with "keep list" "$S/clean.sh" npm-cache
check "a symlinked keep list stops trash" fails_with "keep list" "$S/trash.sh" "$HOME/code/live-app/package.json"
check "a symlinked keep list stops scan" fails_with "keep list" "$S/scan.sh"
rm -f "$KEEP"
mv "$WORK/keep-elsewhere" "$KEEP"
chmod 000 "$KEEP"
check "an unreadable keep list stops clean" fails_with "keep list" "$S/clean.sh" npm-cache
check "an unreadable keep list stops trash" fails_with "keep list" "$S/trash.sh" "$HOME/code/live-app/package.json"
chmod 600 "$KEEP"
rm -f "$KEEP"

# ---- trash: new refusals -------------------------------------------------------
fill "$HOME/projects/app/file.bin"
check "trash refuses any top-level folder of home" exits 1 apply "$S/trash.sh" "$HOME/projects"
check "trash refuses ~/code as well" exits 1 apply "$S/trash.sh" "$HOME/code"
check "top-level folder is intact" test -f "$HOME/projects/app/file.bin"
fill "$HOME/loose-file.bin"
check "a top-level file can still be trashed" exits 0 apply "$S/trash.sh" "$HOME/loose-file.bin"
check_not "top-level file was moved" test -e "$HOME/loose-file.bin"

mkdir -p "$HOME/code/repo/.git"
fill "$HOME/code/repo/src/main.c"
check "trash refuses a git repository" exits 1 apply "$S/trash.sh" "$HOME/code/repo"
check "the repository is intact" test -f "$HOME/code/repo/src/main.c"
check "something inside a repository can still be trashed" exits 0 apply "$S/trash.sh" "$HOME/code/repo/src"
mkdir -p "$HOME/code/linked"
printf 'gitdir: /somewhere/.git/worktrees/linked\n' >"$HOME/code/linked/.git"
check "trash refuses a linked worktree" exits 1 apply "$S/trash.sh" "$HOME/code/linked"
check "the worktree is intact" test -f "$HOME/code/linked/.git"

check "trash without a preview exits 4" exits 4 "$S/trash.sh" --apply "$HOME/projects/app/file.bin"
check "trash without a preview moves nothing" test -f "$HOME/projects/app/file.bin"

mkdir -p "$HOME/code/many"
many=()
n=1
while [ "$n" -le 26 ]; do
  echo x >"$HOME/code/many/f$n"
  many+=("$HOME/code/many/f$n")
  n=$((n + 1))
done
out="$("$S/trash.sh" "${many[@]}" 2>&1)"
check "a dry run over the bulk limit is not refused" contains "$out" "would trash"
check "a dry run over the bulk limit says --bulk is needed" contains "$out" "needs --bulk"
check "more than 25 items are refused without --bulk" exits 4 "$S/trash.sh" --apply "${many[@]}"
check "the refused bulk run moved nothing" test -f "$HOME/code/many/f26"
check "the same list is accepted with --bulk" exits 0 "$S/trash.sh" --apply --bulk "${many[@]}"
check_not "the bulk run moved the items" test -e "$HOME/code/many/f26"
mkdir -p "$HOME/code/few"
few=()
n=1
while [ "$n" -le 25 ]; do
  echo x >"$HOME/code/few/f$n"
  few+=("$HOME/code/few/f$n")
  n=$((n + 1))
done
check "exactly 25 items need no --bulk" exits 0 apply "$S/trash.sh" "${few[@]}"
check_not "the 25 items were moved" test -e "$HOME/code/few/f25"

# ---- suggest: personal folders stay closed by default ---------------------------
dd if=/dev/zero of="$HOME/code/big-build-output.bin" bs=1048576 count=6 2>/dev/null
out="$("$S/suggest.sh" --min-size 5 --dup-min-size 2 --days 90 2>&1)"
check "suggest says what it did not look at" contains "$out" "Not looked at without --personal"
check_not "suggest lists nothing from Documents by default" contains "$out" "Documents/"
check_not "suggest lists nothing from Downloads by default" contains "$out" "Downloads/"
check_not "suggest skips the installer section by default" contains "$out" "== Installers"
check_not "suggest skips the screenshot section by default" contains "$out" "== Screenshots"
check_not "suggest skips the old-downloads section by default" contains "$out" "== Downloads not opened"
check "suggest still finds large files elsewhere" contains "$out" "code/big-build-output.bin"
check_not "--root inside a personal folder is refused" "$S/suggest.sh" --root "$HOME/Documents"
check "--root inside a personal folder works with --personal" "$S/suggest.sh" --personal --root "$HOME/Documents" --min-size 5

# ---- suggest: git worktrees are listed, never offered for the Trash -------------
# suggest.sh must not run git at all: the main repository below has a clean
# filter that leaves a marker file whenever git reads a changed file.
if command -v git >/dev/null 2>&1; then
  G="-c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false"
  git init -q "$HOME/code/main-repo" >/dev/null 2>&1
  printf '* filter=t\n' >"$HOME/code/main-repo/.gitattributes"
  echo one >"$HOME/code/main-repo/tracked.txt"
  git -C "$HOME/code/main-repo" add -A >/dev/null 2>&1
  # shellcheck disable=SC2086  # G is a list of options
  git -C "$HOME/code/main-repo" $G commit -q -m init >/dev/null 2>&1
  git -C "$HOME/code/main-repo" worktree add -q -b wt-branch "$HOME/code/wt-one" >/dev/null 2>&1
  git -C "$HOME/code/main-repo" worktree add -q -b wt-clean "$HOME/code/wt-two" >/dev/null 2>&1
  git -C "$HOME/code/main-repo" worktree add -q --detach "$HOME/code/wt-three" >/dev/null 2>&1
  git -C "$HOME/code/main-repo" config filter.t.clean "touch '$WORK/filter-ran'; cat"
  echo two >"$HOME/code/wt-one/tracked.txt"
  mkdir -p "$HOME/code/has-submodule/sub"
  printf 'gitdir: ../.git/modules/sub\n' >"$HOME/code/has-submodule/sub/.git"
  mkdir -p "$HOME/code/odd-branch" "$HOME/code/fakegit/worktrees/odd" "$HOME/code/fakegit/worktrees/nohead"
  printf 'gitdir: %s\n' "$HOME/code/fakegit/worktrees/odd" >"$HOME/code/odd-branch/.git"
  printf 'ref: refs/heads/ev\033[31mil\n' >"$HOME/code/fakegit/worktrees/odd/HEAD"
  mkdir -p "$HOME/code/nohead" "$HOME/code/linkhead" "$HOME/code/fakegit/worktrees/linkhead"
  printf 'gitdir: %s\n' "$HOME/code/fakegit/worktrees/nohead" >"$HOME/code/nohead/.git"
  printf 'gitdir: %s\n' "$HOME/code/fakegit/worktrees/linkhead" >"$HOME/code/linkhead/.git"
  printf 'ref: refs/heads/LINKED-HEAD\n' >"$HOME/code/fakegit/elsewhere"
  ln -s "$HOME/code/fakegit/elsewhere" "$HOME/code/fakegit/worktrees/linkhead/HEAD"
  # N5: a .git file may point anywhere; a HEAD in a personal folder is not read.
  mkdir -p "$HOME/Documents/secret/worktrees/x" "$HOME/code/n5/wt"
  printf 'ref: refs/heads/SECRET-BRANCH\n' >"$HOME/Documents/secret/worktrees/x/HEAD"
  printf 'gitdir: ../../../Documents/secret/worktrees/x\n' >"$HOME/code/n5/wt/.git"

  out="$("$S/suggest.sh" --min-size 5 --dup-min-size 2 --days 90 2>&1)"
  wt="$(printf '%s\n' "$out" | sed -n '/^== Git worktrees/,$p')"
  check_not "M2 suggest runs nothing from a repository's git config" test -e "$WORK/filter-ran"
  check "suggest lists a linked worktree" contains "$wt" "code/wt-one  (branch wt-branch; uncommitted work not checked)"
  check "suggest lists a second worktree" contains "$wt" "code/wt-two  (branch wt-clean;"
  check "suggest marks a detached worktree" contains "$wt" "code/wt-three  (detached;"
  check_not "the main checkout is not listed as a worktree" contains "$wt" "code/main-repo"
  check_not "a submodule is not listed as a worktree" contains "$wt" "has-submodule"
  check "N13 a worktree whose git folder is missing is listed, and says so" contains "$wt" "code/linked  (branch unknown; its git folder is missing"
  check "a worktree without a HEAD has no branch" contains "$wt" "code/nohead  (branch unknown;"
  check "N5 a HEAD that is a symlink is not read" contains "$wt" "code/linkhead  (branch unknown;"
  check_not "N5 nor is its content shown" contains "$out" "LINKED-HEAD"
  check "N5 a worktree pointing into a personal folder is listed without a branch" contains "$wt" "code/n5/wt  (branch unknown;"
  check_not "N5 a HEAD inside Documents is not read without --personal" contains "$out" "SECRET-BRANCH"
  out2="$("$S/suggest.sh" --personal --min-size 5 --dup-min-size 2 --days 90 2>&1)"
  check "N5 with --personal it is read" contains "$out2" "branch SECRET-BRANCH"
  check "M2 control characters are taken out of a branch name" contains "$wt" "branch ev[31mil;"
  check_not "M2 no escape character reaches the output" contains "$out" "$ESC"
  check "M2 no escape character reaches the output (and something was printed)" test -n "$out"
  check "suggest says how worktrees are removed" contains "$wt" "git worktree remove"
  check "suggest says uncommitted work was not checked" contains "$wt" "Run 'git status'"
  check "trash refuses a real worktree" exits 1 apply "$S/trash.sh" "$HOME/code/wt-one"
  check "the worktree's files are intact" test -f "$HOME/code/wt-one/tracked.txt"
  # The fixture has teeth: git itself does run the filter for the same worktree.
  git -C "$HOME/code/wt-one" status --porcelain >/dev/null 2>&1
  check "M2 fixture: a git status would have run the filter" test -e "$WORK/filter-ran"
else
  skipped "git is not installed; worktree tests not run"
fi

# ===========================================================================
# Regression tests for the security review (H1-H3, M1-M6, L1-L5)
# ===========================================================================
clear_previews

# ---- H1: names are compared without regard to case in trash.sh ---------------
fill "$HOME/Library/Keychains/login.keychain-db"
if [ "$CASE_INSENSITIVE" -eq 1 ]; then
  out="$(apply "$S/trash.sh" "$HOME/library/Keychains/login.keychain-db" 2>&1)"
  check "H1 trash refuses ~/library, whatever its case" contains "$out" "inside ~/Library"
  check "H1 the keychain is intact" test -f "$HOME/Library/Keychains/login.keychain-db"
  out="$(apply "$S/trash.sh" "$HOME/DOCUMENTS" 2>&1)"
  check "H1 trash refuses ~/DOCUMENTS" contains "$out" "a standard home folder"
  check "H1 Documents is intact" test -f "$HOME/Documents/keep.txt"
else
  skipped "H1 needs a case-insensitive volume"
fi

# ---- H2: cache names and keep-list targets, whatever their case ----------------
check "H2 cache:COM.APPLE.Safari is rejected" exits 1 apply "$S/clean.sh" "cache:COM.APPLE.Safari"
out="$("$S/clean.sh" "cache:COM.APPLE.Safari" "cache:Pypoetry" 2>&1)"
check "H2 both are rejected by name" test "$(printf '%s\n' "$out" | grep -c 'not an allowed cache name')" -eq 2
check "H2 Apple's cache is intact" test -f "$HOME/Library/Caches/com.apple.Safari/data.bin"
check "H2 cache:Pypoetry is rejected" exits 1 apply "$S/clean.sh" "cache:Pypoetry"
check "H2 Poetry virtualenvs are intact" test -f "$HOME/Library/Caches/pypoetry/virtualenvs/proj-py3.12/bin/python"
fill "$HOME/Library/Caches/pip/wheel.whl"
fill "$HOME/Library/Caches/com.example.kept/data.bin"
printf 'PIP-CACHE\ncache:com.example.kept\n' >"$KEEP"
printf 'PIP-CACHE\ncache:COM.Example.KEPT\n' >"$KEEP"
out="$(apply "$S/clean.sh" pip-cache cache:com.example.kept 2>&1)"
check "H2 a kept target id matches in any case" test -f "$HOME/Library/Caches/pip/wheel.whl"
check "H2 a kept cache name matches in any case" test -f "$HOME/Library/Caches/com.example.kept/data.bin"
check "H2 both are reported as kept" test "$(printf '%s\n' "$out" | grep -c 'kept by your keep list')" -eq 2
rm -f "$KEEP"

# ---- H3: names starting with - cannot widen what is trashed --------------------
fill "$HOME/code/proj/keep.bin"
echo x >"$HOME/code/proj/-x"
mkdir -p "$HOME/code/proj/-"
echo y >"$HOME/code/proj/-/f"
in_proj() {
  (cd "$HOME/code/proj" && "$@")
}
check "H3 a file named -x is trashed on its own" exits 0 in_proj apply "$S/trash.sh" -- -x
check_not "H3 the -x file was moved" test -e "$HOME/code/proj/-x"
check "H3 the folder around -x is intact" test -f "$HOME/code/proj/keep.bin"
check "H3 a path through a folder named - works" exits 0 in_proj apply "$S/trash.sh" -- -/f
check_not "H3 the file under - was moved" test -e "$HOME/code/proj/-/f"
check "H3 the folder is still intact" test -f "$HOME/code/proj/keep.bin"
check "H3 an empty name is refused" exits 1 in_proj apply "$S/trash.sh" -- ""
check "H3 a name ending in /. is refused" exits 1 in_proj apply "$S/trash.sh" -- "-/."
check "H3 nothing else left the folder" test -d "$HOME/code/proj/-"

# ---- M1: --root stays inside the home folder ------------------------------------
check "M1 --root ~/Library is refused" fails_with "Library" "$S/suggest.sh" --root "$HOME/Library"
check "M1 --root inside ~/Library is refused, also with --personal" fails_with "Library" "$S/suggest.sh" --personal --root "$HOME/Library/Caches"
check "M1 --root in a dot-folder is refused" fails_with "hidden folder" "$S/suggest.sh" --root "$HOME/.npm"
check "M1 --root / is refused" fails_with "home folder" "$S/suggest.sh" --root /
check "M1 --root outside the home folder is refused" fails_with "home folder" "$S/suggest.sh" --root "$OUTSIDE"
check "M1 --root in a project folder still works" "$S/suggest.sh" --root "$HOME/code/live-app" --min-size 5
if [ "$CASE_INSENSITIVE" -eq 1 ]; then
  check "M1 --root ~/documents is refused without --personal" fails_with "personal folder" "$S/suggest.sh" --root "$HOME/documents"
  check "M1 --root ~/LIBRARY is refused" fails_with "Library" "$S/suggest.sh" --root "$HOME/LIBRARY"
  out="$("$S/suggest.sh" --root "$WORK/HOME" --min-size 5 --dup-min-size 2 2>&1)"
  check "M1 a home folder named in another case is still searched" contains "$out" "code/big-build-output.bin"
  check_not "M1 and nothing from Documents is listed" contains "$out" "Documents/"
  check_not "M1 nor from Downloads" contains "$out" "Downloads/"
else
  skipped "M1 case tests need a case-insensitive volume"
fi

# ---- M3: a newline in a profile folder's name ------------------------------------
CH="$AS/Google/Chrome"
fill "$CH/Default/Login Data"
fill "$CH/Default/Cache/blob"
fill "$CH/Default
x/Cache/blob"
apply "$S/clean.sh" --force chrome-cache >/dev/null 2>&1
check "M3 the real profile's Login Data survives" test -f "$CH/Default/Login Data"
check "M3 the real profile's history survives" test -f "$CH/Default/History"
check_not "M3 the real profile's cache was still cleaned" test -e "$CH/Default/Cache/blob"
check "M3 the oddly named folder is left alone" test -f "$CH/Default
x/Cache/blob"

# ---- M4: a keep list line that is not understood stops everything ---------------
for bad in 'npm-cache  # never' 'code/keepme' '$HOME/x' '~' '/' '~/' 'no-such-target' 'cache:a/b' '~/code/../Documents' '~/code//x'; do
  printf '# a comment\n%s\n' "$bad" >"$KEEP"
  check "M4 the keep list line '$bad' stops clean.sh" fails_with "keep list" "$S/clean.sh" npm-cache
done
check "M4 it stops scan.sh too" fails_with "line 2" "$S/scan.sh"
check "M4 it stops trash.sh too" fails_with "keep list" "$S/trash.sh" "$HOME/code/live-app/package.json"
printf 'PIP-CACHE\nCache:com.apple.Safari\ncache:pypoetry\n~/code/x/\n/Volumes/Backup\n' >"$KEEP"
check "M4 well-formed lines of every kind are accepted" exits 0 "$S/clean.sh" npm-cache
rm -f "$KEEP"

# ---- M5: tools that clean for us are asked where, and held to the same checks ----
# go and pnpm are stand-ins here: a folder first on PATH holds scripts that only
# record how they were called. Nothing below runs unless they are what PATH finds.
STUB="$WORK/stub"
mkdir -p "$STUB"
for tool in go pnpm; do
  cat >"$STUB/$tool" <<STUBEOF
#!/bin/bash
printf '$tool %s (cwd %s)\n' "\$*" "\$(pwd)" >>"$WORK/stub-calls"
case "\$*" in
  "env GOMODCACHE" | "store path") cat "$WORK/stub-dir" ;;
esac
STUBEOF
  chmod +x "$STUB/$tool"
done
stubbed() {
  (
    PATH="$STUB:/usr/bin:/bin:/usr/sbin:/sbin"
    export PATH
    "$@"
  )
}
if [ "$(stubbed bash -c 'command -v go')" = "$STUB/go" ] && [ "$(stubbed bash -c 'command -v pnpm')" = "$STUB/pnpm" ]; then
  # N2: the folder a tool reports must be one of its default folders.
  : >"$WORK/stub-calls"
  for bad in "$OUTSIDE/gomod" "$HOME/Library/Mail" "$HOME/Documents/proj/mod" "$HOME/gostuff/mod" \
    "$HOME/Library/pnpm/store/v10x" "$HOME/Library/pnpm/store/v10/files" "$HOME/Library/pnpm/store-old"; do
    fill "$bad/x"
    printf '%s\n' "$bad" >"$WORK/stub-dir"
    check "N2 go-mod-cache reported at ${bad#"$WORK"/} is refused" exits 1 stubbed apply "$S/clean.sh" go-mod-cache
    check "N2 pnpm-store reported at ${bad#"$WORK"/} is refused" exits 1 stubbed apply "$S/clean.sh" pnpm-store
    check "N2 ${bad#"$WORK"/} is untouched" test -f "$bad/x"
  done
  out="$(stubbed "$S/clean.sh" go-mod-cache pnpm-store 2>&1)"
  check "N2 the reason is given for go" contains "$out" "its go folder is in a non-default place (~/Library/pnpm/store-old)"
  check "N2 the reason is given for pnpm" contains "$out" "its pnpm folder is in a non-default place"
  check_not "N2 neither tool was told to delete" grep -q -e 'go clean' -e 'pnpm store prune' "$WORK/stub-calls"
  check "M5 go is asked from /" grep -q 'go env GOMODCACHE (cwd /)' "$WORK/stub-calls"
  check "M5 pnpm is asked from /" grep -q 'pnpm store path (cwd /)' "$WORK/stub-calls"

  fill "$HOME/go/pkg/mod/x"
  printf '%s\n' "$HOME/go/pkg/mod" >"$WORK/stub-dir"
  : >"$WORK/stub-calls"
  out="$(stubbed "$S/clean.sh" go-mod-cache 2>&1)"
  check "N2 go's default folder is accepted and named in the dry run" contains "$out" "go clean -modcache in ~/go/pkg/mod"
  check_not "M5 the dry run does not delete" grep -q 'go clean' "$WORK/stub-calls"
  stubbed "$S/clean.sh" --apply go-mod-cache >/dev/null 2>&1
  check "M5 the default folder is cleaned by the tool, run from /" grep -q 'go clean -modcache (cwd /)' "$WORK/stub-calls"

  fill "$HOME/Library/pnpm/store/v10/x"
  printf '%s\n' "$HOME/Library/pnpm/store/v10" >"$WORK/stub-dir"
  : >"$WORK/stub-calls"
  out="$(stubbed "$S/clean.sh" pnpm-store 2>&1)"
  check "N2 pnpm's default store with a version folder is accepted" contains "$out" "pnpm store prune in ~/Library/pnpm/store/v10"
  stubbed "$S/clean.sh" --apply pnpm-store >/dev/null 2>&1
  check "M5 the default store is pruned by the tool, run from /" grep -q 'pnpm store prune (cwd /)' "$WORK/stub-calls"

  fill "$HOME/.pnpm-store/v3/x"
  printf '%s\n' "$HOME/.pnpm-store/v3" >"$WORK/stub-dir"
  printf '~/.pnpm-store\n' >"$KEEP"
  : >"$WORK/stub-calls"
  out="$(stubbed apply "$S/clean.sh" pnpm-store 2>&1)"
  check "M5 a kept folder stops the tool" contains "$out" "kept by your keep list"
  check_not "M5 the tool was not told to delete a kept folder" grep -q 'pnpm store prune' "$WORK/stub-calls"
  rm -f "$KEEP"

  printf '%s\n%s\n' "$HOME/go/pkg/mod" "$OUTSIDE/gomod" >"$WORK/stub-dir"
  : >"$WORK/stub-calls"
  check "M5 an answer of more than one line is refused" exits 1 stubbed apply "$S/clean.sh" go-mod-cache
  check_not "M5 and nothing is deleted" grep -q 'go clean' "$WORK/stub-calls"

  # A default folder that is a symlink has the right name and is still not cleaned.
  mv "$HOME/go/pkg/mod" "$OUTSIDE/gomod-real"
  ln -s "$OUTSIDE/gomod-real" "$HOME/go/pkg/mod"
  printf '%s\n' "$HOME/go/pkg/mod" >"$WORK/stub-dir"
  : >"$WORK/stub-calls"
  out="$(stubbed apply "$S/clean.sh" go-mod-cache 2>&1)"
  check "M5 go's default folder as a symlink is refused" contains "$out" "~/go/pkg/mod is a symlink"
  check "M5 and the run exits 1" exits 1 stubbed apply "$S/clean.sh" go-mod-cache
  check "M5 go was asked where its folder is" grep -q 'go env GOMODCACHE' "$WORK/stub-calls"
  check_not "M5 go was not told to delete through the symlink" grep -q 'go clean' "$WORK/stub-calls"
  check "M5 what the symlink points at is intact" test -f "$OUTSIDE/gomod-real/x"
  rm -f "$HOME/go/pkg/mod"
  mv "$OUTSIDE/gomod-real" "$HOME/go/pkg/mod"
else
  skipped "M5/N2 the stand-in go and pnpm are not what PATH finds; not tested"
fi

# ---- M6: preview records ---------------------------------------------------------
fill "$HOME/Library/Caches/pip/wheel.whl"
clear_previews
"$S/clean.sh" pip-cache >/dev/null 2>&1
"$S/trash.sh" "$HOME/code/live-app/package.json" >/dev/null 2>&1
crec="$(ls "$PREV"/clean-* 2>/dev/null | head -n 1)"
trec="$(ls "$PREV"/trash-* 2>/dev/null | head -n 1)"
check "M6 each script leaves its own kind of record" test -f "$crec" -a -f "$trec"
cp "$trec" "$crec"
check "M6 a trash record under a clean name is refused" exits 4 "$S/clean.sh" --apply pip-cache
check "M6 nothing was deleted on a trash record" test -f "$HOME/Library/Caches/pip/wheel.whl"
# Only a record with the wrong content is tried here. A record written with the
# right name and content is accepted, by design: the check shows that the list
# was printed first, not who printed it. Approval lives outside the scripts.
"$S/clean.sh" pip-cache >/dev/null 2>&1
printf 'pip-cache' >"$crec"
check "M6 a record with the wrong content is refused" exits 4 "$S/clean.sh" --apply pip-cache
check "M6 nothing was deleted on a record with the wrong content" test -f "$HOME/Library/Caches/pip/wheel.whl"
check_not "M6 a refused record is used up all the same" test -e "$crec"

clear_previews
"$S/clean.sh" pip-cache >/dev/null 2>&1
"$S/clean.sh" --apply pip-cache >/dev/null 2>&1 &
p1=$!
"$S/clean.sh" --apply pip-cache >/dev/null 2>&1 &
p2=$!
r1=0
r2=0
wait "$p1" || r1=$?
wait "$p2" || r2=$?
check "M6 of two applies started together, one runs and one is refused" test "$((r1 + r2))" -eq 4
check_not "M6 no record or leftover stays behind" test -n "$(ls -A "$PREV" 2>/dev/null)"

# ---- L1: a list with a wrong name deletes nothing ---------------------------------
fill "$HOME/Library/Caches/pip/wheel.whl"
check "L1 one unknown target stops the whole apply" exits 1 apply "$S/clean.sh" pip-cache no-such-target
check "L1 the valid target was not cleaned" test -f "$HOME/Library/Caches/pip/wheel.whl"
check "L1 one invalid cache name stops the whole apply" exits 1 apply "$S/clean.sh" pip-cache "cache:com.apple.Safari"
check "L1 the valid target was still not cleaned" test -f "$HOME/Library/Caches/pip/wheel.whl"
out="$("$S/clean.sh" pip-cache no-such-target 2>&1)"
check "L1 the dry run still reports the valid target" contains "$out" "would clean"
out="$("$S/clean.sh" --apply ios-backups 2>&1)"
check "L1 an apply that removes nothing says so" contains "$out" "Nothing was removed."
check_not "L1 and does not say Done" contains "$out" "Done. Removed"
check "L1 skipped targets are counted" contains "$out" "1 target(s) skipped."
out="$(apply "$S/trash.sh" "$HOME/Documents" 2>&1)"
check "L1 a trash run that moves nothing says so" contains "$out" "Nothing was moved."

# ---- L2: the log stops taking lines part-way through -------------------------------
# A stand-in for date, first on PATH, makes the log read-only the first time a
# log line is being put together: after the script's opening check, before the
# first deletion.
mkdir -p "$WORK/stub-date"
cat >"$WORK/stub-date/date" <<STUBEOF
#!/bin/bash
chmod 400 "$LOG"
: >"$WORK/date-stand-in-ran"
exec /bin/date "\$@"
STUBEOF
chmod +x "$WORK/stub-date/date"
log_cut() {
  (
    PATH="$WORK/stub-date:/usr/bin:/bin:/usr/sbin:/sbin"
    export PATH
    "$@"
  )
}
echo x >"$HOME/code/l2.txt"
clear_previews
"$S/clean.sh" pip-cache >/dev/null 2>&1
"$S/trash.sh" "$HOME/code/l2.txt" >/dev/null 2>&1
check "L2 clean stops with status 3 when a log line cannot be written" exits 3 log_cut "$S/clean.sh" --apply pip-cache
check "L2 nothing was deleted unlogged" test -f "$HOME/Library/Caches/pip/wheel.whl"
chmod 600 "$LOG"
check "L2 trash stops with status 3 as well" exits 3 log_cut "$S/trash.sh" --apply "$HOME/code/l2.txt"
check "L2 nothing was moved unlogged" test -f "$HOME/code/l2.txt"
chmod 600 "$LOG"
"$S/clean.sh" pip-cache >/dev/null 2>&1
check "L2 it says which log" fails_with "operations.log can no longer be written" log_cut "$S/clean.sh" --apply pip-cache
chmod 600 "$LOG"
check "L2 the wheel is still there after all three" test -f "$HOME/Library/Caches/pip/wheel.whl"
check "L2 the stand-in for date did run" test -e "$WORK/date-stand-in-ran"

# ---- L3: a folder of repositories ---------------------------------------------------
mkdir -p "$HOME/code/repos/a/b/.git"
fill "$HOME/code/repos/a/b/src.c"
out="$(apply "$S/trash.sh" "$HOME/code/repos" 2>&1)"
check "L3 a folder holding a repository three levels down is refused" test -f "$HOME/code/repos/a/b/src.c"
check "L3 the reason names the repository" contains "$out" "code/repos/a/b"
check "L3 a .git folder itself is refused" exits 1 apply "$S/trash.sh" "$HOME/code/repos/a/b/.git"
check "L3 the .git folder is intact" test -d "$HOME/code/repos/a/b/.git"

# ---- L4: control characters never reach the terminal ---------------------------------
out="$("$S/trash.sh" "$HOME/code/missing${ESC}[31mred" 2>&1)"
check_not "L4 trash: a missing name is printed without escapes" contains "$out" "$ESC"
check "L4 trash: a missing name is printed without escapes (and something was printed)" test -n "$out"
check "L4 trash: the name is still shown" contains "$out" "missing?[31mred"
echo x >"$HOME/code/esc${ESC}[31mred"
out="$(apply "$S/trash.sh" "$HOME/code/esc${ESC}[31mred" 2>&1)"
check_not "L4 trash: an existing name is printed without escapes" contains "$out" "$ESC"
check "L4 trash: an existing name is printed without escapes (and something was printed)" test -n "$out"
check "L4 trash: a name with control characters is refused" test -e "$HOME/code/esc${ESC}[31mred"
out="$("$S/clean.sh" "bad${ESC}[31mid" "cache:x${ESC}y" 2>&1)"
check_not "L4 clean: target names are printed without escapes" contains "$out" "$ESC"
check "L4 clean: target names are printed without escapes (and something was printed)" test -n "$out"
out="$("$S/suggest.sh" "--bad${ESC}[31mopt" 2>&1)"
check_not "L4 error messages are printed without escapes" contains "$out" "$ESC"
check "L4 error messages are printed without escapes (and something was printed)" test -n "$out"
dd if=/dev/zero of="$HOME/code/big${ESC}[31mfile.bin" bs=1048576 count=6 2>/dev/null
out="$("$S/suggest.sh" --min-size 5 --dup-min-size 2 2>&1)"
check_not "L4 suggest: nothing with an escape in its name is printed" contains "$out" "$ESC"
check "L4 suggest: nothing with an escape in its name is printed (and something was printed)" test -n "$out"
check "L4 suggest still lists ordinary files" contains "$out" "code/big-build-output.bin"

# ---- L5: the Trash must be a real folder of this user -----------------------------------
echo x >"$HOME/code/l5.txt"
mv "$HOME/.Trash" "$WORK/trash-elsewhere"
ln -s "$WORK/trash-elsewhere" "$HOME/.Trash"
check "L5 nothing is moved when ~/.Trash is a symlink" exits 1 apply "$S/trash.sh" "$HOME/code/l5.txt"
check "L5 the item stayed where it was" test -f "$HOME/code/l5.txt"
check_not "L5 and did not land where the symlink points" test -e "$WORK/trash-elsewhere/l5.txt"
check "L5 it says why" fails_with ".Trash is a symlink" "$S/trash.sh" --apply "$HOME/code/l5.txt"
rm -f "$HOME/.Trash"
: >"$HOME/.Trash"
check "L5 nothing is moved when ~/.Trash is a file" exits 1 apply "$S/trash.sh" "$HOME/code/l5.txt"
check "L5 the item still stayed" test -f "$HOME/code/l5.txt"
rm -f "$HOME/.Trash"
mv "$WORK/trash-elsewhere" "$HOME/.Trash"
check "L5 a real Trash folder works again" exits 0 apply "$S/trash.sh" "$HOME/code/l5.txt"

# ===========================================================================
# Regression tests for the second review (N1-N10, state folder, exact cache names)
# ===========================================================================
clear_previews

# ---- N3: the keep list also matches by what a path is on disk -------------------
if [ "$CASE_INSENSITIVE" -eq 1 ]; then
  fill "$HOME/code/work/secret"
  fill "$HOME/code/caf${E_NFC}/secret"
  printf '~/code/work\n~/code/caf%s\n' "$E_NFC" >"$KEEP"
  for alt in "wor${KELVIN}" "caf${E_NFD}" "caf${E_UPPER}"; do
    if [ -e "$HOME/code/$alt/secret" ]; then
      out="$(apply "$S/trash.sh" "$HOME/code/$alt/secret" 2>&1)"
      check "N3 a kept path under the spelling $alt is refused" contains "$out" "protected by your keep list"
      out="$(
        export LC_ALL=C
        apply "$S/trash.sh" "$HOME/code/$alt" 2>&1
      )"
      check "N3 and so is the folder, with LC_ALL=C" contains "$out" "protected by your keep list"
    else
      skipped "N3 this volume does not open $alt as the kept folder"
    fi
  done
  check "N3 the kept files are intact" test -f "$HOME/code/work/secret" -a -f "$HOME/code/caf${E_NFC}/secret"
  fill "$HOME/Library/Caches/caf${E_NFC}.app/data.bin"
  printf 'cache:caf%s.app\n' "$E_NFD" >"$KEEP"
  out="$(apply "$S/clean.sh" "cache:caf${E_NFC}.app" 2>&1)"
  check "N3 a kept cache name matches in another Unicode form" contains "$out" "kept by your keep list"
  check "N3 that cache is intact" test -f "$HOME/Library/Caches/caf${E_NFC}.app/data.bin"
  rm -f "$KEEP"
else
  skipped "N3 needs a case-insensitive volume"
fi

# ---- N1: --root is judged by what the folder is, not how it is spelled ----------
fill "$HOME/Desktop/private.bin"
ln -s Library "$HOME/lib-link"
check "N1 --root through a symlink into ~/Library is refused" fails_with "Library" "$S/suggest.sh" --root "$HOME/lib-link/Caches"
out="$(apply "$S/trash.sh" "$HOME/lib-link" 2>&1)"
check "N1 trash refuses another name for ~/Library" contains "$out" "inside ~/Library"
check "N1 that name is still there" test -L "$HOME/lib-link"
if [ "$CASE_INSENSITIVE" -eq 1 ] && [ -d "$HOME/Des${KELVIN}top" ]; then
  check "N1 --root ~/Desktop under a folded spelling is refused, with LC_ALL=C" \
    fails_with "personal folder" env LC_ALL=C "$S/suggest.sh" --root "$HOME/Des${KELVIN}top" --min-size 1
  out="$(LC_ALL=C "$S/suggest.sh" --root "$HOME/Des${KELVIN}top" --min-size 1 2>&1)"
  check_not "N1 nothing from Desktop is listed" contains "$out" "private.bin"
  check "N1 the same root works with --personal" env LC_ALL=C "$S/suggest.sh" --personal --root "$HOME/Des${KELVIN}top" --min-size 5
else
  skipped "N1 needs a volume that opens the folded spelling of Desktop"
fi

# ---- N4: keep list paths with a trailing comment, and paths that do not exist ----
printf '~/code/live-app # note\n' >"$KEEP"
check "N4 a path followed by a comment stops clean.sh" fails_with "keep list" "$S/clean.sh" npm-cache
printf '~/code/live-app\t# note\n' >"$KEEP"
check "N4 also when a tab comes before the #" fails_with "line 1" "$S/clean.sh" npm-cache
printf '# kept\n~/code/no-such-folder\n~/code/live-app\n' >"$KEEP"
err="$("$S/clean.sh" npm-cache 2>&1 >/dev/null)"
check "N4 a path that does not exist gets a warning" contains "$err" "line 2: ~/code/no-such-folder does not exist, so it protects nothing yet"
check "N4 a path that exists gets none" test "$(printf '%s\n' "$err" | grep -c 'does not exist')" -eq 1
check "N4 and the run carries on" exits 0 "$S/clean.sh" npm-cache
rm -f "$KEEP"

# ---- N10: a home folder whose name would be read as a pattern --------------------
mkdir -p "$WORK/h[a]y/.Trash"
for script in scan.sh suggest.sh; do
  check "N10 $script refuses a HOME with [ ] in it" fails_with "HOME contains" env HOME="$WORK/h[a]y" "$S/$script"
done
check "N10 clean.sh refuses it too" fails_with "HOME contains" env HOME="$WORK/h[a]y" "$S/clean.sh" npm-cache
check "N10 trash.sh refuses it too" fails_with "HOME contains" env HOME="$WORK/h[a]y" "$S/trash.sh" "$WORK/h[a]y/x"

# ---- N6: a repository at any depth, under any case of .git ------------------------
mkdir -p "$HOME/code/deep/1/2/3/4/5/.git"
fill "$HOME/code/deep/1/2/3/4/5/f.c"
out="$(apply "$S/trash.sh" "$HOME/code/deep" 2>&1)"
check "N6 a repository five levels down is found" contains "$out" "code/deep/1/2/3/4/5"
check "N6 the folder around it is intact" test -f "$HOME/code/deep/1/2/3/4/5/f.c"
mkdir -p "$HOME/code/nm/node_modules/pkg/.git"
fill "$HOME/code/nm/node_modules/pkg/index.js"
check "N6 a node_modules folder is not searched and can still be trashed" exits 0 apply "$S/trash.sh" "$HOME/code/nm/node_modules"
if [ "$CASE_INSENSITIVE" -eq 1 ]; then
  mkdir -p "$HOME/code/upper/r/.GIT"
  fill "$HOME/code/upper/r/f.c"
  check "N6 a repository whose folder is spelled .GIT is found" exits 1 apply "$S/trash.sh" "$HOME/code/upper"
  check "N6 it is intact" test -f "$HOME/code/upper/r/f.c"
else
  skipped "N6 the .GIT test needs a case-insensitive volume"
fi

# ---- N7: an apply that only skipped is not a success -------------------------------
check "N7 an apply whose only target is skipped by a guard exits 5" exits 5 apply "$S/clean.sh" yarn-cache
check "N7 the symlinked folder was not followed" test -f "$OUTSIDE/yarn/precious.txt"
fill "$HOME/Library/Caches/pip/wheel.whl"
check "N7 an apply that cleaned something and skipped something exits 0" exits 0 apply "$S/clean.sh" pip-cache yarn-cache
check "N7 a dry run of a skipped target still exits 0" exits 0 "$S/clean.sh" yarn-cache

# ---- N8: text-direction and C1 controls --------------------------------------------
echo x >"$HOME/code/n8${RLO}gpj.exe"
out="$(apply "$S/trash.sh" "$HOME/code/n8${RLO}gpj.exe" 2>&1)"
check "N8 a name with a direction override is refused" contains "$out" "text-direction"
check "N8 it is shown with a ? in its place" contains "$out" "n8?gpj.exe"
check_not "N8 the override itself is not printed" contains "$out" "$RLO"
check "N8 the file is intact" test -e "$HOME/code/n8${RLO}gpj.exe"
out="$("$S/trash.sh" "$HOME/code/gone$(printf '\302\205')x" 2>&1)"
check "N8 a C1 control is shown as ?" contains "$out" "gone?x"
echo x >"$HOME/code/caf${E_NFC}.txt"
out="$("$S/trash.sh" "$HOME/code/caf${E_NFC}.txt" 2>&1)"
check "N8 an accented name is printed as it is" contains "$out" "would trash"
check "N8 with its accent" contains "$out" "caf${E_NFC}.txt"
check "N8 and can be trashed" exits 0 "$S/trash.sh" --apply "$HOME/code/caf${E_NFC}.txt"
check_not "N8 the accented file has left its folder" test -e "$HOME/code/caf${E_NFC}.txt"
check "N8 and is in the Trash under its own name" test -f "$HOME/.Trash/caf${E_NFC}.txt"

# ---- N9: CDPATH cannot send a script to another lib.sh -------------------------------
REL="$(basename "$REPO")/scripts"
mkdir -p "$WORK/decoy/$REL"
printf ': >"%s"\n' "$WORK/decoy-ran" >"$WORK/decoy/$REL/lib.sh"
from_parent() {
  (
    cd "$REPO/.." || exit 9
    CDPATH="$WORK/decoy"
    export CDPATH
    "$@"
  )
}
fill "$HOME/Library/Caches/pip/wheel.whl"
out="$(from_parent "$REL/scan.sh" 2>&1)"
check "N9 scan.sh runs normally with CDPATH set" contains "$out" "Reclaimable:"
out="$(from_parent "$REL/clean.sh" pip-cache 2>&1)"
check "N9 clean.sh runs normally with CDPATH set" contains "$out" "would clean"
out="$(from_parent "$REL/trash.sh" "$HOME/code/live-app/package.json" 2>&1)"
check "N9 trash.sh runs normally with CDPATH set" contains "$out" "would trash"
out="$(from_parent "$REL/suggest.sh" --root "$HOME/code/live-app" 2>&1)"
check "N9 suggest.sh runs normally with CDPATH set" contains "$out" "Nothing was deleted."
check_not "N9 the decoy lib.sh was never loaded" test -e "$WORK/decoy-ran"

# ---- the folders above the state folder must not be symlinks --------------------------
clear_previews
mv "$HOME/.local/state" "$WORK/state-parent"
ln -s "$WORK/state-parent" "$HOME/.local/state"
err="$("$S/clean.sh" pip-cache 2>&1 >/dev/null)"
check "state: a dry run says its preview could not be recorded" contains "$err" "could not be recorded"
check "state: apply exits 3 when ~/.local/state is a symlink" exits 3 "$S/clean.sh" --apply pip-cache
check "state: trash exits 3 as well" exits 3 "$S/trash.sh" --apply "$HOME/code/live-app/package.json"
check "state: nothing was deleted" test -f "$HOME/Library/Caches/pip/wheel.whl"
rm -f "$HOME/.local/state"
mv "$WORK/state-parent" "$HOME/.local/state"
check "state: it works again once the symlink is gone" exits 0 apply "$S/clean.sh" pip-cache

# ---- cache:<name> must be the folder's exact name --------------------------------------
fill "$HOME/Library/Caches/com.example.app/data.bin"
out="$("$S/clean.sh" cache:no.such.app 2>&1)"
check "exact: a cache name with no folder is refused" contains "$out" "no folder with exactly that name"
check "exact: and the run fails" exits 1 "$S/clean.sh" cache:no.such.app
# N11: such a name stops the whole apply, so a valid target next to it is not cleaned.
fill "$HOME/Library/Caches/pip/wheel.whl"
out="$(apply "$S/clean.sh" pip-cache cache:no.such.app 2>&1)"
check "N11 a cache name with no folder stops the whole apply" contains "$out" "nothing was deleted"
check "N11 it exits 1" exits 1 apply "$S/clean.sh" pip-cache cache:no.such.app
check "N11 the valid target next to it was not cleaned" test -f "$HOME/Library/Caches/pip/wheel.whl"
if [ "$CASE_INSENSITIVE" -eq 1 ]; then
  out="$(apply "$S/clean.sh" "cache:COM.EXAMPLE.APP" 2>&1)"
  check "exact: another case of an existing name is refused" contains "$out" "names are matched exactly, including case"
  check "exact: it exits 1" exits 1 apply "$S/clean.sh" "cache:COM.EXAMPLE.APP"
  check "exact: the data is intact" test -f "$HOME/Library/Caches/com.example.app/data.bin"
  out="$(apply "$S/clean.sh" pip-cache "cache:com.Example.App" 2>&1)"
  check "N11 another case of an existing name stops the whole apply" contains "$out" "nothing was deleted"
  check "N11 it exits 1 as well" exits 1 apply "$S/clean.sh" pip-cache "cache:com.Example.App"
  check "N11 the valid target was not cleaned" test -f "$HOME/Library/Caches/pip/wheel.whl"
  check "N11 nor was the cache under its real name" test -f "$HOME/Library/Caches/com.example.app/data.bin"
else
  skipped "the exact-name case tests need a case-insensitive volume"
fi
check "exact: the folder's own name still works" exits 0 apply "$S/clean.sh" pip-cache cache:com.example.app
check_not "exact: and it was cleaned" test -e "$HOME/Library/Caches/com.example.app/data.bin"
check_not "N11 the valid target is cleaned once the list is right" test -e "$HOME/Library/Caches/pip/wheel.whl"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
