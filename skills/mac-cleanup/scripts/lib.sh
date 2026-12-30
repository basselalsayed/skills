#!/bin/bash
# mac-cleanup shared library: preflight checks, path guards and the target allowlist.
# Written for the bash 3.2 that ships with macOS. Source this file; do not execute it.
# shellcheck disable=SC2034  # variables set here are read by the scripts that source this file

mc_die() {
  printf 'error: %s\n' "$(mc_printable "$*")" >&2
  exit 1
}

# mc_printable <text> -> the text with control characters shown as ?, so that a
# file name or argument can never move the cursor, recolour the terminal or
# start what looks like another line of output.
# Also replaced, byte by byte: the C1 controls (U+0080-009F), the line and
# paragraph separators (U+2028, U+2029) and the text-direction controls
# (U+202A-202E, U+2066-2069), which can make a name read as another one. Every
# other byte is left alone, so an accented name prints as it is.
MC_ODD_C1="$(printf '\302[\200-\237]')"
MC_ODD_E280="$(printf '\342\200[\250-\256]')"
MC_ODD_E281="$(printf '\342\201[\246-\251]')"
mc_printable() {
  printf '%s' "$1" | LC_ALL=C tr '[:cntrl:]' '?' |
    LC_ALL=C sed -e "s/$MC_ODD_C1/?/g" -e "s/$MC_ODD_E280/?/g" -e "s/$MC_ODD_E281/?/g"
}

