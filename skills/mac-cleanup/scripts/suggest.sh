#!/bin/bash
unset CDPATH
# mac-cleanup suggest: read-only list of files you may no longer need. Deletes nothing.
#
# usage: suggest.sh [--min-size MB] [--dup-min-size MB] [--days N] [--app-days N] [--root DIR] [--personal]
#   --min-size MB       smallest "large file" to report (default 500)
#   --dup-min-size MB   smallest file checked for duplicates (default 50)
#   --days N            "old" means untouched for N days (default 90)
#   --app-days N        apps not opened for N days (default 180)
#   --root DIR          where to look for large files, duplicates and stale projects (default ~).
#                       Must be the home folder or a folder in it, and never ~/Library
#                       or a dot-folder of the home folder.
#   --personal          also look inside Documents, Downloads, Desktop, Movies, Music,
#                       Pictures and Public. Without it those folders are never opened.
#
# Git worktrees are listed from the files git leaves on disk; git itself is never
# run, so nothing in a repository's configuration can execute.
#
# Everything here is a suggestion based on dates and sizes. Review each item
# before removing it, and remove with trash.sh so it can be put back.

set -u
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh" || exit 2

MIN_MB=500
DUP_MB=50
DAYS=90
APP_DAYS=180
ROOT=""
PERSONAL=0
PERSONAL_DIRS="Documents Downloads Desktop Movies Music Pictures Public"

need_number() { # <option> <value>
  case "${2:-}" in
    "" | *[!0-9]*) mc_die "$1 needs a whole number" ;;
  esac
}

while [ $# -gt 0 ]; do
  case "$1" in
    --min-size)
      need_number "$1" "${2:-}"
      MIN_MB="$2"
      shift
      ;;
    --dup-min-size)
      need_number "$1" "${2:-}"
      DUP_MB="$2"
      shift
      ;;
    --days)
      need_number "$1" "${2:-}"
      DAYS="$2"
      shift
      ;;
    --app-days)
      need_number "$1" "${2:-}"
      APP_DAYS="$2"
      shift
      ;;
    --root)
      [ -n "${2:-}" ] || mc_die "--root needs a directory"
      ROOT="$2"
      shift
      ;;
    --personal) PERSONAL=1 ;;
    -h | --help)
      sed -n '3,20p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *) mc_die "unknown option: $1 (try --help)" ;;
  esac
  shift
done

mc_preflight

if [ -z "$ROOT" ]; then
  ROOT="$HOME_REAL"
else
  case "$ROOT" in
    /*) ;;
    *) ROOT="./$ROOT" ;;
  esac
  ROOT="$(cd -P -- "$ROOT" 2>/dev/null && pwd -P)" || mc_die "--root is not a directory"
fi

# --root stays inside the home folder, and out of ~/Library and the dot-folders
# (mail, messages, keys and tokens live there). Compared in lower case, because
# on a Mac's default file system ~/documents and ~/Documents are one folder.
LROOT="$(mc_lower "$ROOT")"
LHOME="$(mc_lower "$HOME_REAL")"
ROOT_FIRST=""
case "$LROOT" in
  "$LHOME") ROOT="$HOME_REAL" ;;
  "$LHOME"/*)
    ROOT="$HOME_REAL${ROOT:${#HOME_REAL}}"
    ROOT_FIRST="${LROOT#"$LHOME"/}"
    ROOT_FIRST="${ROOT_FIRST%%/*}"
    ;;
  *) mc_die "--root must be the home folder or a folder inside it" ;;
esac
# shellcheck disable=SC2088  # a literal ~ is printed on purpose
case "$ROOT_FIRST" in
  library) mc_die "--root is inside ~/Library, which is never searched" ;;
  .*) mc_die "--root is inside a hidden folder of the home folder, which is never searched" ;;
esac

# root_allowed <physical dir> -> 0 when this script may read inside it. The
# checks above compare spellings; this one asks the file system, which also
# treats as one name what differs in non-ASCII case or in Unicode form. It walks
# from the folder up to the home folder and stops at ~/Library, at a dot-folder
# of the home folder, and (without --personal) at a personal folder. A folder
# that is not inside the home folder at all is refused too. Sets ROOT_WHY.
# shellcheck disable=SC2088  # a literal ~ is printed on purpose
root_allowed() {
  local p="$1" up d
  while [ -n "$p" ]; do
    [ "$p" -ef "$HOME_REAL" ] && return 0
    if [ "$p" -ef "$HOME_REAL/Library" ]; then
      ROOT_WHY="is inside ~/Library, which is never searched"
      return 1
    fi
    if [ "$PERSONAL" -eq 0 ]; then
      for d in $PERSONAL_DIRS; do
        if [ "$p" -ef "$HOME_REAL/$d" ]; then
          ROOT_WHY="is inside ~/$d, a personal folder; ask the user, then add --personal"
          return 1
        fi
      done
    fi
    up="${p%/*}"
    [ -n "$up" ] || up="/"
    if [ "$up" -ef "$HOME_REAL" ]; then
      case "${p##*/}" in
        .*)
          ROOT_WHY="is inside a hidden folder of the home folder, which is never searched"
          return 1
          ;;
      esac
    fi
    [ "$p" != "/" ] || break
    p="$up"
  done
  ROOT_WHY="must be the home folder or a folder inside it"
  return 1
}
root_allowed "$ROOT" || mc_die "--root $ROOT_WHY"

