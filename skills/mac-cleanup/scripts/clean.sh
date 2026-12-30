#!/bin/bash
unset CDPATH
# mac-cleanup clean: delete allowlisted caches. Dry-run unless --apply is given.
#
# usage: clean.sh [--apply] [--force] (--all-safe | <target>...)
#   <target>     an id printed by scan.sh, or cache:<folder in ~/Library/Caches>,
#                the folder's name exactly as it is on disk, including case
#   --all-safe   every target in the "safe" tier
#   --apply      really delete; refused (exit 4) unless the same list was shown
#                by a dry run in the last 30 minutes, and refused as a whole
#                (exit 1) when the list names an unknown or disallowed target,
#                or a cache:<name> with no folder of exactly that name
#   --force      clean even while the owning app is running
#
# Only targets from the allowlist in lib.sh can be cleaned. Arbitrary paths are
# never accepted, symlinks are never followed, and sudo is never used. Four
# targets run a tool instead of emptying a folder: pnpm store prune,
# go clean -modcache, xcrun simctl delete unavailable and xcrun simctl erase all.
# pnpm and go are only run when the folder they report is their default one
# (~/go/pkg/mod; ~/Library/pnpm/store, ~/.local/share/pnpm/store, ~/.pnpm-store);
# otherwise the target is skipped and the run exits 1, a dry run included.
# Exit 5: an --apply cleaned nothing because every target was skipped.
# Targets named in ~/.config/mac-cleanup/keep are skipped. Every --apply run is
# recorded in ~/.local/state/mac-cleanup/operations.log (exit 3 if it cannot be).
# A dry run writes nothing to that log, but it does create that folder and
# leaves a short-lived record of the list it showed.

set -u
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh" || exit 2

usage() {
  sed -n '3,26p' "$0" | sed 's/^# \{0,1\}//'
}

APPLY=0
FORCE=0
ALL_SAFE=0
TARGETS=""
ARGS="$*"

while [ $# -gt 0 ]; do
  case "$1" in
    --apply) APPLY=1 ;;
    --force) FORCE=1 ;;
    --all-safe) ALL_SAFE=1 ;;
    -h | --help)
      usage
      exit 0
      ;;
    -*) mc_die "unknown option: $1 (try --help)" ;;
    *) TARGETS="${TARGETS}$1
" ;;
  esac
  shift
done

mc_preflight

if [ "$ALL_SAFE" -eq 1 ]; then
  TARGETS="${TARGETS}$(mc_targets | awk -F'|' '$2 == "safe" { print $1 }')
"
fi
if [ -z "$TARGETS" ]; then
  usage >&2
  exit 2
fi
mc_load_keep

TOTAL_KB=0
FAILED=0
CLEANED_N=0
SKIPPED_N=0
SKIPPED_IDS="
"

# A target that expands to many folders (an app with several cache folders) is
# reported as one summary line: clean_dir adds to these instead of printing.
AGG=0
AGG_KB=0
AGG_N=0
AGG_KEPT=0

if [ "$APPLY" -eq 1 ]; then VERB="cleaned"; else VERB="would clean"; fi

report() { # <verb> <kb> <id> <detail> [nolog]
  printf '%-12s %8s  %-22s %s\n' "$1" "$(mc_human "$2")" "$(mc_printable "$3")" "$(mc_printable "$4")"
  CLEANED_N=$((CLEANED_N + 1))
  [ -n "${5:-}" ] || mc_log "$1" "$(mc_human "$2")" "$3: $4"
}

skip() { # <id> <reason>
  printf '%-12s %8s  %-22s %s\n' "skipped" "-" "$(mc_printable "$1")" "$(mc_printable "$2")"
  mc_log "skipped" "-" "$1: $2"
  case "$SKIPPED_IDS" in
    *"
$1
"*) ;;
    *)
      SKIPPED_IDS="${SKIPPED_IDS}$1
"
      SKIPPED_N=$((SKIPPED_N + 1))
      ;;
  esac
}

# stop_if_unlogged: called right before every deletion. Once a line could not be
# written to the log, nothing more is removed.
stop_if_unlogged() {
  [ "$APPLY" -eq 1 ] || return 0
  mc_log_ok && return 0
  echo "error: the log at $MC_LOG_FILE can no longer be written; stopping here." >&2
  echo "Removed before this point: about $(mc_human "$TOTAL_KB"), as listed above. Nothing else was touched." >&2
  exit 3
}