# mc_inside <path> <folder> -> 0 when the path, or a folder it lies in, is that
# folder on disk. Spelling is not enough to tell: the file system also treats as
# one name what differs in non-ASCII case or in Unicode form, so this asks it.
mc_inside() {
  local p="$1"
  [ -e "$2" ] || return 1
  while [ -n "$p" ]; do
    [ "$p" -ef "$2" ] && return 0
    case "$p" in
      "$HOME_REAL" | /) return 1 ;;
      */*) p="${p%/*}" ;;
      *) return 1 ;;
    esac
  done
  return 1
}

# mc_tool <command...> -> run an external tool from /, so that no file in the
# caller's folder (go.mod, package.json, a version file) can change which
# version runs or what it does. GOTOOLCHAIN=local stops go fetching another go.
mc_tool() {
  (cd / && GOTOOLCHAIN=local "$@")
}

# Refuse to run anywhere a mistake could reach beyond one user's own files.
# Sets HOME_REAL, the physical (symlink-free) home directory every path is checked against.
mc_preflight() {
  [ "$(uname -s)" = "Darwin" ] || mc_die "mac-cleanup only supports macOS"
  [ "$(id -u)" -ne 0 ] || mc_die "refusing to run as root; run as your normal user, without sudo"
  [ -n "${HOME:-}" ] || mc_die "HOME is not set"
  case "$HOME" in
    /*) ;;
    *) mc_die "HOME must be an absolute path" ;;
  esac
  [ -d "$HOME" ] || mc_die "HOME does not exist: $HOME"
  HOME_REAL="$(cd "$HOME" && pwd -P)" || mc_die "cannot resolve HOME"
  case "$HOME_REAL" in
    / | /Users | /var | /tmp | /private | /private/var | /private/tmp | /System* | /Library* | /Applications*)
      mc_die "HOME points at a system location: $HOME_REAL"
      ;;
  esac
  [ -O "$HOME_REAL" ] || mc_die "HOME is not owned by the current user: $HOME_REAL"
  # find patterns are built from this path, and these characters would be read
  # as part of a pattern, so the folders meant to be left out would not be.
  case "$HOME_REAL" in
    *[][*?\\]* | *[[:cntrl:]]*)
      mc_die "HOME contains one of [ ] * ? \\ or a control character, which these scripts do not support: $HOME_REAL"
      ;;
  esac
  # Fixed locations, on purpose without environment overrides. The log is kept
  # out of ~/Library/Logs because the old-logs target deletes files there.
  MC_STATE_DIR="$HOME_REAL/.local/state/mac-cleanup"
  MC_CONFIG_DIR="$HOME_REAL/.config/mac-cleanup"
  MC_LOG_FILE="$MC_STATE_DIR/operations.log"
}

# ---- state folder, audit log -------------------------------------------------

# mc_state_dir_ok -> 0 when the state folder exists (created if needed), is a real
# directory owned by the current user, and neither it nor a folder above it
# (~/.local, ~/.local/state) is a symlink.
mc_state_dir_ok() {
  [ ! -L "$MC_STATE_DIR" ] || return 1
  if [ ! -d "$MC_STATE_DIR" ]; then
    mkdir -p -m 700 "$MC_STATE_DIR" 2>/dev/null || return 1
  fi
  [ -d "$MC_STATE_DIR" ] && [ ! -L "$MC_STATE_DIR" ] && [ -O "$MC_STATE_DIR" ] &&
    [ "$(cd -P -- "$MC_STATE_DIR" 2>/dev/null && pwd -P)" = "$MC_STATE_DIR" ]
}

# mc_log_ready -> 0 when the audit log can be appended to. Every --apply run calls
# this first and stops if it fails: nothing is ever deleted or moved unlogged.
MC_LOG_ON=0
mc_log_ready() {
  mc_state_dir_ok || return 1
  [ ! -L "$MC_LOG_FILE" ] || return 1
  if [ -e "$MC_LOG_FILE" ]; then
    { [ -f "$MC_LOG_FILE" ] && [ -O "$MC_LOG_FILE" ]; } || return 1
  fi
  { : >>"$MC_LOG_FILE"; } 2>/dev/null || return 1
  MC_LOG_ON=1
}

# mc_log <action> <size> <detail> -> one tab-separated line: time, action, size, detail.
# Does nothing until mc_log_ready has succeeded, so dry runs never write to the log.
# A line that cannot be written sets MC_LOG_FAILED; see mc_log_ok.
MC_LOG_FAILED=0
mc_log() {
  local detail now
  [ "$MC_LOG_ON" -eq 1 ] || return 0
  detail="$(printf '%s' "$3" | LC_ALL=C tr -d '\000-\037\177')"
  now="$(date '+%Y-%m-%dT%H:%M:%S%z')"
  # Through cat, because the printf built into bash 3.2 reports success even
  # when the write itself failed (a full disk, for one).
  printf '%s\t%s\t%s\t%s\n' "$now" "$1" "$2" "$detail" | cat 2>/dev/null >>"$MC_LOG_FILE" || MC_LOG_FAILED=1
  return 0
}

# mc_log_ok -> 0 while every line so far reached the log and it can still be
# appended to. clean.sh and trash.sh ask before each deletion or move.
mc_log_ok() {
  [ "$MC_LOG_FAILED" -eq 0 ] || return 1
  if [ -L "$MC_LOG_FILE" ] || ! { : >>"$MC_LOG_FILE"; } 2>/dev/null; then
    MC_LOG_FAILED=1
    return 1
  fi
  return 0
}

# ---- keep list -----------------------------------------------------------------
# ~/.config/mac-cleanup/keep: one entry per line; a line starting with # is a comment.
# Every other line must be exactly one of:
#   a target id from the table below             protects that clean target
#   cache:<name>                                 protects that folder of ~/Library/Caches
#   a path starting with ~/ or /                 protects it and everything under it
# Anything else stops the script: a line that is silently not understood would
# protect nothing. Names and paths are compared without regard to case (ASCII
# only), and a path that exists is also compared by what it is on disk, which
# covers every other spelling the file system accepts for it.

mc_lower() {
  printf '%s' "$1" | LC_ALL=C tr '[:upper:]' '[:lower:]'
}

mc_keep_bad() { # <line number> <line>
  mc_die "the keep list has a line that is not a target id, cache:<name>, or a path starting with ~/ or / (written without ., .. or //, and with no comment after it); refusing to run: $MC_CONFIG_DIR/keep line $1: $2"
}

MC_KEEP_TARGETS="
"
MC_KEEP_PATHS="
"
MC_KEEP_PATHS_RAW=""
MC_KEEP_CACHES=""
mc_load_keep() {
  local f="$MC_CONFIG_DIR/keep" raw line low rest pre phys n=0
  MC_KEEP_TARGETS="
"
  MC_KEEP_PATHS="
"
  MC_KEEP_PATHS_RAW=""
  MC_KEEP_CACHES=""
  # Fail closed: a keep list that cannot be trusted or read protects nothing,
  # so stop rather than run without it.
  [ ! -L "$f" ] || mc_die "the keep list is a symlink, refusing to run: $f"
  [ -e "$f" ] || return 0
  { [ -f "$f" ] && [ -r "$f" ]; } || mc_die "the keep list cannot be read, refusing to run: $f"
  while IFS= read -r raw || [ -n "$raw" ]; do
    n=$((n + 1))
    line="$(printf '%s' "$raw" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
    case "$line" in
      "" | "#"*) continue ;;
    esac
    case "$line" in
      "~/"* | /*)
        case "$line" in
          "~/"*)
            rest="${line#??}"
            pre="$HOME_REAL/"
            ;;
          *)
            rest="${line#/}"
            pre="/"
            ;;
        esac
        while [ "${rest%/}" != "$rest" ]; do rest="${rest%/}"; done
        case "/$rest/" in
          // | *//* | */./* | */../* | *" #"* | *"	#"*) mc_keep_bad "$n" "$raw" ;;
        esac
        line="$pre$rest"
        if [ ! -e "$line" ] && [ ! -L "$line" ]; then
          printf 'warning: keep list line %s: %s does not exist, so it protects nothing yet\n' "$n" "$(mc_tilde "$line")" >&2
        fi
        MC_KEEP_PATHS="${MC_KEEP_PATHS}$(mc_lower "$line")
"
        MC_KEEP_PATHS_RAW="${MC_KEEP_PATHS_RAW}${line}
"
        # Also protect the physical location when the entry is reached through a symlink.
        if [ -d "$line" ]; then
          phys="$(cd -P -- "$line" 2>/dev/null && pwd -P)" || phys=""
        else
          phys="$(cd -P -- "${line%/*}/" 2>/dev/null && pwd -P)" || phys=""
          [ -z "$phys" ] || phys="${phys%/}/${line##*/}"
        fi
        if [ -n "$phys" ] && [ "$phys" != "$line" ]; then
          MC_KEEP_PATHS="${MC_KEEP_PATHS}$(mc_lower "$phys")