# Personal folders stay closed unless --personal is given: every walk below
# prunes them, and the sections that only look there are skipped.
PRUNE_PERSONAL=()
if [ "$PERSONAL" -eq 0 ]; then
  for d in $PERSONAL_DIRS; do
    if [ "$ROOT_FIRST" = "$(mc_lower "$d")" ]; then
      # shellcheck disable=SC2088  # a literal ~ is printed on purpose
      mc_die "--root is inside ~/$d, a personal folder; ask the user, then add --personal"
    fi
    PRUNE_PERSONAL+=(-o -ipath "$HOME_REAL/$d")
  done
fi

NOW="$(date +%s)"
TAB="$(printf '\t')"

section() {
  printf '\n== %s ==\n' "$1"
}

print_rows() { # stdin: kb<TAB>path[<TAB>note], already sorted
  local kb path note any=0
  while IFS="$TAB" read -r kb path note; do
    any=1
    printf '%8s  %s%s\n' "$(mc_human "$kb")" "$(mc_tilde "$path")" "${note:+  ($(mc_printable "$note"))}"
  done
  [ "$any" -eq 1 ] || echo "  (none)"
}

# md_epoch <file> <Spotlight attribute> -> epoch seconds, or nothing if unknown
md_epoch() {
  local v
  v="$(mdls -raw -name "$2" "$1" 2>/dev/null)"
  case "$v" in
    "" | "(null)") return 0 ;;
  esac
  date -j -f '%Y-%m-%d %H:%M:%S %z' "$v" +%s 2>/dev/null
}

age_days() { # <epoch>
  echo $(((NOW - $1) / 86400))
}

[ "$MIN_MB" -ge 1 ] || MIN_MB=1
[ "$DUP_MB" -ge 1 ] || DUP_MB=1

# One walk of the disk feeds both the large-file and the duplicate sections.
# Each line: allocated KB, size in bytes, inode, path. Files that occupy far less
# than their size (iCloud placeholders, sparse images) are dropped, so nothing
# here triggers a download and nothing is counted that would not free space.
BIG_LIST="$(mktemp "${TMPDIR:-/tmp}/mac-cleanup.XXXXXX")" || mc_die "cannot create a temporary file"
trap 'rm -f "$BIG_LIST"' EXIT

if [ "$MIN_MB" -lt "$DUP_MB" ]; then WALK_MB="$MIN_MB"; else WALK_MB="$DUP_MB"; fi
find "$ROOT" -xdev \
  \( -ipath "$HOME_REAL/Library" -o -ipath "$HOME_REAL/.Trash" -o -name '*[[:cntrl:]]*' \
  -o -name '*.photoslibrary' -o -name '*.musiclibrary' -o -name '*.tvlibrary' -o -name '*.app' \
  ${PRUNE_PERSONAL[@]+"${PRUNE_PERSONAL[@]}"} \) -prune \
  -o -type f -size +"$((WALK_MB - 1))"M -print0 2>/dev/null |
  xargs -0 stat -f '%b%t%z%t%i%t%N' 2>/dev/null |
  awk -F'\t' -v OFS='\t' '$1 * 512 >= $2 / 2 { print int($1 / 2), $2, $3, $4 }' >"$BIG_LIST"

# ---- 1. large files --------------------------------------------------------
section "Large files (${MIN_MB}M or more, outside ~/Library)"
awk -F'\t' -v OFS='\t' -v min="$((MIN_MB * 1024))" '$1 >= min { print $1, $4 }' "$BIG_LIST" |
  sort -t "$TAB" -k1,1nr | head -n 25 | print_rows

