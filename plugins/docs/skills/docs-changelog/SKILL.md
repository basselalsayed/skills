---
name: docs-changelog
description: "Engineering journal under docs/changelog/: one file per branch (YYYY-MM-DD-<branch>.md) saying why the change was made, with every in-scope commit listed in it by the commit itself. Use whenever you are about to commit in a repo with docs/changelog/, when amending or rebasing commits, when setting up or fixing the changelog CI check, or when the user asks what changed and why. Triggers on: commit, changelog, journal, check-changelog, activation boundary, rebase, amend, revert."
allowed-tools:
  - Read
  - Edit
  - Write
  - Bash
  - Glob
  - Grep
---

# Docs: changelog

`docs/changelog/` is an engineering journal by explicit preference: one file per
branch that says why the change was made, listing every development commit. It is
**not** a curated release changelog in the Keep-a-Changelog sense.

## First use (run before the task)

1. Collect guidance-file candidates at the repo root: `AGENTS.md`, `CLAUDE.md`
   and `.claude/CLAUDE.md`, plus any other agent file the user names (for
   example `GEMINI.md`, `.cursor/rules/`, `.github/copilot-instructions.md`).
   Files joined by a symlink or an import (`@AGENTS.md`) count as one target:
   the file that holds the text. Separate files are separate targets even when
   their text is identical. Always edit the resolved target; never replace a
   symlink with a file.
2. If the marker `<!-- docs-changelog -->` is present in **any** standard candidate
   (`AGENTS.md`, `CLAUDE.md`, `.claude/CLAUDE.md`), continue with the task and
   ask nothing. If another existing standard candidate neither has the marker
   nor is joined to one that does, say so in one line: agents that read
   only that file miss these rules, and an import fixes it.