"
        fi
        ;;
      *)
        low="$(mc_lower "$line")"
        case "$low" in
          cache:*)
            mc_cache_name_syntax "${low#cache:}" || mc_keep_bad "$n" "$raw"
            MC_KEEP_CACHES="${MC_KEEP_CACHES}${line#??????}
"
            ;;
          *) [ -n "$(mc_target_line "$low")" ] || mc_keep_bad "$n" "$raw" ;;
        esac
        MC_KEEP_TARGETS="${MC_KEEP_TARGETS}${low}
"
        ;;
    esac
  done <"$f"
  return 0
}

# mc_keep_covers <abs path> -> 0 when the path is a protected path, lies under one,
# or contains one (removing a folder would take the protected item inside it too).
# Compared without regard to case, as APFS does by default.
mc_keep_covers() {
  local p k
  [ "$MC_KEEP_PATHS" != "
" ] || return 1
  p="$(mc_lower "$1")"
  while IFS= read -r k; do
    [ -n "$k" ] || continue
    case "$p" in
      "$k" | "$k"/*) return 0 ;;
    esac
    case "$k" in
      "$p"/*) return 0 ;;
    esac
  done <<EOF
$MC_KEEP_PATHS
EOF
  # And by what is on disk, for the spellings the comparison above cannot fold.
  while IFS= read -r k; do
    [ -n "$k" ] || continue
    mc_inside "$1" "$k" && return 0
    mc_inside "$k" "$1" && return 0
  done <<EOF
$MC_KEEP_PATHS_RAW
EOF
  return 1
}

# mc_target_kept <target id> <paths column> -> 0 when the keep list names the target,
# or protects a path that one of the target's folders is, lies under, or contains.
mc_target_kept() {
  local abs k
  case "$MC_KEEP_TARGETS" in
    *"
$(mc_lower "$1")
"*) return 0 ;;
  esac
  case "$1" in
    cache:*)
      # A kept cache folder under any other spelling the file system accepts.
      while IFS= read -r k; do
        [ -n "$k" ] || continue
        [ "$HOME_REAL/Library/Caches/${1#cache:}" -ef "$HOME_REAL/Library/Caches/$k" ] && return 0
      done <<EOF
$MC_KEEP_CACHES
EOF
      ;;
  esac
  [ "$MC_KEEP_PATHS" != "
" ] || return 1
  while IFS= read -r abs; do
    [ -n "$abs" ] || continue
    mc_keep_covers "$abs" && return 0
  done < <(mc_expand_paths "$2")
  return 1
}

# ---- previews --------------------------------------------------------------------
# --apply only runs a request that was shown by a dry run in the last 30 minutes.
# A dry run records the exact list it showed; --apply looks that record up, and
# uses it up. The window is fixed and cannot be widened from outside.

MC_PREVIEW_MAX_AGE=1800

# mc_preview_file <kind> <request text> -> path of the record for that request.
# The kind (clean or trash) is part of the name and of the content, so a record
# written by one script can never stand in for the other.
mc_preview_file() {
  local sum
  sum="$(printf '%s\n%s' "$1" "$2" | cksum | awk '{ print $1 "-" $2 }')"
  printf '%s/previews/%s-%s' "$MC_STATE_DIR" "$1" "$sum"
}

# mc_preview_save <kind> <request text> -> 0 when the record was written
mc_preview_save() {
  local dir="$MC_STATE_DIR/previews" f tmp
  mc_state_dir_ok || return 1
  [ ! -L "$dir" ] || return 1
  if [ ! -d "$dir" ]; then
    mkdir -m 700 "$dir" 2>/dev/null || return 1
  fi
  [ -O "$dir" ] || return 1
  # Records older than a day are of no use to anyone.
  find "$dir" -mindepth 1 -maxdepth 1 -type f -mmin +1440 -delete 2>/dev/null
  f="$(mc_preview_file "$1" "$2")"
  # Write beside the record and rename over it, so a symlink planted at the
  # record's name is replaced instead of followed.
  tmp="$(mktemp "$dir/.new.XXXXXX" 2>/dev/null)" || return 1
  printf '%s\n%s' "$1" "$2" >"$tmp" 2>/dev/null && mv -f -- "$tmp" "$f" 2>/dev/null
}

# mc_preview_use <kind> <request text> -> 0 when a fresh record of exactly this
# request exists. The record is used up either way. Otherwise MC_PREVIEW_WHY says
# why not.
mc_preview_use() {
  local dir="$MC_STATE_DIR/previews" f taken m now age ok=0
  MC_PREVIEW_WHY="no dry run of exactly this list was found"
  if [ -L "$MC_STATE_DIR" ] || [ -L "$dir" ]; then
    MC_PREVIEW_WHY="the preview folder is a symlink"
    return 1
  fi
  f="$(mc_preview_file "$1" "$2")"
  if [ -L "$f" ]; then
    MC_PREVIEW_WHY="the preview record is a symlink"
    return 1
  fi
  [ -f "$f" ] || return 1
  # Take the record before looking inside it. A rename has one winner, so two
  # applies started together cannot both use the same dry run.
  taken="$(mktemp "$dir/.used.XXXXXX" 2>/dev/null)" || return 1
  if ! mv -f -- "$f" "$taken" 2>/dev/null; then
    rm -f -- "$taken"
    return 1
  fi
  if [ ! -L "$taken" ] && [ -f "$taken" ] && [ -O "$taken" ] && [ "$(cat "$taken" 2>/dev/null)" = "$1
$2" ]; then
    m="$(stat -f %m "$taken" 2>/dev/null)"
    now="$(date +%s)"
    case "$m" in
      "" | *[!0-9]*) ;;
      *)
        age=$((now - m))
        if [ "$age" -ge 0 ] && [ "$age" -le "$MC_PREVIEW_MAX_AGE" ]; then
          ok=1
        else
          MC_PREVIEW_WHY="the dry run of this list is more than 30 minutes old"
        fi
        ;;
    esac
  fi
  rm -f -- "$taken"
  [ "$ok" -eq 1 ]
}

# mc_human <kilobytes> -> 1.2G / 340M / 12K
mc_human() {
  awk -v k="${1:-0}" 'BEGIN {
    if (k >= 1048576) printf "%.1fG", k / 1048576
    else if (k >= 1024) printf "%.0fM", k / 1024
    else printf "%dK", k
  }'
}

# mc_du_kb <path> -> allocated size in KB (0 if missing or unreadable)
mc_du_kb() {
  if [ ! -e "$1" ]; then
    echo 0
    return 0
  fi
  du -sk "$1" 2>/dev/null | awk 'NR == 1 { print $1 + 0; found = 1 } END { if (!found) print 0 }'
}

# mc_tilde <abs path> -> same path with the home directory shown as ~, for display only
mc_tilde() {
  # shellcheck disable=SC2088  # a literal ~ is printed on purpose, for display
  case "$1" in
    "$HOME_REAL"/*) mc_printable "~/${1#"$HOME_REAL"/}" ;;
    *) mc_printable "$1" ;;
  esac
}

# mc_abs <path from the target table> -> absolute path (relative paths are under home)
mc_abs() {
  case "$1" in
    /*) printf '%s' "$1" ;;
    *) printf '%s/%s' "$HOME_REAL" "$1" ;;
  esac
}

# mc_fn <target id> -> shell-safe suffix (xcode-derived-data -> xcode_derived_data)
mc_fn() {
  printf '%s' "$1" | tr '-' '_'
}

# mc_guard_dir <abs path>
# Returns 0 only when it is safe to delete the *contents* of the directory.
# On refusal, MC_GUARD_REASON says why. This is defence in depth: paths only ever
# come from the allowlist below, and are still re-checked right before deletion.
mc_guard_dir() {
  local p="$1" real rel
  MC_GUARD_REASON=""
  case "$p" in
    "$HOME_REAL"/*) ;;
    *)
      MC_GUARD_REASON="is outside the home directory"
      return 1
      ;;
  esac
  case "$p/" in
    */../* | */./*)
      MC_GUARD_REASON="contains . or .. path components"
      return 1
      ;;
  esac
  if [ -L "$p" ]; then
    MC_GUARD_REASON="is a symlink (symlinks are never followed)"
    return 1
  fi
  if [ ! -d "$p" ]; then
    MC_GUARD_REASON="is not a directory"
    return 1
  fi
  real="$(cd "$p" 2>/dev/null && pwd -P)" || {
    MC_GUARD_REASON="cannot be opened"
    return 1
  }
  if [ "$real" != "$p" ]; then
    MC_GUARD_REASON="resolves through a symlink to $real (symlinks are never followed)"
    return 1
  fi
  if [ ! -O "$p" ]; then
    MC_GUARD_REASON="is not owned by the current user"
    return 1
  fi
  rel="${p#"$HOME_REAL"/}"
  case "$rel" in
    .Trash) ;;
    */*) ;;
    *)
      MC_GUARD_REASON="is a top-level folder of the home directory"
      return 1
      ;;
  esac
  return 0
}

