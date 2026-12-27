---
name: docs-features
description: "Feature registry and decision docs under docs/: a master list of built and planned features (docs/features/README.md) with one doc per feature split into Current behaviour and Proposed changes, MADR 4.0 ADRs in docs/adr/, technical designs in docs/technical-design/, runbooks, research and project principles. Converts every approved plan into these docs before implementation. Use when the user approves a plan, when planning or shipping a feature, when changing a decision, when asked what exists or is planned, or to set up docs/ in a new or existing repo. Can also be wired into Greptile reviews. Triggers on: approved plan, feature registry, feature doc, requirement, scenario, ADR, MADR, technical design, runbook, principles, built, shipped, evidence, check-docs, init docs."
allowed-tools:
  - Read
  - Edit
  - Write
  - Bash
  - Glob
  - Grep
---

# Docs: features, decisions, technical designs

`docs/` is the record of what a project is and why. Plans are inputs; once
approved they are converted into these docs and stop being the record.

| Path | Holds |
| --- | --- |
| `docs/README.md` | Map: what lives where, who reads what |
| `docs/principles.md` | Invariants and non-goals; read before planning any feature |
| `docs/features/README.md` | The registry: one row per feature, grouped by product area |
| `docs/features/<slug>.md` | One feature: Current behaviour / Proposed changes |
| `docs/adr/` | MADR 4.0 decision records and their index |
| `docs/technical-design/` | How each part of the system works, with a status |
| `docs/runbooks/` | Setup, deployment, release and incident steps |
| `docs/research/` | Dated findings; evidence, not rules |
| `docs/migration/` | Ledgers for absorbed plans |
| `CONTEXT.md` (repo root) | Glossary, if the project has one; written by domain-modelling skills |

There is one layout. Every project uses all of it; none adopts a subset. UX and
visual design do not belong in `technical-design/`.

## First use (run before the task)

1. Collect guidance-file candidates at the repo root: `AGENTS.md`, `CLAUDE.md`
   and `.claude/CLAUDE.md`, plus any other agent file the user names (for
   example `GEMINI.md`, `.cursor/rules/`, `.github/copilot-instructions.md`).
   Files joined by a symlink or an import (`@AGENTS.md`) count as one target:
   the file that holds the text. Separate files are separate targets even when
   their text is identical. Always edit the resolved target; never replace a
   symlink with a file.
2. If the marker `<!-- docs-features -->` is present in **any** standard candidate
   (`AGENTS.md`, `CLAUDE.md`, `.claude/CLAUDE.md`), continue with the task and
   ask nothing. If another existing standard candidate neither has the marker
   nor is joined to one that does, say so in one line: agents that read
   only that file miss these rules, and an import fixes it.
3. Otherwise ask once per skill per session: "Where should the `docs-features`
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
   [references/agents-md-section.md](references/agents-md-section.md). In the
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
   copying are independent): **init** when `docs/features/README.md` is
   absent. Copy [assets/docs/](assets/docs/) into `docs/`, **creating only
   missing files**. List every file skipped because it already exists, then
   run `scripts/check-docs.mjs` from the project root. If `docs/` already held
   other docs, or uses an older version of this layout, the check fails until
   they are moved: agree the plan in
   [references/migrating.md](references/migrating.md) with the user first.

## Registry upkeep and lifecycle

Details and templates: [references/feature-format.md](references/feature-format.md).

- Every feature has a registry row and a feature doc with matching ID and
  status. Statuses: `planned`, `in-progress`, `built`, `deferred`, `dropped`.
- `built` requires an `Evidence:` line (test name, CI job or commit). Verify
  against the repo; never mark from the plan alone.
- A feature doc has `## Current behaviour` (built and verified) and
  `## Proposed changes` (approved, not yet shipped). Requirements are
  `#### Requirement:` with a `SHALL` sentence and at least one
  `##### Scenario:` (`WHEN … THEN …`).
- An approved plan that modifies a built feature adds a
  `### Change: <slug> (approved DD-MM-YYYY)` block under Proposed. The
  executor merges it into Current only when the verifier confirms the ship,
  then deletes the block and names the feature ID in the changelog entry.
- Significant decisions get a MADR ADR; a change to an existing decision
  **amends or supersedes** that ADR
  ([references/adr-madr.md](references/adr-madr.md)).

## Plan conversion

Triggered when the user approves a plan from any skill. Conversion is its own
commit, before the first implementation commit.

1. Registry row per feature introduced or changed, `Depends on` filled.
2. A `### Change:` block under Proposed changes in each affected feature doc.
3. A MADR ADR only for significant new decisions; amend/supersede existing
   ADRs otherwise.
4. A `docs/technical-design/<slug>.md` per technical design section.
5. A todo per deferred item or open question (follow `docs-todo`).
6. The conversion commit's changelog entry lists the IDs created (follow
   `docs-changelog`).

When the plan's last change ships, delete the committed plan file in that PR;
ask before deleting an untracked one.

Proportionality: a plan touching one feature produces one change block and no
new ADR unless a decision changed. Full procedure:
[references/plan-conversion.md](references/plan-conversion.md).

## Conflicts between sources

When the plan, docs, ADRs and code disagree, apply the precedence policy and
record the outcome in the ledger:
[references/precedence-and-ledger.md](references/precedence-and-ledger.md).

## Check

`scripts/check-docs.mjs [<root>]` takes the project root (the directory that
contains `docs/`; default: the current directory) and reads `<root>/docs` plus
`AGENTS.md`, `CLAUDE.md` and `.claude/CLAUDE.md`. It verifies: links resolve
(incl. ledger destinations and anchors); registry rows ⇄ feature files with
matching ID and status; unique IDs; `built` rows have Evidence; ADR files ⇄
index with MADR frontmatter and headings (Confirmation when accepted);
technical designs have a status matching their index; every page is in its
folder's index and every folder in the `docs/README.md` map; todos linked from
somewhere; statuses from the vocabulary; every Requirement has a
Scenario. It exits 0 when clean, 1 with `file:line` on problems, 2 on bad
usage; `--self-test` runs its fixtures. Run it before every docs commit.

Projects vendor the skill so CI can call it
(`npx skills add basselalsayed/skills --skill docs-features -a claude-code`,
then `"check:docs": "node .agents/skills/docs-features/scripts/check-docs.mjs"`).

## Reference index

| Concern | Reference |
| --- | --- |
| Registry rows, feature doc format, lifecycle | [references/feature-format.md](references/feature-format.md) |
| ADR format and rules | [references/adr-madr.md](references/adr-madr.md) |
| Having Greptile review PRs against the ADRs | [references/greptile.md](references/greptile.md) |
| Converting an approved plan | [references/plan-conversion.md](references/plan-conversion.md) |
| Moving an existing project, or an older layout, to this standard | [references/migrating.md](references/migrating.md) |
| Precedence policy and migration ledger | [references/precedence-and-ledger.md](references/precedence-and-ledger.md) |
| The AGENTS.md section | [references/agents-md-section.md](references/agents-md-section.md) |