# cmd_dir_ok <id> <tool> <0|1> <folder the tool reported> <default folder>...
# -> 0 when the tool may run. The folder comes from the tool's own settings, and
# an environment variable can point those anywhere (GOMODCACHE=~/Library/Mail).
# So it must be one of the tool's default folders, by spelling and on disk; with
# 1, one v<digits> folder below a default is accepted too. After that it gets the
# same checks as a folder from the table: real, owned, not kept.
cmd_dir_ok() {
  local id="$1" tool="$2" versioned="$3" dir="$4" base rest top known=0
  shift 4
  case "$dir" in
    "" | *[[:cntrl:]]*)
      skip "$id" "could not find out which folder the tool would clean"
      FAILED=1
      return 1
      ;;
  esac
  for base in "$@"; do
    top="$dir"
    if [ "$versioned" -eq 1 ]; then
      rest="${dir#"$base"/v}"
      case "$rest" in
        "$dir" | "" | *[!0-9]*) ;;
        *) top="$base" ;;
      esac
    fi
    if [ "$top" = "$base" ]; then
      known=1
      break
    fi
  done
  if [ "$known" -eq 1 ] && [ ! -e "$dir" ] && [ ! -L "$dir" ]; then
    return 1
  fi
  if [ "$top" = "$dir" ]; then rest="$dir"; else rest="${dir%/*}"; fi
  if [ "$known" -eq 0 ] || ! [ "$rest" -ef "$base" ]; then
    skip "$id" "its $tool folder is in a non-default place ($(mc_tilde "$dir")); clean it with the tool yourself"
    FAILED=1
    return 1
  fi
  if ! mc_guard_dir "$dir"; then
    skip "$id" "$(mc_tilde "$dir") $MC_GUARD_REASON"
    FAILED=1
    return 1
  fi
  if mc_keep_covers "$dir"; then
    skip "$id" "$(mc_tilde "$dir") is kept by your keep list"
    return 1
  fi
  return 0
}

# clean_dir <id> <abs dir>: empty one directory after re-checking it.
clean_dir() {
  local id="$1" abs="$2" kb after kept=0
  if [ ! -e "$abs" ] && [ ! -L "$abs" ]; then
    return 0
  fi
  if ! mc_guard_dir "$abs"; then
    skip "$id" "$(mc_tilde "$abs") $MC_GUARD_REASON"
    return 0
  fi
  if ! ls "$abs" >/dev/null 2>&1; then
    skip "$id" "$(mc_tilde "$abs") is not readable (needs Full Disk Access)"
    return 0
  fi
  if [ -z "$(ls -A "$abs" 2>/dev/null)" ]; then
    return 0
  fi
  kb="$(mc_du_kb "$abs")"
  if [ "$APPLY" -eq 1 ]; then
    stop_if_unlogged
    mc_empty_dir "$abs"
    after="$(mc_du_kb "$abs")"
    kb=$((kb - after))
    [ "$kb" -ge 0 ] || kb=0
    if [ -n "$(ls -A "$abs" 2>/dev/null)" ]; then
      kept=1
    fi
  fi
  TOTAL_KB=$((TOTAL_KB + kb))
  if [ "$AGG" -eq 1 ]; then
    AGG_KB=$((AGG_KB + kb))
    AGG_N=$((AGG_N + 1))
    AGG_KEPT=$((AGG_KEPT + kept))
    mc_log "$VERB" "$(mc_human "$kb")" "$id: $(mc_tilde "$abs")"
  elif [ "$kept" -eq 1 ]; then
    report "$VERB" "$kb" "$id" "$(mc_tilde "$abs") (some items are in use or protected and were kept)"
  else
    report "$VERB" "$kb" "$id" "$(mc_tilde "$abs")"
  fi
}

# ---- handlers for type "cmd" ----------------------------------------------

mc_clean_sim_unavailable() {
  local note
  if ! mc_have_simctl; then
    skip "sim-unavailable" "Xcode simulator tools are not installed"
    return 0
  fi
  note="$(mc_note_sim_unavailable)"
  if [ -z "$note" ]; then
    return 0
  fi
  cmd_dir_ok "sim-unavailable" "simctl" 0 "$HOME_REAL/Library/Developer/CoreSimulator/Devices" \
    "$HOME_REAL/Library/Developer/CoreSimulator/Devices" || return 0
  if [ "$APPLY" -eq 1 ]; then
    stop_if_unlogged
    if mc_tool xcrun simctl delete unavailable; then
      report "$VERB" 0 "sim-unavailable" "$note removed"
    else
      skip "sim-unavailable" "xcrun simctl delete unavailable failed"
    fi
  else
    report "$VERB" 0 "sim-unavailable" "$note (xcrun simctl delete unavailable)"
  fi
}