# mc_empty_dir <abs dir that already passed mc_guard_dir>
# Removes what is inside the directory and keeps the directory itself.
# rm -rf does not follow symlinks, so links inside a cache only lose the link.
mc_empty_dir() {
  find "$1" -mindepth 1 -maxdepth 1 -exec rm -rf -- {} + 2>/dev/null
  return 0
}

# mc_busy <spec> -> 0 when the owning app is running.
# spec: "-" (never busy), a process name for pgrep -x, or f:<regex> for pgrep -f.
# Either form may end in =<Label>, the name shown to the user.
mc_busy() {
  local spec="${1:--}"
  spec="${spec%%=*}"
  case "$spec" in
    -) return 1 ;;
    f:*) pgrep -f "${spec#f:}" >/dev/null 2>&1 ;;
    *) pgrep -x "$spec" >/dev/null 2>&1 ;;
  esac
}

# mc_busy_name <spec> -> the app name to show for a busy spec
mc_busy_name() {
  case "$1" in
    *=*) printf '%s' "${1##*=}" ;;
    f:*) printf '%s' "${1#f:}" ;;
    *) printf '%s' "$1" ;;
  esac
}

# Cache folders that Chromium and Electron create inside an app's data folder.
# Everything else in that folder (settings, logins, local databases) is left alone.
mc_chromium_cache_names() {
  cat <<'NAMES'
Cache
Code Cache
GPUCache
DawnCache
DawnGraphiteCache
DawnWebGPUCache
GrShaderCache
GraphiteDawnCache
ShaderCache
CachedData
CachedExtensionVSIXs
CachedProfilesData
logs
NAMES
}

