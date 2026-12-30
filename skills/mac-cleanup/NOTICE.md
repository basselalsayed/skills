# Notice

This skill is a fork of [jooyoungho/mac-cleanup-skill](https://github.com/jooyoungho/mac-cleanup-skill) at commit `c291889`, used under the MIT License. The upstream license text is in [LICENSE-UPSTREAM](LICENSE-UPSTREAM), unchanged.

The files here correspond to upstream's `skills/mac-cleanup/` folder, plus `tests/run.sh` and `LICENSE` (kept here as `LICENSE-UPSTREAM`) from the repository root.

## What this fork changed

| Change | Where | Idea from |
| --- | --- | --- |
| `--apply` runs only a list that a dry run showed in the last 30 minutes; one dry run allows one apply (exit 4 otherwise) | `lib.sh`, `clean.sh`, `trash.sh` | KyleNesium/upkeep, AvdLee/Xcode-Disk-Cleanup-Agent-Skill |
| Log of every `--apply` run in `~/.local/state/mac-cleanup/operations.log`; nothing is changed when it cannot be written (exit 3) | `lib.sh`, `clean.sh`, `trash.sh` | JubaKitiashvili/mac-storage-cleaner, tw93/Mole |
| Keep list in `~/.config/mac-cleanup/keep` for targets and paths the user never wants cleaned | `lib.sh`, `clean.sh`, `trash.sh`, `scan.sh` | JubaKitiashvili/mac-storage-cleaner, tw93/Mole |
| `trash.sh` refuses more than 25 items or 5 GB in one run without `--bulk` | `trash.sh` | JubaKitiashvili/mac-storage-cleaner, tw93/Mole |
| `trash.sh` refuses every top-level folder of the home directory, any folder with a git checkout anywhere in it, and names with control or text-direction characters | `trash.sh` | this fork |
| `suggest.sh` stays out of Documents, Downloads, Desktop, Movies, Music, Pictures and Public unless `--personal` is given | `suggest.sh` | the skill in tw93/Mole |
| `suggest.sh` lists git worktrees with size and branch, read from the files on disk without running git (report only) | `suggest.sh` | bholmesdev/skills |
| Fixes from a security review of this fork, most of them for behaviour inherited from upstream: protective name checks made case-insensitive; file names starting with `-` handled in `trash.sh`; `--root` confined to the home folder; newline in a browser profile name; strict keep-list syntax; tools run from `/` and their folders checked; atomic single-use previews; all-or-nothing apply on a wrong target name; stop when the log stops taking lines; control characters replaced in output; `~/.Trash` and volume checks. A second round: protected locations compared by identity on disk as well as by spelling; pnpm and go run only on their default folders; `cache:<name>` accepted only as the folder's exact name; exit 5 for an apply that only skipped; `CDPATH` cleared; home paths with pattern characters refused | all scripts | this fork |
| `clean.sh` sorts the request into cleanable and not before anything runs, so unknown, manual-only and kept targets are reported first | `clean.sh` | this fork |
| `SKILL.md` and `references/targets.md` updated for the above; an approval summary, a rule against working around a stop, and a rule against pruning Docker volumes added; non-English trigger phrases removed from the description | docs | this fork |
| `tests/run.sh` adjusted to the new layout and extended to cover the above | tests | this fork |

No code was copied from any of the projects named in the right-hand column. Only the ideas were taken, and each was written from scratch for this fork.
