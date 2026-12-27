# Docs

The record of what this project is, what it does, and why. Approved plans are
converted into these files before implementation; plan files are not the
record.

| Path | Holds | Read it when |
| --- | --- | --- |
| [principles.md](principles.md) | Invariants and non-goals | Before planning any feature |
| [features/README.md](features/README.md) | Registry of built and planned features | You need to know what exists or is planned |
| `features/<slug>.md` | One feature: current behaviour and proposed changes | Working on that feature |
| [adr/README.md](adr/README.md) | Decision records (MADR 4.0) | You need to know why something was decided |
| [technical-design/README.md](technical-design/README.md) | How each part of the system works | Implementing or reviewing that part |
| [runbooks/README.md](runbooks/README.md) | Setup, deployment, release and incident steps | Operating or configuring something |
| [research/README.md](research/README.md) | Dated findings: comparisons, benchmarks, spikes | Checking what was already investigated |
| `migration/` | Ledgers for absorbed plans | Auditing where a plan's content went |
| `changelog/` | One file per branch: why, and its commits | You need to know what changed |
| `todos/` | One file per deferred item | Picking up deferred work |

The glossary, if the project has one, is `CONTEXT.md` at the repo root.

Everything directly under `docs/` appears in this map. Put new material in the
folder for its kind; add a folder only when none fits, with a row here.

Agents: read the registry row, then the linked feature doc, then only the ADR
and technical design sections it links.