# mc_is_cache_name <folder name> -> 0 when it is one of the names above
mc_is_cache_name() {
  local n
  while IFS= read -r n; do
    [ "$n" = "$1" ] && return 0
  done < <(mc_chromium_cache_names)
  return 1
}

# mc_expand_paths <;-separated paths from the target table> -> one absolute path per line.
# A plain entry is one folder. An entry starting with @ is a Chromium/Electron data
# folder: it expands to the cache folders above, found at the top level, inside a
# profile folder (one level down) or inside Partitions/<name>.
mc_expand_paths() {
  local list entry root name d
  [ "$1" != "-" ] || return 0
  IFS=';' read -r -a list <<<"$1"
  for entry in "${list[@]}"; do
    case "$entry" in
      @*)
        root="$(mc_abs "${entry#@}")"
        [ -d "$root" ] || continue
        while IFS= read -r name; do
          for d in "$root/$name" "$root"/*/"$name" "$root"/Partitions/*/"$name"; do
            # One path per line: a folder name with a newline in it would turn
            # into two paths, the first of them the profile folder itself.
            case "$d" in
              *[[:cntrl:]]*) continue ;;
            esac
            [ -d "$d" ] && printf '%s\n' "$d"
          done
        done < <(mc_chromium_cache_names)
        ;;
      *) printf '%s\n' "$(mc_abs "$entry")" ;;
    esac
  done
  return 0
}

# mc_app_running <bundle id> -> 0 when a GUI app with that bundle id is running
mc_app_running() {
  lsappinfo list 2>/dev/null | grep -qiF "bundleID=\"$1\""
}

# mc_have_simctl -> 0 when full Xcode (not just the Command Line Tools) is available.
# Checked without ever triggering the "install developer tools" dialog.
mc_have_simctl() {
  mc_tool xcode-select -p >/dev/null 2>&1 && mc_tool xcrun -f simctl >/dev/null 2>&1
}

