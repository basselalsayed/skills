# Decision records

| ADR | Title | Decision | Applies to | Status | Date |
| --- | --- | --- | --- | --- | --- |
| [0001](0001-use-ci-gate.md) | Use a CI gate | CI rejects unformatted code | `docs/README.md:1`, `docs/**/*.md`, `**/*.ts`, `CI`, `cargo fmt --check`, `/api/v1`, `@scope/pkg` | accepted | 23-10-2026 |
| [0002](0002-pick-a-queue.md) | Pick a queue | Work is queued in a Postgres outbox | `src/` | superseded by ADR-0001 | 20-10-2026 |

Template: [template.md](template.md).
