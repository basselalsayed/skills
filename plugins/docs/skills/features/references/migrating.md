# Moving a project to this standard

For a project with its own docs, or one on an older version of this layout.
Agree the plan with the user first, then work in reviewable PRs. Turn on the CI
check in the last one; until then `check-docs` output is the remaining work.

## Where things go

| Existing material | Goes to |
| --- | --- |
| Plan or spec, not shipped | Converted ([plan-conversion.md](plan-conversion.md)) |
| Plan or spec, shipped | Its lasting content becomes features, ADRs and technical designs; a ledger row records where; then the file is deleted |
| "How it works" or architecture doc | `technical-design/`, after checking it against the code |
| "Why we chose X", rejected ideas | `adr/` |
| Setup, deployment, release, incident steps | `runbooks/` |
| Comparisons, benchmarks, spikes | `research/`, with their date |
| Glossary | `CONTEXT.md` at the repo root |
| Deferred work | `todos/`, one per file; delete those already shipped |
| Prototypes and generated files | Out of `docs/`, unless a doc links to them |
| Anything else that lasts | Its own folder, with a row in the `docs/README.md` map |

## Order for a project with its own docs

1. **Inventory.** List every file with its destination from the table. Show the
   list to the user before moving or deleting anything.
2. **Layout.** Copy the templates, move files with `git mv`, and fix links,
   including those from code, CI and guidance files.
3. **Registry.** Build it from the code, not from old plans. Mark a feature
   `built` only with evidence.
4. **Decisions.** Extract ADRs ([adr-madr.md](adr-madr.md)). Skip or supersede
   those the code has reversed.
5. **Todos.** Link each to the feature, ADR or technical design it belongs to.
6. **Plans.** Fill one ledger per absorbed plan
   ([precedence-and-ledger.md](precedence-and-ledger.md)), then delete the plan
   under the rules in [plan-conversion.md](plan-conversion.md#deleting-the-plan).
7. **Enforcement.** Remove project skills that these replace, vendor the
   `bsas-docs` skills, add both checks to CI, and update the guidance files.

## From version 0.x of the docs plugin (now `bsas-docs`)

Update the vendored `bsas-docs` skills in the same PR, since CI runs their checks.

1. `git mv docs/design docs/technical-design` and fix links. The check does not
   see mentions in code, `CONTEXT.md` or config, so find them with
   `git grep docs/design`. Add a `- Status:` line to each file and a `Status`
   column to the index.
2. Add the `Decision` and `Applies to` columns to `docs/adr/README.md`.
3. Add `README.md` indexes to `runbooks/` and `research/` if those exist, and
   list everything directly under `docs/` in `docs/README.md`.
4. Group the registry by product area. IDs stay as they are; `Phase` in feature
   docs and the `Plan tasks` column are optional.
5. Move the changelog to one file per branch: see "Moving from day-files" in the
   `changelog` skill.
6. Every file in `docs/migration/` needs the four-column table in
   [precedence-and-ledger.md](precedence-and-ledger.md). Convert ledgers that
   differ; ask before deleting a closed one.
7. Replace the blocks inside `<!-- docs-skills:start -->` in the guidance file
   with the current ones ([agents-md-section.md](agents-md-section.md)).

## From the `docs-` skill names

The skills used to be `docs-changelog`, `docs-features` and `docs-todo`. In a
project that vendors them, do this in one PR:

1. Add `changelog`, `features` and `todo` with `npx skills add`, and remove the
   three old folders and their lockfile entries.
2. Point CI and `package.json` at the new paths, for example
   `.agents/skills/changelog/scripts/check-changelog.mjs`. Find the rest with
   `git grep -nE 'docs-(changelog|features|todo)'`.
3. Update the rows in the guidance file. Keep the `<!-- docs-… -->` markers: the
   skills still look for them.