# ---------------------------------------------------------------------------
# Target allowlist. clean.sh can delete nothing that is not listed here
# (plus cache:<name>, see mc_valid_cache_name).
#
#   id | tier | type | paths | busy | description
#
#   tier   safe    regenerates automatically; only costs a slower next run
#          review  reclaimable, but something is lost; confirm each one
#          manual  reported only; never deleted by these scripts
#   type   dir     delete the contents of each ;-separated path (relative to ~);
#                  @path means "the cache folders inside this Chromium/Electron
#                  data folder", see mc_expand_paths
#          cmd     handled by mc_clean_<id> in clean.sh
#          info    report only
#   busy   skip while this process is running (see mc_busy). A regex here cannot
#          contain |, the column separator: the Adobe entry spells out
#          Premiere, After Effects, Audition and Media Encoder with character classes.
#
# A target belongs in "safe" only if the tool that owns it rebuilds or downloads
# it again without the user doing anything.
# ---------------------------------------------------------------------------
mc_targets() {
  cat <<'TARGETS'
xcode-derived-data|safe|dir|Library/Developer/Xcode/DerivedData|Xcode|Xcode build products and indexes; rebuilt on the next build
xcode-previews|safe|dir|Library/Developer/Xcode/UserData/Previews|Xcode|SwiftUI preview data; rebuilt when previews run
xcode-device-support|safe|dir|Library/Developer/Xcode/iOS DeviceSupport;Library/Developer/Xcode/watchOS DeviceSupport;Library/Developer/Xcode/tvOS DeviceSupport;Library/Developer/Xcode/visionOS DeviceSupport|-|Symbols copied from connected devices; copied again on next connect
sim-caches|safe|dir|Library/Developer/CoreSimulator/Caches|-|Simulator shared caches; rebuilt on next simulator boot
sim-unavailable|safe|cmd|-|-|Simulators whose runtime is no longer installed
swiftpm-cache|safe|dir|Library/Caches/org.swift.swiftpm|-|Swift Package Manager download cache
carthage-cache|safe|dir|Library/Caches/org.carthage.CarthageKit|-|Carthage download cache
npm-cache|safe|dir|.npm/_cacache;.npm/_npx;.npm/_logs|-|npm download cache; packages are fetched again when needed
yarn-cache|safe|dir|Library/Caches/Yarn|-|Yarn download cache
pnpm-store|safe|cmd|Library/pnpm/store|-|pnpm store; prunes only packages no project references
pnpm-cache|safe|dir|Library/Caches/pnpm|-|pnpm registry metadata cache
bun-cache|safe|dir|.bun/install/cache|-|Bun download cache
deno-cache|safe|dir|Library/Caches/deno|-|Deno module and compile cache
node-tool-caches|safe|dir|Library/Caches/node-gyp;Library/Caches/electron;Library/Caches/electron-builder;Library/Caches/typescript|-|Node headers, Electron downloads and TypeScript typings fetched by build tools
pip-cache|safe|dir|Library/Caches/pip|-|pip download and wheel cache
uv-cache|safe|dir|.cache/uv|-|uv download and build cache
poetry-cache|safe|dir|Library/Caches/pypoetry/artifacts;Library/Caches/pypoetry/cache|-|Poetry download cache (its virtualenvs are kept)
precommit-cache|safe|dir|.cache/pre-commit|-|pre-commit hook environments; rebuilt on the next commit
homebrew-cache|safe|dir|Library/Caches/Homebrew|-|Homebrew downloaded bottles and installers
cocoapods-cache|safe|dir|Library/Caches/CocoaPods|-|CocoaPods spec and pod download cache
go-build-cache|safe|dir|Library/Caches/go-build|-|Go build cache
go-mod-cache|safe|cmd|go/pkg/mod|-|Go module downloads; fetched again on next build
gradle-cache|safe|dir|.gradle/caches|f:GradleDaemon=Gradle|Gradle dependency and build cache; next build downloads again
gradle-wrapper|safe|dir|.gradle/wrapper/dists|f:GradleDaemon=Gradle|Gradle versions downloaded by gradlew; fetched again when a project needs one
android-cache|safe|dir|.android/cache;.android/build-cache|-|Android SDK tool and build caches
cargo-cache|safe|dir|.cargo/registry/cache;.cargo/registry/src;.cargo/git/checkouts;.cargo/git/db|-|Cargo crate downloads; fetched again on next build
chrome-cache|safe|dir|Library/Caches/Google/Chrome;@Library/Application Support/Google/Chrome|Google Chrome|Chrome web and code cache (not history, logins or bookmarks)
edge-cache|safe|dir|Library/Caches/Microsoft Edge;@Library/Application Support/Microsoft Edge|Microsoft Edge|Edge web and code cache (not history, logins or bookmarks)
brave-cache|safe|dir|Library/Caches/BraveSoftware/Brave-Browser;@Library/Application Support/BraveSoftware/Brave-Browser|Brave Browser|Brave web and code cache (not history, logins or bookmarks)
arc-cache|safe|dir|Library/Caches/Arc;@Library/Application Support/Arc/User Data|Arc|Arc web and code cache (not history, logins or bookmarks)
firefox-cache|safe|dir|Library/Caches/Firefox|firefox=Firefox|Firefox web cache (not history, logins or bookmarks)
vscode-cache|safe|dir|@Library/Application Support/Code|f:Visual Studio Code.app/Contents/MacOS=Visual Studio Code|VS Code caches and logs (not settings, extensions or workspaces)
cursor-cache|safe|dir|@Library/Application Support/Cursor|f:Cursor.app/Contents/MacOS=Cursor|Cursor caches and logs (not settings, extensions or workspaces)
slack-cache|safe|dir|@Library/Application Support/Slack|f:Slack.app/Contents/MacOS=Slack|Slack caches and logs (not workspaces or logins)
discord-cache|safe|dir|@Library/Application Support/discord|f:Discord.app/Contents/MacOS=Discord|Discord caches and logs (not logins)
notion-cache|safe|dir|@Library/Application Support/Notion|f:Notion.app/Contents/MacOS=Notion|Notion caches and logs (not logins; offline pages sync again)
figma-cache|safe|dir|@Library/Application Support/Figma|f:Figma.app/Contents/MacOS=Figma|Figma caches and logs (not logins)
claude-desktop-cache|safe|dir|@Library/Application Support/Claude|f:Claude.app/Contents/MacOS=Claude|Claude desktop app caches and logs (not chats, settings or logins)
postman-cache|safe|dir|@Library/Application Support/Postman|f:Postman.app/Contents/MacOS=Postman|Postman caches and logs (not collections or logins)
obsidian-cache|safe|dir|@Library/Application Support/obsidian|f:Obsidian.app/Contents/MacOS=Obsidian|Obsidian app caches and logs (vaults are untouched)
adobe-media-cache|safe|dir|Library/Application Support/Adobe/Common/Media Cache Files;Library/Application Support/Adobe/Common/Media Cache;Library/Application Support/Adobe/Common/Peak Files|f:Adobe [PAM][rfue][etd][mei]=an Adobe video or audio app|Premiere, After Effects and Audition media cache; rebuilt when a project is opened
ios-updates|safe|dir|Library/iTunes/iPhone Software Updates;Library/iTunes/iPad Software Updates|-|Downloaded iOS and iPadOS installers; downloaded again if a restore needs one
old-logs|safe|cmd|Library/Logs|-|Log files in ~/Library/Logs older than 7 days
trash|review|dir|.Trash|-|Everything in the Trash; permanent
xcode-archives|review|dir|Library/Developer/Xcode/Archives|-|Xcode archives; holds dSYMs needed to symbolicate crashes of shipped builds
sim-data|review|cmd|Library/Developer/CoreSimulator/Devices|-|Apps and data inside every simulator (erase all content and settings)
playwright-browsers|review|dir|Library/Caches/ms-playwright|-|Playwright browsers; tests fail until 'npx playwright install' is run again
cypress-cache|review|dir|Library/Caches/Cypress|-|Cypress app binaries; restore with 'npx cypress install'
puppeteer-browsers|review|dir|.cache/puppeteer|-|Puppeteer browsers; restore with 'npx puppeteer browsers install'
maven-repo|review|dir|.m2/repository|-|Maven local repository; downloads again, but artifacts you built with 'mvn install' are lost
pub-cache|review|dir|.pub-cache/hosted;.pub-cache/git|-|Dart and Flutter packages; 'pub get' restores them, global tools need re-activating
sim-runtimes|manual|info|-|-|Installed simulator runtimes; several GB each
ai-models|manual|info|.ollama/models;.cache/huggingface/hub;.lmstudio/models;.cache/lm-studio/models|-|Local AI models (Ollama, Hugging Face, LM Studio)
runtime-versions|manual|info|.nvm/versions;.pyenv/versions;.rbenv/versions;.rustup/toolchains;.sdkman/candidates|-|Installed language versions (nvm, pyenv, rbenv, rustup, SDKMAN)
homebrew-old-versions|manual|info|-|-|Old versions of Homebrew packages
docker|manual|info|-|-|Docker images, containers and volumes
container-vms|manual|info|.colima;.orbstack;.lima;.local/share/containers|-|Colima, OrbStack, Lima and Podman virtual machines
music-libraries|manual|info|/Library/Application Support/GarageBand;/Library/Application Support/Logic;/Library/Audio/Apple Loops|-|GarageBand and Logic sound libraries
android-avd|manual|info|.android/avd|-|Android emulator devices
android-system-images|manual|info|Library/Android/sdk/system-images|-|Android emulator system images
ios-backups|manual|info|Library/Application Support/MobileSync/Backup|-|Local iPhone and iPad backups
tm-snapshots|manual|info|-|-|Time Machine local snapshots
TARGETS
}