# ---- 2. duplicate files ----------------------------------------------------
# Same size first (cheap), then the same content hash. Hard links are one file
# and are not reported. Each group keeps one copy; the rest is the saving.
# Hidden folders in the home directory are left out: tools keep identical files
# there on purpose, and they are not the user's to tidy.
section "Duplicate files (${DUP_MB}M or more each)"
awk -F'\t' -v OFS='\t' -v min="$((DUP_MB * 1024))" -v hidden="$HOME_REAL/." '
  index($4, hidden) == 1 { next }
  $1 >= min && !(($2, $3) in seen) { seen[$2, $3] = 1; n[$2]++; line[$2, n[$2]] = $1 OFS $4 }
  END { for (s in n) if (n[s] > 1) for (i = 1; i <= n[s]; i++) print s, line[s, i] }
' "$BIG_LIST" |
  while IFS="$TAB" read -r bytes kb path; do
    hash="$(md5 -q "$path" 2>/dev/null)" || continue
    [ -n "$hash" ] || continue
    printf '%s\t%s\t%s\t%s\n' "$bytes" "$hash" "$kb" "$path"
  done |
  awk -F'\t' -v OFS='\t' '
    { k = $1 FS $2; c[k]++; kb[k] = $3; p[k, c[k]] = $4 }
    END { for (k in c) if (c[k] > 1) { printf "%d", kb[k] * (c[k] - 1); for (i = 1; i <= c[k]; i++) printf "\t%s", p[k, i]; printf "\n" } }
  ' | sort -t "$TAB" -k1,1nr | head -n 15 | {
  any=0
  while IFS= read -r row; do
    any=1
    saving="${row%%"$TAB"*}"
    rest="${row#*"$TAB"}"
    printf '%8s  could be freed by keeping one of these identical files:\n' "$(mc_human "$saving")"
    printf '%s\n' "$rest" | tr '\t' '\n' | while IFS= read -r f; do
      printf '            %s\n' "$(mc_tilde "$f")"
    done
  done
  if [ "$any" -eq 1 ]; then
    echo "  (a copy made in Finder can share its storage with the original, so the real saving may be smaller)"
  else
    echo "  (none)"
  fi
}

if [ "$PERSONAL" -eq 1 ]; then
# ---- 3. installers ---------------------------------------------------------
section "Installers and disk images in Downloads and Desktop"
for d in "$HOME_REAL/Downloads" "$HOME_REAL/Desktop"; do
  [ -d "$d" ] || continue
  find "$d" -maxdepth 2 -type f \
    \( -iname '*.dmg' -o -iname '*.pkg' -o -iname '*.iso' -o -iname '*.xip' -o -iname '*.ipsw' \) \
    -print0 2>/dev/null
done | xargs -0 du -k 2>/dev/null | sort -t "$TAB" -k1,1nr | head -n 25 | print_rows

# ---- 4. screenshots and screen recordings ----------------------------------
# Spotlight marks captures whatever the system language is; the file names
# cover Macs where Spotlight is off (English names only).
section "Screenshots and screen recordings (5M or more)"
{
  mdfind -onlyin "$HOME_REAL" 'kMDItemIsScreenCapture == 1' 2>/dev/null
  for d in Desktop Documents Downloads Movies Pictures; do
    [ -d "$HOME_REAL/$d" ] || continue
    find "$HOME_REAL/$d" -maxdepth 2 -type f \
      \( -name 'Screen Recording*' -o -name 'Screenshot*' -o -name 'Screen Shot*' \) -print 2>/dev/null
  done
} | sort -u | grep -v "^$HOME_REAL/Library/" | tr '\n' '\0' | xargs -0 du -k 2>/dev/null |
  awk -F'\t' '$1 >= 5120' | sort -t "$TAB" -k1,1nr | {
  shown=0
  count=0
  total=0
  while IFS="$TAB" read -r kb path; do
    count=$((count + 1))
    total=$((total + kb))
    if [ "$shown" -lt 15 ]; then
      printf '%8s  %s\n' "$(mc_human "$kb")" "$(mc_tilde "$path")"
      shown=$((shown + 1))
    fi
  done
  if [ "$count" -eq 0 ]; then
    echo "  (none)"
  else
    echo "  ($count file(s), $(mc_human "$total") in total)"
  fi
}

