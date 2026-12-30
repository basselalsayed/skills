---
name: mac-cleanup
description: Safely free up disk space on macOS. Scans caches, Xcode and simulator data, package-manager caches, browser and desktop-app caches, local AI models, the Trash, and finds large, duplicate, old or unused files, then cleans only what the user approves, always with a dry run first. Use when the user says their Mac is full or low on storage, asks to clear caches, DerivedData, simulators or node_modules, or wants to know what is safe to delete.
---

# mac-cleanup

Free disk space on a Mac without putting the user's data at risk. All deletion goes through the bundled scripts, which only accept targets from a fixed allowlist. Safe-tier targets are caches that macOS and developer tools rebuild on their own. Review-tier targets permanently delete things that may not come back, and each one needs its own explicit yes from the user. The user's own files only ever go to the Trash.

This is a fork of [jooyoungho/mac-cleanup-skill](https://github.com/jooyoungho/mac-cleanup-skill) (MIT; notice in [LICENSE-UPSTREAM](LICENSE-UPSTREAM), changes listed in [NOTICE.md](NOTICE.md)).

The scripts live in `scripts/` next to this file. Run them by absolute path. They need no installation and no sudo. They refuse to run when the path of the home folder contains `[`, `]`, `*`, `?`, `\` or a control character.

| Script | What it does | Changes anything? |
| --- | --- | --- |
| `scripts/scan.sh` | Sizes every known cleanup target, grouped by tier | No |
| `scripts/suggest.sh` | Lists large files, duplicates, stale build folders, hidden tool folders, unused apps and git worktrees; with `--personal` also installers, screen recordings and old downloads | No |
| `scripts/clean.sh` | Empties allowlisted cache folders. Four targets run a tool instead: `pnpm store prune`, `go clean -modcache`, `xcrun simctl delete unavailable`, `xcrun simctl erase all` | Only with `--apply`, after a dry run of the same list |
| `scripts/trash.sh` | Moves a file or folder to the Trash (recoverable) | Only with `--apply`, after a dry run of the same list |

## Rules

These hold for the whole session, whatever the user says about being in a hurry.

1. **Delete only through `clean.sh` and `trash.sh`.** Never run `rm`, `find -delete`, or `sudo` yourself, and never edit the scripts to widen what they accept. If the scripts refuse something, that refusal is the answer: tell the user why and, if they still want it gone, tell them how to remove it by hand.
2. **Dry run first, then ask.** Run `clean.sh` or `trash.sh` without `--apply`, show the user the approval summary below, and add `--apply` only after they say yes to that list. The scripts hold you to the first half: `--apply` exits with status 4 and changes nothing unless a dry run of exactly the same list ran in the last 30 minutes, and one dry run allows one apply. When you get status 4, run the dry run again and show the user the new result. That check only proves the list was printed. It cannot tell whether a person read it or agreed to it. Showing the list and getting the yes is your obligation, and no script will catch you skipping it.
3. **Approval covers what was shown.** A yes to the safe tier is not a yes to the review tier, and a yes to one file is not a yes to the folder it sits in.
4. **Never delete user content permanently.** Documents, downloads, projects, photos and apps go to the Trash through `trash.sh`, so the user can put them back. Only `clean.sh` deletes outright. Its safe-tier targets are regenerable caches. Its review-tier targets permanently delete things that may not come back: `trash` empties the Trash for good, `sim-data` erases every simulator's apps and data, `maven-repo` loses artifacts built with `mvn install`, and a `cache:<name>` can hold offline content. Each review-tier target needs its own explicit yes.
5. **Report what happened, not what was planned.** After cleaning, quote the freed-space line the script printed. If items were skipped, say which and why.
6. **Never work around a stop.** A refusal, a skipped target, a keep-list entry, an expired dry run or the bulk limit is not bypassed with `rm`, `find -delete`, `sudo`, `python` or any other tool, and not by editing the scripts, the keep list or the files in `~/.local/state/mac-cleanup`. Change the keep list only when the user asks you to.

### Approval summary

Before every `--apply`, show one row per target or path, taken from the dry run and [references/targets.md](references/targets.md), and wait for a yes to that table:

```
TARGET OR PATH             SIZE  WHAT IS LOST             HOW IT COMES BACK              PERMANENT OR TRASH
npm-cache                  1.2G  downloaded packages      the next npm install fetches   permanent
~/code/old/node_modules    800M  installed dependencies   npm install in ~/code/old      Trash
```

Write "does not come back" when that is the case. Leave nothing out to keep the table short.

## Workflow

### 1. Scan

Run `scripts/scan.sh`. It takes a few seconds and prints one line per target:

```
TIER        SIZE  TARGET                 WHAT
safe        4.1G  xcode-derived-data     Xcode build products and indexes; rebuilt on the next build
review      2.3G  xcode-archives         Xcode archives; holds dSYMs needed to symbolicate crashes ...
manual         -  docker                 Docker images, containers and volumes [Docker found; ...]
```

Show the result to the user as a short table in their language, largest first, grouped by tier. Explain each tier in one line:

- **safe**: caches that rebuild themselves. The only cost is a slower next build, install or page load.
- **review**: frees space but loses something (Trash contents, old Xcode archives, simulator app data, another app's cache). Ask about each one separately.
- **manual**: reported only. The scripts never delete these. Give the user the command or steps from [references/targets.md](references/targets.md) and let them decide. This tier is often where the most space is: local AI models, old language versions, Docker.

A note in square brackets matters. "X is running; quit it before cleaning" means `clean.sh` will skip that target until the app is closed. "cannot be measured without Full Disk Access" means the terminal lacks permission; offer the Finder route instead (for the Trash: right-click the Trash icon, Empty Trash). "kept by your keep list" means the user asked for that target to be left alone: `clean.sh` skips it and the totals leave it out, so do not offer it.

### 2. Ask what to clean

Ask the user which targets to clean. Offer "all safe targets" as the default choice, then the review targets one by one with what each costs. If the scan found very little, say so plainly and move on to step 4 rather than cleaning trivia.

### 3. Clean

```bash
scripts/clean.sh --all-safe                       # dry run of every safe target
scripts/clean.sh xcode-derived-data npm-cache     # dry run of chosen targets
scripts/clean.sh cache:com.spotify.client         # one app's folder in ~/Library/Caches
scripts/clean.sh --apply <same targets>           # delete, after the user approved the dry run
```

`clean.sh` accepts only target ids printed by `scan.sh` and `cache:<name>` entries. It never takes a path. A `cache:<name>` must be the folder's name exactly as `scan.sh` printed it, including upper and lower case; any other spelling is refused, even one macOS would open as the same folder. When a target is skipped because its app is running, ask the user to quit the app and run it again. Do not reach for `--force` unless the user asks for it knowing the app may misbehave until restarted. `--force` is part of the list: a dry run without it does not allow an apply with it.

An apply is all or nothing when the list is wrong: if one name is unknown or not allowed, or is a `cache:<name>` with no folder of exactly that name, `clean.sh --apply` deletes nothing and exits with status 1. Correct the list and start again from the dry run. The last lines of the output say how many targets were skipped, and "Nothing was removed." when that is the case; report those as they are. Status 5 means the apply ran but cleaned nothing because every target was skipped: tell the user that no space was freed, and why.

For `pnpm-store` and `go-mod-cache` the script asks the tool where its folder is and shows it in the dry run. It runs the tool only when that is the tool's default folder: `~/go/pkg/mod` for go, and `~/Library/pnpm/store`, `~/.local/share/pnpm/store` or `~/.pnpm-store` for pnpm. When the tool reports any other folder, the target is skipped and the run exits with status 1, the dry run included. It is also skipped when the folder is a symlink or on the keep list. That skip is not yours to get around by running the tool yourself; tell the user the folder is in a non-default place and give them the command.

### 4. Suggest files the user may not need

When the caches are not enough, or the user asks what else they could remove, run `scripts/suggest.sh`. It can take a minute on a large home folder.

It reports large files, duplicate files, build folders in projects nobody has touched for 90 days, the biggest hidden tool folders, apps not opened for 180 days, and git worktrees. Useful options: `--min-size 200` (MB), `--dup-min-size 20`, `--days 180`, `--root ~/Projects`. `--root` must be the home folder or a folder inside it, and is refused for `~/Library` and for dot-folders such as `~/.ssh`.

Without `--personal` it never opens Documents, Downloads, Desktop, Movies, Music, Pictures or Public, and it leaves out the installer, screenshot and old-download sections. Ask the user before adding `--personal`, and say that macOS may then ask them to let the terminal read those folders. Until they agree, do not list, search or measure those folders by any other means (`ls`, `find`, `du`, `mdfind`).

These are guesses from sizes and dates. Present them as candidates, not as junk:

- Group them by kind and lead with the biggest wins.
- Never recommend removing something only because it is large or old. Say what it appears to be and let the user judge. If you cannot tell what a file is, say that.
- Build and dependency folders (`node_modules`, `.venv`, `target`, `Pods`, `build`) are the safest picks: they come back with one install or build command. Name that command.
- For duplicates, ask which copy to keep; never choose for the user. Copies made in Finder can share storage with the original, so say that the saving is an upper bound.
- The hidden-folder list is there to explain where space went. Never trash one of those folders. Point to the matching `clean.sh` target or the tool's own cleanup command instead.
- For apps, tell the user to uninstall the app themselves (drag it to the Trash, or use the vendor's uninstaller). Do not trash application bundles for them.
- Large files inside hidden tool folders (for example `~/.ollama` or `~/.cache/huggingface`) should be removed with that tool's own command, not by hand.
- Git worktrees are manual tier. The script reports size and branch only: it never runs git, so it does not know whether a worktree has uncommitted work. Tell the user that, ask them to run `git status` in the worktree, and give them `git worktree remove <path>` to run from the main checkout. Do not run git in those folders yourself to find out. Uncommitted work in a removed worktree is gone. Never trash a worktree or a repository; `trash.sh` refuses both.

### 5. Move approved items to the Trash

```bash
scripts/trash.sh <path>...                   # dry run
scripts/trash.sh --apply <path>...           # move to the Trash
scripts/trash.sh --apply --bulk <path>...    # the same, for more than 25 items or more than 5 GB
```

Pass only the exact paths the user approved. The first run may show a macOS prompt asking to let the terminal control Finder; that is what gives the items a working "Put Back". Remind the user that space is freed only when they empty the Trash, and that emptying is their call.

`trash.sh` refuses anything outside the home folder, anything in `~/Library` or a dot-folder, every top-level folder of the home directory (`~/Documents`, `~/code` and the like; pass what is inside instead), any folder that is a git repository or worktree or has one anywhere below it, and anything the keep list protects. When `~/.Trash` is a symlink, is not a folder or belongs to another user, the dry run still lists the items and prints a warning, and `--apply` moves nothing and exits with status 1. The dry run says when a list is over the bulk limit. Add `--bulk` only after the user has seen the whole list and agreed to all of it.

### 6. Report

Finish with: free space before and after (from the `clean.sh` output), what was cleaned, what was moved to the Trash and is still recoverable, what was skipped and why, any manual-tier items worth their attention, and the log path the scripts printed.

## Keep list and log

`~/.config/mac-cleanup/keep` lists what the user never wants cleaned, one entry per line. A line starting with `#` is a comment; a comment cannot follow an entry on the same line.

```
# a clean target, by its id from scan.sh
xcode-archives
cache:com.spotify.client
# a path: it and everything under it
~/code/client-project
```

A target entry makes `clean.sh` skip that target. A path entry makes `trash.sh` refuse that path, anything under it and any folder that contains it, and makes `clean.sh` skip a target that would empty it. Every line must be a target id that `scan.sh` prints, `cache:<name>`, or a path starting with `~/` or `/` written without `.`, `..` or `//`. A line that is anything else stops all of `scan.sh`, `clean.sh` and `trash.sh` with a message naming the line, because a line that is not understood would protect nothing. That includes a path with ` #` (a space, then `#`) in it: a folder with such a name cannot be put on the keep list, so keep its parent folder instead.

A path that exists is matched by what it is on disk, so every spelling macOS accepts for it is covered. A path that does not exist yet only gets a warning ("does not exist, so it protects nothing yet"), and until it exists it is matched by spelling alone, ignoring case for the letters A to Z only. Pass that warning on to the user: it is usually a typo.

When the user says "always keep X" or "never touch X", add a line for it (create the file if it does not exist) and tell them you did. Never remove or change a line unless the user asks. If the file is a symlink, cannot be read or has a line the scripts reject, the scripts stop; tell the user rather than fixing it yourself.

Every `--apply` run is written to `~/.local/state/mac-cleanup/operations.log`: the command, each target or path that was cleaned or moved with its size, and each skip or refusal with the reason. If the log cannot be written the scripts exit with status 3 and change nothing; if it stops taking lines part-way through a run, they stop there and say what had already been done. A dry run writes nothing to the log, but it does create that folder and leaves a small record of the list it showed in `previews/`. Read the log when the user asks what was removed and when.

## Exit status

| Status | Meaning |
| --- | --- |
| 0 | The run finished. `clean.sh` may still have skipped some targets (a running app, a kept target, a symlinked folder, a tool that failed); the output says which. |
| 1 | Something was refused or failed. `clean.sh`: a name in the list is unknown, not allowed or has no folder of exactly that name (an apply then deletes nothing), or a tool's folder is not its default one or does not pass the folder checks. `trash.sh`: a path was refused or could not be moved, or `~/.Trash` is unusable on `--apply`. `suggest.sh`: `--root` was refused. Any script: an option it does not accept, a keep list it rejects, or a place it will not run (as root, not on macOS, a home folder it does not accept). A dry run exits 1 for the same reasons, except that an unusable `~/.Trash` is only a warning there. |
| 2 | No target or path was given, so the usage text was printed (`clean.sh`, `trash.sh`), or the script could not load `lib.sh`. |
| 3 | `--apply` only: the log cannot be written. Nothing was changed, or the run stopped part-way and said what had been done. |
| 4 | `--apply` only: no dry run of exactly this list in the last 30 minutes, or (`trash.sh`) the list is over the bulk limit without `--bulk`. Nothing was changed. |
| 5 | `clean.sh --apply` only: the run went ahead and every target was skipped, so nothing was cleaned. |

## What is off limits

`clean.sh` and `trash.sh` enforce these, and you should not look for a way around them:

- Anything outside the user's home folder, and anything that needs sudo.
- `~/Library` apart from the allowlisted caches: no Containers, Group Containers, Preferences, Keychains, Mail, Messages or Photos data. Inside `Application Support`, only the named cache folders of the listed apps (`Cache`, `Code Cache`, `GPUCache` and the like), never an app's settings, logins or databases.
- Apple's own caches (`com.apple.*`) and system temp folders under `/private/var`.
- Symlinks: a cache folder that is a symlink, or reached through one, is skipped rather than followed.
- AI models, language versions, iPhone backups, Docker data, simulator runtimes, Android images and Time Machine snapshots: report and explain only.
- Git repositories and worktrees, top-level folders of the home directory, and everything on the keep list.

One more limit is yours alone, because no script stands in the way: never prune Docker volumes. Do not run `docker volume prune`, `docker system prune --volumes` or the same in another container tool, even when the user asks you to free Docker space. Volumes hold database data that may exist nowhere else. Give the user the command, say what it destroys, and let them run it.

For the full target list, what each one costs, and the manual commands, read [references/targets.md](references/targets.md).
