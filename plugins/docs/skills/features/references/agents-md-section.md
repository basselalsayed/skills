# AGENTS.md section for the `bsas-docs` skills

All `bsas-docs` skills share one section in the guidance file, between
`<!-- docs-skills:start -->` and `<!-- docs-skills:end -->`. Each skill owns a
marker line (`<!-- docs-<name> -->`) and the row(s) under it. With all three
skills inserted, the section is exactly:

```markdown
<!-- docs-skills:start -->
## Docs
Conventions for `docs/` come from the `bsas-docs` skills (vendored under `.agents/skills/`). Read `docs/README.md` for the map.
| Need | Read | Rule |
| --- | --- | --- |
<!-- docs-features -->
| Project invariants | `docs/principles.md` | Read before planning any feature |
| What exists / is planned | `docs/features/README.md` | Row → feature doc → only the linked ADR/technical design. "Current behaviour" is what ships; "Proposed changes" is approved work. Update on ship with evidence. Follow the `features` skill |
| Why something was decided | `docs/adr/README.md` | Significant decisions get a MADR ADR; amend or supersede rather than duplicate |
| How a part of the system works | `docs/technical-design/README.md` | One file per part, linked from a feature doc. `proposed` ones are not approved yet |
| How to set up, deploy or operate it | `docs/runbooks/README.md` | Fix the runbook in the PR that changes what it describes |
| What a term means | `CONTEXT.md` | If present, use its words |
| An approved plan | the plan file | Convert into docs before implementation (features, ADRs, technical designs, todos). The plan file is not the record. Follow the `features` skill |
<!-- docs-changelog -->
| What changed and why | `docs/changelog/YYYY-MM-DD-<branch>.md` | One file per branch. EVERY in-scope commit adds its line, staged in the same commit. Follow the `changelog` skill |
<!-- docs-todo -->
| Deferred work | `docs/todos/` | Deferred features/fixes become a committed file; delete when shipped. Follow the `todo` skill |
<!-- docs-skills:end -->
```

## Section skeleton (create only if `<!-- docs-skills:start -->` is absent)

Place it at the end of the file, separated by one blank line:

```markdown
<!-- docs-skills:start -->
## Docs
Conventions for `docs/` come from the `bsas-docs` skills (vendored under `.agents/skills/`). Read `docs/README.md` for the map.
| Need | Read | Rule |
| --- | --- | --- |
<!-- docs-skills:end -->
```

## This skill's block

The `<!-- docs-features -->` marker and the seven rows under it in the full
section above.

## Placement

Blocks keep a fixed order inside the section: `docs-features`,
`docs-changelog`, `docs-todo`. This block is first: insert it immediately
after the table head (`| --- | --- | --- |`). If `<!-- docs-features -->`
already exists, change nothing unless its rows differ from the ones above; then
update them. The section stays at most 20 lines.
