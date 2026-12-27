---
name: docs-todo
description: "Deferred work as committed files under docs/todos/: one Markdown file per deferred feature, fix or open question, linked from the doc that defers it, and deleted by the commit that ships it. Use when deferring anything, recording an open question, picking up or finishing deferred work, or cleaning stale todos. Triggers on: todo, defer, deferred, follow-up, later, open question, backlog, docs/todos."
allowed-tools:
  - Read
  - Edit
  - Write
  - Bash
  - Glob
  - Grep
---

# Docs: todos

Deferred work lives in the repo, not in chat or in a plan file: one file per
item under `docs/todos/`, deleted when the work ships.

## First use (run before the task)

1. Collect guidance-file candidates at the repo root: `AGENTS.md`, `CLAUDE.md`
   and `.claude/CLAUDE.md`, plus any other agent file the user names (for
   example `GEMINI.md`, `.cursor/rules/`, `.github/copilot-instructions.md`).
   Files joined by a symlink or an import (`@AGENTS.md`) count as one target:
   the file that holds the text. Separate files are separate targets even when
   their text is identical. Always edit the resolved target; never replace a
   symlink with a file.
2. If the marker `<!-- docs-todo -->` is present in **any** standard candidate
   (`AGENTS.md`, `CLAUDE.md`, `.claude/CLAUDE.md`), continue with the task and
   ask nothing. If another existing standard candidate neither has the marker
   nor is joined to one that does, say so in one line: agents that read
   only that file miss these rules, and an import fixes it.
3. Otherwise ask once per skill per session: "Where should the `docs-todo`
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
   copying are independent): if `docs/todos/README.md` is absent, copy
   [assets/docs/todos/README.md](assets/docs/todos/README.md) there (create
   only; never overwrite).

## File format

`docs/todos/<slug>.md`, slug in kebab-case naming the work:

```markdown
# <title>
- Created: DD-MM-YYYY · Origin: F-104 / ADR-0007 / commit abc123
- Why deferred: ...
## What to do
```

`Origin` names whatever deferred it: a feature ID, an ADR, a technical design, a
plan section or a commit. `What to do` is concrete enough for someone else to
pick up.

## Rules

1. **One file per item.** Do not batch unrelated work into one todo.
2. **Linked from somewhere.** The doc that defers the work links the todo: a
   feature doc's `Deferred:` header line or `## Open questions`, an ADR, or a
   technical design. An unlinked todo fails `check-docs` (from `docs-features`).
3. **Deleted on ship.** The commit that ships the work deletes the file,
   removes live links to it from feature docs and other docs, and names the
   slug in its changelog entry as plain text. `check-docs` fails on a
   dangling link.