3. Otherwise ask once per skill per session: "Where should the `docs-changelog`
   pointer go?" Use `AskUserQuestion` when the host provides it; otherwise ask
   in one plain sentence listing the same choices and wait. Offer the choices
   for what exists, first one recommended, plus `Others` (the user names paths
   in free text) and `Not now`:

   | Standard candidates | Choices |
   | --- | --- |
   | None | Create `AGENTS.md` |
   | One target | That file |
   | `CLAUDE.md` and a separate `.claude/CLAUDE.md`, no `AGENTS.md` | `CLAUDE.md` · `.claude/CLAUDE.md` (Claude Code reads both) |
   | `AGENTS.md` and a separate `CLAUDE.md` or `.claude/CLAUDE.md` | `AGENTS.md`, imported by the Claude file · Both files |

   Never create a Claude file with its own rules beside a lone `AGENTS.md`: by
   default Claude Code
   reads `AGENTS.md` only when the project has no `CLAUDE.md`,
   `.claude/CLAUDE.md` or `CLAUDE.local.md`
   ([docs](https://code.claude.com/docs/en/memory#agents-md)). If a
   `CLAUDE.local.md` exists, or the project must support Claude Code before
   2.1.277, offer a `CLAUDE.md` that contains only `@AGENTS.md`.
4. On insert, for every selected target: follow
   [references/agents-md-row.md](references/agents-md-row.md). In the
   resolved target file (created if it does not exist), create the
   `<!-- docs-skills:start -->`…`<!-- docs-skills:end -->` section if absent,
   then add this skill's marker and rows inside it. Never insert twice into
   one file. For the import choice, insert into `AGENTS.md` and add an
   `@AGENTS.md` line to `CLAUDE.md` (`@../AGENTS.md` from `.claude/CLAUDE.md`),
   outside any code block. The import loads all of `AGENTS.md`, so list any
   text the two files repeat or contradict, and change it only if the user
   agrees.
5. On *Not now*: leave every guidance file untouched, say so once and
   continue; ask again only in a new session. Users who never want it add the
   marker by hand.
6. Always, whatever happened in steps 2–5 (pointer consent and template
   copying are independent): if `docs/changelog/README.md` is absent, copy
   [assets/docs/changelog/README.md](assets/docs/changelog/README.md) there
   (create only; never overwrite) and tell the user to fill in the activation
   SHA after the first commit that follows this convention.

## File format

One file per branch: `docs/changelog/YYYY-MM-DD-<branch>.md`. The date is the day
the branch started, written year first so files sort by date. `<branch>` is the
branch name or a short slug, in lower case with `-` for `/`.

```markdown
# <What the branch does, in plain words>
- PR: #49 · Refs: F-104, ADR-0007, todo flaky-ci

Why this was needed and what is different now, in one to four sentences.

**Watch out:** follow-up steps, risks or surprises. Leave out if none.

## Commits
- <commit subject, verbatim>
- <commit subject, verbatim>
```

The `- PR: … · Refs: …` line is optional. Add the PR number once it exists, with
the next commit; do not make a commit only for that. `Refs` names feature IDs,
ADR numbers and todo slugs as plain text, not links.

The summary is for what the diff and `git log` do not show: the reason, the
effect and the catch. Do not restate the commit list.

## Per-commit procedure

1. Settle the commit subject first.
2. On the branch's first commit, create the file with a title and summary. If the
   branch already has a file (`git diff --name-only <base>...HEAD --
   docs/changelog`), use that one.
3. Add `- <subject>` at the end of `## Commits`. When the commit changes what the
   branch does or why, update the summary, and `Refs` for any feature, ADR or
   todo it creates, changes or closes.
4. `git add` the file together with the change, in the **same** commit.
5. `fixup!`, `squash!` and `amend!` commits need no line when their target is
   listed. For a revert, the summary says what it undoes.
6. After a rebase or amend that changes a subject, update its line in that same
   commit; the checker verifies the final commits as they are.

A new branch gets a new file, even when it continues earlier work. Never add to a
file that is already merged.

## Policy (recorded in `docs/changelog/README.md`)

- **Activation boundary:** the first commit that follows the convention; its
  SHA is recorded in the README. Commits before it are never checked.
- **Scope:** development commits as they appear in a PR. Merge commits,
  squash-merge commits created by GitHub on `main`, and commits authored by
  `renovate[bot]` are exempt.
- **Entry rule:** each in-scope commit adds, in its own diff, a `- <subject>`
  line equal to its subject. At the end of the range that line is under
  `## Commits` in a branch file that has a title and a summary.

## Moving from day-files

Projects that used one `DD-MM-YYYY.md` file per day switch like this:

1. Leave the old files as they are. They stay readable, and both checkers
   ignore them.
2. Replace `docs/changelog/README.md` with the
   [template](assets/docs/changelog/README.md), and add this branch's file, in
   one commit.
3. In the next commit, record the first one's SHA as the activation boundary.
   Branches started before it only need to merge the updated `main`; their
   commits are then exempt. Squash and rebase merges replace that SHA, so in
   those projects record the new one from `main` right after merging. Until it
   resolves, the checker warns and also checks the older branches.
4. Remove a `merge=union` rule for the day-files from `.gitattributes`.

## Checker

`scripts/check-changelog.mjs <base>..<head>` verifies every in-scope commit in
the range; `scripts/check-changelog.mjs --self-test` builds fixture repos
(ordinary, merge, squash, fixup, reword, revert, bot, pre-boundary) in a temp
dir and asserts pass/fail. Run it before pushing.

Projects call the vendored copy (`npx skills add basselalsayed/skills --skill
docs-changelog -a claude-code`), e.g. a `package.json` script
`"check:changelog": "node .agents/skills/docs-changelog/scripts/check-changelog.mjs"`.
A plugin-cache install is for personal use; CI needs the vendored path. CI
passes these ranges and checks out with `fetch-depth: 0`:

| Event | Range |
| --- | --- |
| `pull_request` | `${{ github.event.pull_request.base.sha }}..${{ github.event.pull_request.head.sha }}` |
| `push` | `${{ github.event.before }}..${{ github.sha }}` (skip when `before` is all zeros) |
