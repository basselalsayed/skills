#!/bin/bash
unset CDPATH
# mac-cleanup trash: move files or folders to the Trash (recoverable). Dry-run unless --apply.
#
# usage: trash.sh [--apply] [--bulk] [--no-finder] <path>...
#   --apply       really move the items; refused (exit 4) unless the same paths
#                 were shown by a dry run in the last 30 minutes
#   --bulk        allow --apply to move more than 25 items or more than 5 GB at once
#   --no-finder   skip Finder and move straight into ~/.Trash (no "Put Back" in Finder)
#
# Nothing is deleted: space is only freed once the user empties the Trash.
# Refuses anything outside the home directory, inside ~/Library or a dot-folder,
# every top-level folder of the home directory, any folder with a git checkout
# anywhere in it (node_modules folders are not searched), and anything the keep list
# (~/.config/mac-cleanup/keep) protects. Names are compared without regard to
# case. Every --apply run is recorded in ~/.local/state/mac-cleanup/operations.log
# (exit 3 if it cannot be). A dry run writes nothing to that log, but it does
# create that folder and leaves a short-lived record of the list it showed.

set -u
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh" || exit 2

APPLY=0
BULK=0
MAX_ITEMS=25
MAX_KB=$((5 * 1024 * 1024))
ARGS="$*"
USE_FINDER=1
[ -z "${MAC_CLEANUP_NO_FINDER:-}" ] || USE_FINDER=0
ITEMS=()

while [ $# -gt 0 ]; do
  case "$1" in
    --apply) APPLY=1 ;;
    --bulk) BULK=1 ;;
    --no-finder) USE_FINDER=0 ;;
    -h | --help)
      sed -n '3,18p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    --)
      shift
      while [ $# -gt 0 ]; do
        ITEMS+=("$1")
        shift
      done
      break
      ;;
    -*) mc_die "unknown option: $1 (try --help)" ;;
    *) ITEMS+=("$1") ;;
  esac
  shift
done

mc_preflight

if [ "${#ITEMS[@]}" -eq 0 ]; then
  sed -n '3,18p' "$0" | sed 's/^# \{0,1\}//' >&2
  exit 2
fi
mc_load_keep

TRASH="$HOME_REAL/.Trash"
TOTAL_KB=0
FAILED=0
MOVED_N=0
REFUSED_N=0

refuse() { # <path> <reason>
  printf '%-12s %8s  %s  (%s)\n' "refused" "-" "$(mc_printable "$1")" "$(mc_printable "$2")"
  mc_log "refused" "-" "$1 ($2)"
  REFUSED_N=$((REFUSED_N + 1))
  FAILED=1
}