# ---- 5. old downloads ------------------------------------------------------
section "Downloads not opened or changed for ${DAYS}+ days (10M or more)"
if [ -d "$HOME_REAL/Downloads" ]; then
  find "$HOME_REAL/Downloads" -mindepth 1 -maxdepth 1 ! -name '.*' -mtime +"$DAYS" -print0 2>/dev/null |
    while IFS= read -r -d '' item; do
      used="$(md_epoch "$item" kMDItemLastUsedDate)"
      added="$(md_epoch "$item" kMDItemDateAdded)"
      if [ -n "$used" ] && [ "$(age_days "$used")" -lt "$DAYS" ]; then continue; fi
      if [ -n "$added" ] && [ "$(age_days "$added")" -lt "$DAYS" ]; then continue; fi
      kb="$(mc_du_kb "$item")"
      [ "$kb" -ge 10240 ] || continue
      printf '%s\t%s\n' "$kb" "$item"
    done | sort -t "$TAB" -k1,1nr | head -n 25 | print_rows
else
  echo "  (none)"
fi
else
  printf '\nNot looked at without --personal: %s.\n' "$PERSONAL_DIRS"
  echo "Installers, screenshots and old downloads were skipped, and large files, duplicates,"
  echo "build folders and worktrees inside those folders are not listed. Ask the user before adding --personal."
fi

# ---- 6. stale project build folders ----------------------------------------
# A build folder is only listed when (a) the file that proves what it is sits
# next to it, and (b) nothing in the project changed for DAYS days.

is_artifact() { # <dir> -> 0 when it is a rebuildable folder of a known kind
  local d="$1" proj name
  proj="$(dirname -- "$d")"
  name="$(basename -- "$d")"
  case "$name" in
    node_modules | .next | .nuxt | .turbo) [ -f "$proj/package.json" ] ;;
    target) [ -f "$proj/Cargo.toml" ] || [ -f "$proj/pom.xml" ] ;;
    Pods) [ -f "$proj/Podfile" ] ;;
    .venv | venv) [ -f "$d/pyvenv.cfg" ] ;;
    .gradle | build)
      [ -f "$proj/build.gradle" ] || [ -f "$proj/build.gradle.kts" ] ||
        [ -f "$proj/settings.gradle" ] || [ -f "$proj/settings.gradle.kts" ]
      ;;
    *) return 1 ;;
  esac
}

project_is_stale() { # <project dir>
  local proj="$1" recent p m
  recent="$(find "$proj" \
    \( -name node_modules -o -name .next -o -name .nuxt -o -name .turbo -o -name target -o -name Pods \
    -o -name .venv -o -name venv -o -name .gradle -o -name build -o -name .git -o -name .DS_Store \) -prune \
    -o -type f -mtime -"$DAYS" -print -quit 2>/dev/null)"
  [ -z "$recent" ] || return 1
  # Recent git activity anywhere up the tree also counts as "in use".
  p="$proj"
  while [ "$p" != "/" ] && [ "$p" != "$HOME_REAL" ]; do
    if [ -e "$p/.git" ]; then
      for m in "$p/.git/index" "$p/.git/HEAD" "$p/.git/FETCH_HEAD"; do
        [ -f "$m" ] || continue
        if [ "$(age_days "$(stat -f %m "$m")")" -lt "$DAYS" ]; then return 1; fi
      done
      break
    fi
    p="$(dirname -- "$p")"
  done
  return 0
}

section "Build and dependency folders in projects untouched for ${DAYS}+ days (20M or more)"
find "$ROOT" -xdev \
  \( -ipath "$HOME_REAL/Library" -o -ipath "$HOME_REAL/.*" -o -name '*[[:cntrl:]]*' \
  -o -name .git -o -name '*.app' -o -name '*.photoslibrary' \
  ${PRUNE_PERSONAL[@]+"${PRUNE_PERSONAL[@]}"} \) -prune \
  -o -type d \( -name node_modules -o -name .next -o -name .nuxt -o -name .turbo -o -name target -o -name Pods \
  -o -name .venv -o -name venv -o -name .gradle -o -name build \) -prune -print0 2>/dev/null |
  while IFS= read -r -d '' d; do
    is_artifact "$d" || continue
    project_is_stale "$(dirname -- "$d")" || continue
    kb="$(mc_du_kb "$d")"
    [ "$kb" -ge 20480 ] || continue
    printf '%s\t%s\t%s\n' "$kb" "$d" "can be rebuilt or reinstalled"
  done | sort -t "$TAB" -k1,1nr | head -n 30 | print_rows