# mc_target_line <id> -> the table line for that id (empty if unknown)
mc_target_line() {
  mc_targets | awk -F'|' -v id="$1" '$1 == id { print; exit }'
}

# Folders in ~/Library/Caches that already have a named target above.
mc_cache_is_covered() {
  case "$1" in
    Yarn | pip | Homebrew | CocoaPods | go-build | Google | Firefox) return 0 ;;
    org.swift.swiftpm | org.carthage.CarthageKit | pnpm | deno | node-gyp) return 0 ;;
    electron | electron-builder | typescript | pypoetry | ms-playwright | Cypress) return 0 ;;
    "Microsoft Edge" | BraveSoftware | Arc) return 0 ;;
  esac
  return 1
}

# mc_valid_cache_name <name> -> 0 when cache:<name> may be cleaned.
# One folder name directly inside ~/Library/Caches, never Apple's own caches,
# and never a "cache" folder known to hold things that are not cache
# (pypoetry keeps virtualenvs there; use the poetry-cache target instead).
# Compared in lower case: on a Mac's default file system COM.APPLE.Safari and
# Pypoetry open the very same folders.
mc_valid_cache_name() {
  mc_cache_name_syntax "$1" || return 1
  case "$(mc_lower "$1")" in
    com.apple.* | pypoetry) return 1 ;;
  esac
  return 0
}