# check_item <abs path> -> 0 when the item may be moved to the Trash; else sets WHY
check_item() {
  local abs="$1" rel first hit
  WHY=""
  if [ "$(mc_printable "$abs")" != "$abs" ]; then
    WHY="its name contains control or text-direction characters"
    return 1
  fi
  case "$abs" in
    "$HOME_REAL"/*) ;;
    *)
      WHY="outside the home directory"
      return 1
      ;;
  esac
  rel="${abs#"$HOME_REAL"/}"
  first="${rel%%/*}"
  # Names are compared in lower case: on a Mac's default file system
  # ~/library and ~/Library are the same folder.
  case "$(mc_lower "$first")" in
    library)
      WHY="inside ~/Library; use clean.sh targets for caches"
      return 1
      ;;
    .*)
      WHY="inside a hidden folder of the home directory"
      return 1
      ;;
  esac
  # The same folder under a spelling that only the file system folds.
  if [ "$HOME_REAL/$first" -ef "$HOME_REAL/Library" ]; then
    WHY="inside ~/Library; use clean.sh targets for caches"
    return 1
  fi
  if [ "$rel" = "$first" ]; then
    case "$(mc_lower "$first")" in
      applications | desktop | documents | downloads | movies | music | pictures | public | sites)
        WHY="a standard home folder"
        return 1
        ;;
    esac
    if [ -d "$abs" ] && [ ! -L "$abs" ]; then
      WHY="a top-level folder of the home directory"
      return 1
    fi
  fi
  if [ ! -L "$abs" ]; then
    hit="$(find "$abs" -xdev -type d -name node_modules -prune -o -iname .git -print -quit 2>/dev/null)"
    if [ -n "$hit" ]; then
      WHY="a git checkout, or a folder holding one, at $(mc_tilde "${hit%/*}"); remove a worktree with 'git worktree remove', or delete the repository yourself"
      return 1
    fi
  fi
  if mc_keep_covers "$abs"; then
    WHY="protected by your keep list"
    return 1
  fi
  if [ ! -O "$abs" ] && [ ! -L "$abs" ]; then
    WHY="not owned by the current user"
    return 1
  fi
  # The item's own device, not its folder's: a mounted volume sits in a folder
  # of another device.
  if [ -d "$TRASH" ] && [ ! -L "$TRASH" ] &&
    [ "$(stat -f %d "$abs" 2>/dev/null)" != "$(stat -f %d "$TRASH" 2>/dev/null)" ]; then
    WHY="on a different volume than the Trash"
    return 1
  fi
  return 0
}

finder_trash() { # <abs path>
  osascript - "$1" >/dev/null 2>&1 <<'APPLESCRIPT'
on run argv
  with timeout of 20 seconds
    tell application "Finder" to delete (POSIX file (item 1 of argv) as alias)
  end timeout
end run
APPLESCRIPT
}

direct_trash() { # <abs path>
  local abs="$1" dest
  mkdir -p "$TRASH" 2>/dev/null
  dest="$TRASH/$(basename -- "$abs")"
  if [ -e "$dest" ] || [ -L "$dest" ] || ! ls "$TRASH" >/dev/null 2>&1; then
    dest="$dest $(date +%Y-%m-%d-%H%M%S)-$$"
  fi
  # -n: never overwrite something already in the Trash
  mv -n -- "$abs" "$dest" 2>/dev/null
  [ ! -e "$abs" ] && [ ! -L "$abs" ]
}

if [ "$APPLY" -eq 1 ]; then
  if ! mc_log_ready; then
    echo "error: cannot write the log at $MC_LOG_FILE; refusing to move anything unlogged" >&2
    exit 3
  fi
  mc_log "apply" "-" "trash.sh $ARGS"
fi

# The Trash must be a real folder of this user. A ~/.Trash that is a symlink
# would send every item to wherever it points.
# shellcheck disable=SC2088  # a literal ~ is printed on purpose
TRASH_BAD=""
if [ -L "$TRASH" ]; then
  TRASH_BAD="~/.Trash is a symlink"
else
  if [ "$APPLY" -eq 1 ] && [ ! -e "$TRASH" ]; then
    mkdir -m 700 "$TRASH" 2>/dev/null
  fi
  if [ -e "$TRASH" ] || [ "$APPLY" -eq 1 ]; then
    if [ ! -d "$TRASH" ]; then
      TRASH_BAD="~/.Trash is not a folder"
    elif [ ! -O "$TRASH" ]; then
      TRASH_BAD="~/.Trash is not owned by the current user"
    fi
  fi
fi
if [ -n "$TRASH_BAD" ]; then
  if [ "$APPLY" -eq 1 ]; then
    echo "error: $TRASH_BAD; nothing was moved." >&2
    mc_log "refused" "-" "trash.sh: $TRASH_BAD; nothing was moved"
    exit 1
  fi
  echo "note: $TRASH_BAD; --apply will refuse until that is put right." >&2
fi

# Check every item before anything moves. Only what passes (OK_ITEMS) can be trashed.
OK_ITEMS=()
OK_KB=()
SEEN="
"
SUM_KB=0
for item in "${ITEMS[@]}"; do
  # A relative name gets ./ in front, so that one starting with - can never be
  # read as an option by basename, dirname or cd.
  case "$item" in
    /*) ;;
    *) item="./$item" ;;
  esac
  if [ ! -e "$item" ] && [ ! -L "$item" ]; then
    refuse "$item" "not found"
    continue
  fi
  base="$(basename -- "$item")"
  case "$base" in
    "" | . | .. | /)
      refuse "$item" "not a file or folder name"
      continue
      ;;
  esac
  # Resolve the parent only, so a symlink is trashed itself and never its target.
  parent="$(cd -P -- "$(dirname -- "$item")" 2>/dev/null && pwd -P)" || parent=""
  if [ -z "$parent" ]; then
    refuse "$item" "cannot open its folder"
    continue
  fi
  abs="$parent/$base"
  case "$abs" in
    */)
      refuse "$item" "not a file or folder name"
      continue
      ;;
  esac
  if ! check_item "$abs"; then
    refuse "$(mc_tilde "$abs")" "$WHY"
    continue
  fi
  case "$SEEN" in
    *"