mc_clean_pnpm_store() {
  local store before after kb
  if ! command -v pnpm >/dev/null 2>&1; then
    skip "pnpm-store" "pnpm is not installed"
    return 0
  fi
  # Ask pnpm where its store is: an environment variable or .npmrc can move it.
  store="$(mc_tool pnpm store path 2>/dev/null)"
  cmd_dir_ok "pnpm-store" "pnpm" 1 "$store" "$HOME_REAL/Library/pnpm/store" \
    "$HOME_REAL/.local/share/pnpm/store" "$HOME_REAL/.pnpm-store" || return 0
  before="$(mc_du_kb "$store")"
  if [ "$APPLY" -eq 1 ]; then
    stop_if_unlogged
    if mc_tool pnpm store prune >/dev/null 2>&1; then
      after="$(mc_du_kb "$store")"
      kb=$((before - after))
      [ "$kb" -ge 0 ] || kb=0
      report "$VERB" "$kb" "pnpm-store" "pnpm store prune in $(mc_tilde "$store")"
      TOTAL_KB=$((TOTAL_KB + kb))
    else
      skip "pnpm-store" "pnpm store prune failed"
    fi
  else
    printf '%-12s %8s  %-22s %s\n' "$VERB" "?" "pnpm-store" \
      "pnpm store prune in $(mc_tilde "$store") (store is $(mc_human "$before"); only unreferenced packages go)"
  fi
}

mc_clean_go_mod_cache() {
  local dir before after kb
  if ! command -v go >/dev/null 2>&1; then
    skip "go-mod-cache" "go is not installed"
    return 0
  fi
  dir="$(mc_tool go env GOMODCACHE 2>/dev/null)"
  cmd_dir_ok "go-mod-cache" "go" 0 "$dir" "$HOME_REAL/go/pkg/mod" || return 0
  before="$(mc_du_kb "$dir")"
  [ "$before" -gt 0 ] || return 0
  if [ "$APPLY" -eq 1 ]; then
    stop_if_unlogged
    # Module files are read-only on disk, so go has to remove them itself.
    if mc_tool go clean -modcache >/dev/null 2>&1; then
      after="$(mc_du_kb "$dir")"
      kb=$((before - after))
      [ "$kb" -ge 0 ] || kb=0
      report "$VERB" "$kb" "go-mod-cache" "go clean -modcache in $(mc_tilde "$dir")"
      TOTAL_KB=$((TOTAL_KB + kb))
    else
      skip "go-mod-cache" "go clean -modcache failed"
    fi
  else
    report "$VERB" "$before" "go-mod-cache" "go clean -modcache in $(mc_tilde "$dir")"
    TOTAL_KB=$((TOTAL_KB + before))
  fi
}

mc_clean_old_logs() {
  local d="$HOME_REAL/Library/Logs" kb
  [ -e "$d" ] || return 0
  if ! mc_guard_dir "$d"; then
    skip "old-logs" "$(mc_tilde "$d") $MC_GUARD_REASON"
    return 0
  fi
  kb="$(mc_size_old_logs)"
  [ "$kb" -gt 0 ] || return 0
  if [ "$APPLY" -eq 1 ]; then
    stop_if_unlogged
    find "$d" -type f -mtime +7 -delete 2>/dev/null
  fi
  report "$VERB" "$kb" "old-logs" "$(mc_tilde "$d") (files older than 7 days)"
  TOTAL_KB=$((TOTAL_KB + kb))
}

