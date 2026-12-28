# Feature registry and feature docs

## Registry: `docs/features/README.md`

One table per product area (Chat, Billing, Sign-in) plus the non-goals. Humans track status here; agents read
the row, then the linked feature doc, then only the ADR and technical design
sections it links.

```markdown
# Features
Humans track status here; agents read the row, then the linked feature doc, then only the ADR/technical design sections it links.
Status: planned | in-progress | built (needs Evidence) | deferred (links a todo) | dropped

## Engineering
| ID | Feature | Status | Requirement (one line) | Depends on | Docs |
| --- | --- | --- | --- | --- | --- |
| F-001 | Repo, CI and lint gate | in-progress | CI runs fmt, lint and the layer checks; seeded violations fail | — | [spec](repo-ci-gate.md) · ADR-0005 |

## Non-goals (never build)
- ...
```

Row rules:

- Group by what the product does, not by when it was built. Work with no user
  of its own goes under an area such as Engineering.
- `ID` is `F-NNN`: the next free number, stable, never reused. Moving a feature
  to another area does not change it.
- `Status` is one of `planned`, `in-progress`, `built`, `deferred`, `dropped`.
  `deferred` links a `docs/todos/` file. `built` requires an `Evidence:` line
  in the feature doc.
- `Depends on` lists feature IDs, or `—`.
- `Docs` has at least one link; the first is the feature doc.
- An optional `Plan tasks` column keeps the source plan's task IDs as aliases;
  a task ID appears in exactly one row.
- Verify status against the repo before writing it: code wins over the plan.

## Feature doc: `docs/features/<slug>.md`

```markdown
# F-104: Worker badge
- Status: planned · Depends on: F-101, F-112
- Evidence: (required when built: test name / CI job / commit)
- Decisions: ADR-0001 · Technical design: [worker-badge](../technical-design/worker-badge.md) · Deferred: [slug](../todos/slug.md)

## Current behaviour
(empty until built; then the verified contract, as Requirement/Scenario blocks)

## Proposed changes
### Change: initial (approved 23-10-2026, <source plan>)
#### Requirement: Redacted proof only
The app SHALL upload only the on-device redacted crop and coarse fields.
##### Scenario: screenshot contains a name
WHEN the OCR pass finds a name field THEN the redaction preview masks it before upload is enabled.

## Non-goals
## Open questions
(each links a docs/todos/ file)
```

Rules:

- The header `Status` matches the registry row.
- Every `#### Requirement:` has a `SHALL` sentence and at least one
  `##### Scenario:` written as `WHEN … THEN …`. A project that plans in
  phases may add `· Phase: 2` to the header; Phase 2 and 3 docs may leave out
  Scenarios and carry a "re-plan before starting" note.
- Links are repo-relative Markdown links that resolve.
- Each open question links a todo; each deferred item is a todo.

## Lifecycle

1. **Approved, not shipped** → a `### Change: <slug> (approved DD-MM-YYYY)`
   block under `## Proposed changes`. The first one for a new feature is
   `### Change: initial (approved DD-MM-YYYY, <source>)`.
2. **Changing a built feature** → a new change block under Proposed; Current
   behaviour stays as it is until the change ships.
3. **Verified ship** → only when the verifier confirms it, the executor moves
   the change's requirements into `## Current behaviour` (replacing what they
   supersede), deletes the change block, fills `Evidence:` (test name, CI job
   or commit), updates the registry status, and names the feature ID in the
   changelog entry. When that was the plan's last unshipped change, delete the
   plan file (see [plan-conversion.md](plan-conversion.md#deleting-the-plan)).
4. **Deferred / dropped** → status in the row and the doc header; deferred
   links its todo.