# mc_cache_on_disk <name> -> 0 when ~/Library/Caches has an entry with exactly
# that name, byte for byte. A request is only accepted under the name the folder
# really has, so the checks above are always made against that name and never
# against another spelling the file system would have opened just the same.
mc_cache_on_disk() {
  local e
  for e in "$HOME_REAL/Library/Caches"/* "$HOME_REAL/Library/Caches"/.[!.]*; do
    if [ "${e##*/}" = "$1" ] && { [ -e "$e" ] || [ -L "$e" ]; }; then
      return 0
    fi
  done
  return 1
}

# mc_cache_name_syntax <name> -> 0 when it is one plain folder name
mc_cache_name_syntax() {
  case "$1" in
    "" | . | .. | */* | .* | *[[:cntrl:]]*) return 1 ;;
  esac
  return 0
}

# ---- sizes and notes for targets that are not a plain directory ------------

mc_size_old_logs() {
  local d="$HOME_REAL/Library/Logs"
  [ -d "$d" ] || {
    echo 0
    return 0
  }
  find "$d" -type f -mtime +7 -exec du -k {} + 2>/dev/null | awk '{ s += $1 } END { print s + 0 }'
}

mc_note_sim_unavailable() {
  local n
  mc_have_simctl || return 0
  n="$(mc_tool xcrun simctl list devices unavailable 2>/dev/null | grep -c -E '\([0-9A-Fa-f-]{36}\)')"
  [ "${n:-0}" -gt 0 ] && printf '%s unavailable simulator(s)' "$n"
  return 0
}

mc_size_sim_runtimes() {
  mc_have_simctl || {
    echo 0
    return 0
  }
  mc_tool xcrun simctl runtime list -j 2>/dev/null |
    awk -F: '/"sizeBytes"/ { gsub(/[^0-9]/, "", $2); s += $2 } END { printf "%d\n", s / 1024 }'
}

mc_note_homebrew_old_versions() {
  local line
  command -v brew >/dev/null 2>&1 || return 0
  line="$(mc_tool brew cleanup -n 2>/dev/null | grep -i 'would free' | tail -n 1 | sed 's/^==> //')"
  [ -n "$line" ] && printf "%s Run 'brew cleanup'." "$line"
  return 0
}

mc_note_docker() {
  command -v docker >/dev/null 2>&1 && printf "Docker found; measure with 'docker system df'"
  return 0
}

mc_note_tm_snapshots() {
  local n
  n="$(tmutil listlocalsnapshots / 2>/dev/null | grep -c 'com\.apple')"
  [ "${n:-0}" -gt 0 ] && printf '%s local snapshot(s); macOS frees these on its own when space runs low' "$n"
  return 0
}