mc_clean_sim_data() {
  local d="$HOME_REAL/Library/Developer/CoreSimulator/Devices" before after kb
  if ! mc_have_simctl; then
    skip "sim-data" "Xcode simulator tools are not installed"
    return 0
  fi
  cmd_dir_ok "sim-data" "simctl" 0 "$d" "$d" || return 0
  before="$(mc_du_kb "$d")"
  if [ "$APPLY" -eq 1 ]; then
    stop_if_unlogged
    mc_tool xcrun simctl shutdown all >/dev/null 2>&1
    if mc_tool xcrun simctl erase all; then
      after="$(mc_du_kb "$d")"
      kb=$((before - after))
      [ "$kb" -ge 0 ] || kb=0
      report "$VERB" "$kb" "sim-data" "xcrun simctl erase all"
      TOTAL_KB=$((TOTAL_KB + kb))
    else
      skip "sim-data" "xcrun simctl erase all failed"
    fi
  else
    printf '%-12s %8s  %-22s %s\n' "$VERB" "?" "sim-data" \
      "xcrun simctl erase all (devices use $(mc_human "$before"); simulators stay, their apps and data go)"
  fi
}

# ---- dispatch --------------------------------------------------------------

clean_app_cache() { # <folder name in ~/Library/Caches>
  local name="$1" abs
  if ! mc_valid_cache_name "$name"; then
    skip "cache:$name" "not an allowed cache name (one folder name; Apple's com.apple.* caches are off limits)"
    FAILED=1
    return 0
  fi
  abs="$HOME_REAL/Library/Caches/$name"
  if ! mc_cache_on_disk "$name" || [ ! -d "$abs" ]; then
    skip "cache:$name" "no folder with exactly that name in ~/Library/Caches (names are matched exactly, including case)"
    FAILED=1
    BAD=1
    return 0
  fi
  if [ "$FORCE" -eq 0 ] && mc_app_running "$name"; then
    skip "cache:$name" "the app is running; quit it first (or pass --force)"
    return 0
  fi
  clean_dir "cache:$name" "$abs"
}

clean_one() { # <target id>
  local id="$1" line tid tier type paths busy desc abs fn expanded detail
  case "$id" in
    cache:*)
      clean_app_cache "${id#cache:}"
      return 0
      ;;
  esac
  line="$(mc_target_line "$id")"
  if [ -z "$line" ]; then
    skip "$id" "unknown target (run scan.sh to list targets)"
    FAILED=1
    return 0
  fi
  IFS='|' read -r tid tier type paths busy desc <<EOF
$line
EOF
  : "$tid" "$tier" "$desc"
  if [ "$type" = "info" ]; then
    skip "$id" "manual-only target; see references/targets.md"
    return 0
  fi
  if [ "$FORCE" -eq 0 ] && mc_busy "$busy"; then
    skip "$id" "$(mc_busy_name "$busy") is running; quit it first (or pass --force)"
    return 0
  fi
  if [ "$type" = "cmd" ]; then
    fn="$(mc_fn "$id")"
    "mc_clean_$fn"
    return 0
  fi
  expanded="$(mc_expand_paths "$paths")"
  AGG=0
  AGG_KB=0
  AGG_N=0
  AGG_KEPT=0
  if [ "$(printf '%s\n' "$expanded" | wc -l)" -gt 3 ]; then
    AGG=1
  fi
  while IFS= read -r abs; do
    [ -n "$abs" ] || continue
    # A folder that is not named in the table was found inside an app's data
    # folder. Only one with a known cache name may be emptied.
    case ";$paths;" in
      *";${abs#"$HOME_REAL"/};"*) ;;
      *)
        if ! mc_is_cache_name "${abs##*/}"; then
          skip "$id" "$(mc_tilde "$abs") is not a cache folder"
          FAILED=1
          continue
        fi
        ;;
    esac
    clean_dir "$id" "$abs"
  done <<EOF
$expanded
EOF
  if [ "$AGG" -eq 1 ] && [ "$AGG_N" -gt 0 ]; then
    detail="$AGG_N cache folders"
    if [ "$AGG_KEPT" -gt 0 ]; then
      detail="$detail (some items are in use or protected and were kept)"
    fi
    report "$VERB" "$AGG_KB" "$id" "$detail" nolog
  fi
  AGG=0
}

free_kb() {
  df -k "$HOME_REAL" | awk 'NR == 2 { print $4 }'
}

BEFORE_FREE="$(free_kb)"

if [ "$APPLY" -eq 1 ]; then
  if ! mc_log_ready; then
    echo "error: cannot write the log at $MC_LOG_FILE; refusing to delete anything unlogged" >&2
    exit 3
  fi
  mc_log "apply" "-" "clean.sh $ARGS"
fi