# ---- 7. hidden tool folders ------------------------------------------------
# Not candidates for deletion as a whole: these belong to developer tools and
# hold settings and history as well as caches. Shown so the user knows where
# the space went and can use the tool's own cleanup.
section "Hidden folders in the home directory (200M or more)"
for d in "$HOME_REAL"/.[!.]*; do
  [ -d "$d" ] || continue
  [ -L "$d" ] && continue
  [ "$(basename -- "$d")" = ".Trash" ] && continue
  kb="$(mc_du_kb "$d")"
  [ "$kb" -ge 204800 ] || continue
  printf '%s\t%s\t%s\n' "$kb" "$d" "tool data; clean it with the tool itself, not by deleting the folder"
done | sort -t "$TAB" -k1,1nr | head -n 15 | print_rows

# ---- 8. unused apps --------------------------------------------------------
section "Apps not opened for ${APP_DAYS}+ days"
unknown=0
app_rows=""
for app in /Applications/*.app "$HOME_REAL/Applications"/*.app; do
  [ -d "$app" ] || continue
  [ -L "$app" ] && continue
  used="$(md_epoch "$app" kMDItemLastUsedDate)"
  if [ -z "$used" ]; then
    unknown=$((unknown + 1))
    continue
  fi
  days="$(age_days "$used")"
  [ "$days" -ge "$APP_DAYS" ] || continue
  app_rows="${app_rows}$(mc_du_kb "$app")${TAB}${app}${TAB}last opened ${days} days ago
"
done
printf '%s' "$app_rows" | sort -t "$TAB" -k1,1nr | head -n 25 | print_rows
if [ "$unknown" -gt 0 ]; then
  echo "  (Spotlight has no last-opened date for $unknown other app(s), so they are not judged)"
fi

# ---- 9. git worktrees -------------------------------------------------------
# Report only. A linked worktree has a .git *file* that points into the main
# checkout's .git/worktrees folder (a submodule's .git file points elsewhere).
# git is never run here: a repository's own configuration can name commands
# that git executes even for a status. The branch is read from the HEAD file.
section "Git worktrees (report only)"
find "$ROOT" -xdev -maxdepth 6 \
  \( -ipath "$HOME_REAL/Library" -o -ipath "$HOME_REAL/.*" -o -name '*[[:cntrl:]]*' \
  -o -name '*.app' -o -name '*.photoslibrary' \
  ${PRUNE_PERSONAL[@]+"${PRUNE_PERSONAL[@]}"} \
  -o -type d \( -name .git -o -name node_modules -o -name .next -o -name .nuxt -o -name .turbo -o -name target \
  -o -name Pods -o -name .venv -o -name venv -o -name .gradle -o -name build \) \) -prune \
  -o -type f -name .git -print0 2>/dev/null |
  while IFS= read -r -d '' f; do
    first=""
    IFS= read -r -n 4096 first 2>/dev/null <"$f"
    case "$first" in
      "gitdir: "*/worktrees/*) ;;
      *) continue ;;
    esac
    d="$(dirname -- "$f")"
    gitdir="${first#gitdir: }"
    case "$gitdir" in
      /*) ;;
      *) gitdir="$d/$gitdir" ;;
    esac
    # Where that really is. The file can name any folder, so its HEAD is only
    # read when it lies where this script is allowed to look.
    gitdir="$(cd -P -- "$gitdir" 2>/dev/null && pwd -P)" || gitdir=""
    head=""
    branch="branch unknown"
    if [ -z "$gitdir" ]; then
      branch="branch unknown; its git folder is missing or cannot be opened"
    elif root_allowed "$gitdir" && [ -f "$gitdir/HEAD" ] && [ ! -L "$gitdir/HEAD" ]; then
      IFS= read -r -n 300 head 2>/dev/null <"$gitdir/HEAD"
      case "$head" in
        "") ;;
        "ref: refs/heads/"?*) branch="branch $(printf '%s' "${head#ref: refs/heads/}" | LC_ALL=C tr -d '[:cntrl:]')" ;;
        *) branch="detached" ;;
      esac
    fi
    printf '%s\t%s\t%s\n' "$(mc_du_kb "$d")" "$d" "$branch; uncommitted work not checked"
  done | sort -t "$TAB" -k1,1nr | head -n 30 | print_rows
echo "  Uncommitted work was not checked. Run 'git status' in a worktree before removing it, and remove it"
echo "  with 'git worktree remove <path>' from its main checkout, never by trashing the folder."

printf '\nNothing was deleted. These are suggestions; check each one before removing it.\n'