$abs
"*) continue ;;
  esac
  SEEN="${SEEN}${abs}
"
  kb="$(mc_du_kb "$abs")"
  OK_ITEMS+=("$abs")
  OK_KB+=("$kb")
  SUM_KB=$((SUM_KB + kb))
done

OK_N="${#OK_ITEMS[@]}"
NEEDS_BULK=0
if [ "$OK_N" -gt "$MAX_ITEMS" ] || [ "$SUM_KB" -gt "$MAX_KB" ]; then
  NEEDS_BULK=1
fi

# The request a dry run records and --apply must match: the resolved paths, sorted.
REQUEST=""
if [ "$OK_N" -gt 0 ]; then
  REQUEST="$(printf '%s\n' "${OK_ITEMS[@]}" | LC_ALL=C sort -u)"
fi

if [ "$APPLY" -eq 1 ] && [ "$OK_N" -gt 0 ]; then
  if [ "$NEEDS_BULK" -eq 1 ] && [ "$BULK" -eq 0 ]; then
    echo "error: --apply refused: $OK_N item(s), $(mc_human "$SUM_KB") is more than $MAX_ITEMS items or 5 GB in one go." >&2
    echo "Show the user the whole list, and add --bulk only after they agree to all of it." >&2
    mc_log "refused" "$(mc_human "$SUM_KB")" "trash.sh: $OK_N item(s) is over the bulk limit and --bulk was not given"
    exit 4
  fi
  if ! mc_preview_use trash "$REQUEST"; then
    echo "error: --apply refused: $MC_PREVIEW_WHY." >&2
    echo "Run the same command without --apply, show the user the result, and add --apply only after they agree to that list." >&2
    mc_log "refused" "-" "trash.sh: $MC_PREVIEW_WHY"
    exit 4
  fi
fi

i=0
while [ "$i" -lt "$OK_N" ]; do
  abs="${OK_ITEMS[$i]}"
  kb="${OK_KB[$i]}"
  i=$((i + 1))
  if [ "$APPLY" -eq 0 ]; then
    printf '%-12s %8s  %s\n' "would trash" "$(mc_human "$kb")" "$(mc_tilde "$abs")"
    TOTAL_KB=$((TOTAL_KB + kb))
    continue
  fi
  if ! mc_log_ok; then
    echo "error: the log at $MC_LOG_FILE can no longer be written; stopping here." >&2
    echo "Moved to the Trash before this point: $MOVED_N item(s), about $(mc_human "$TOTAL_KB"), as listed above. Nothing else was touched." >&2
    exit 3
  fi
  moved=""
  if [ "$USE_FINDER" -eq 1 ] && [ ! -L "$abs" ] && finder_trash "$abs" && [ ! -e "$abs" ]; then
    moved="finder"
  elif direct_trash "$abs"; then
    moved="mv"
  fi
  if [ -n "$moved" ]; then
    printf '%-12s %8s  %s\n' "trashed" "$(mc_human "$kb")" "$(mc_tilde "$abs")"
    mc_log "trashed($moved)" "$(mc_human "$kb")" "$abs"
    MOVED_N=$((MOVED_N + 1))
    TOTAL_KB=$((TOTAL_KB + kb))
  else
    refuse "$(mc_tilde "$abs")" "could not be moved to the Trash"
  fi
done

echo
if [ "$APPLY" -eq 1 ]; then
  if [ "$MOVED_N" -eq 0 ]; then
    echo "Nothing was moved."
  else
    echo "Moved $MOVED_N item(s), about $(mc_human "$TOTAL_KB"), to the Trash. Space is freed when the Trash is emptied."
  fi
  echo "$REFUSED_N item(s) refused."
  echo "Log: $MC_LOG_FILE"
else
  echo "Dry run: nothing was moved. About $(mc_human "$TOTAL_KB") would go to the Trash."
  if [ "$OK_N" -eq 0 ]; then
    echo "Nothing in this list can be moved."
  elif mc_preview_save trash "$REQUEST"; then
    echo "Run again with --apply to move the items."
    echo "This preview is valid for 30 minutes, for exactly this list."
    if [ "$NEEDS_BULK" -eq 1 ]; then
      echo "This list is over $MAX_ITEMS items or 5 GB: applying it also needs --bulk."
    fi
  else
    echo "note: this preview could not be recorded in $MC_STATE_DIR, so --apply will refuse." >&2
  fi
fi

exit "$FAILED"