# Sort the request before anything runs: what is unknown or on the keep list is
# reported and dropped here, and only the rest (OK_TARGETS) can be cleaned.
OK_TARGETS=""
BAD=0
SEEN="
"
while IFS= read -r t; do
  [ -n "$t" ] || continue
  case "$SEEN" in
    *"
$t
"*) continue ;;
  esac
  SEEN="${SEEN}${t}
"
  case "$t" in
    cache:*)
      if ! mc_valid_cache_name "${t#cache:}"; then
        skip "$t" "not an allowed cache name (one folder name; Apple's com.apple.* caches are off limits)"
        FAILED=1
        BAD=1
        continue
      fi
      if ! mc_cache_on_disk "${t#cache:}"; then
        skip "$t" "no folder with exactly that name in ~/Library/Caches (names are matched exactly, including case)"
        FAILED=1
        BAD=1
        continue
      fi
      t_paths="Library/Caches/${t#cache:}"
      ;;
    *)
      t_line="$(mc_target_line "$t")"
      if [ -z "$t_line" ]; then
        skip "$t" "unknown target (run scan.sh to list targets)"
        FAILED=1
        BAD=1
        continue
      fi
      if [ "$(printf '%s' "$t_line" | cut -d'|' -f3)" = "info" ]; then
        skip "$t" "manual-only target; see references/targets.md"
        continue
      fi
      t_paths="$(printf '%s' "$t_line" | cut -d'|' -f4)"
      ;;
  esac
  if mc_target_kept "$t" "$t_paths"; then
    skip "$t" "kept by your keep list"
    continue
  fi
  OK_TARGETS="${OK_TARGETS}${t}
"
done <<EOF
$TARGETS
EOF

# The request a dry run records and --apply must match: the cleanable ids, sorted.
REQUEST="$(printf '%s' "$OK_TARGETS" | LC_ALL=C sort -u)"
if [ "$FORCE" -eq 1 ]; then
  REQUEST="$REQUEST
--force"
fi

# A list with a target that does not exist is a list nobody checked: delete nothing.
if [ "$APPLY" -eq 1 ] && [ "$BAD" -eq 1 ]; then
  echo "error: nothing was deleted: the list names a target that is unknown or not allowed (see above)." >&2
  echo "Correct the list, run it without --apply, and show the user the new result." >&2
  mc_log "refused" "-" "clean.sh: the list names an unknown or disallowed target; nothing was deleted"
  exit 1
fi

if [ "$APPLY" -eq 1 ] && [ -n "$OK_TARGETS" ] && ! mc_preview_use clean "$REQUEST"; then
  echo "error: --apply refused: $MC_PREVIEW_WHY." >&2
  echo "Run the same command without --apply, show the user the result, and add --apply only after they agree to that list." >&2
  mc_log "refused" "-" "clean.sh: $MC_PREVIEW_WHY"
  exit 4
fi

while IFS= read -r t; do
  [ -n "$t" ] || continue
  clean_one "$t"
done <<EOF
$OK_TARGETS
EOF

echo
if [ "$APPLY" -eq 1 ]; then
  if [ "$CLEANED_N" -eq 0 ]; then
    echo "Nothing was removed."
  else
    AFTER_FREE="$(free_kb)"
    echo "Done. Removed about $(mc_human "$TOTAL_KB"). Free space: $(mc_human "$BEFORE_FREE") -> $(mc_human "$AFTER_FREE")"
    echo "(macOS can take a moment to report freed space, and local snapshots may hold it briefly.)"
  fi
  echo "$SKIPPED_N target(s) skipped."
  echo "Log: $MC_LOG_FILE"
else
  echo "Dry run: nothing was deleted. Estimated space to reclaim: $(mc_human "$TOTAL_KB")"
  echo "$SKIPPED_N target(s) skipped."
  if [ -z "$OK_TARGETS" ]; then
    echo "Nothing in this list can be cleaned."
  elif mc_preview_save clean "$REQUEST"; then
    echo "Run again with --apply to delete."
    echo "This preview is valid for 30 minutes, for exactly this list."
  else
    echo "note: this preview could not be recorded in $MC_STATE_DIR, so --apply will refuse." >&2
  fi
fi

# An apply that cleaned nothing because everything was skipped is not a success.
if [ "$APPLY" -eq 1 ] && [ "$FAILED" -eq 0 ] && [ "$CLEANED_N" -eq 0 ] && [ "$SKIPPED_N" -gt 0 ]; then
  exit 5
fi
exit "$FAILED"
