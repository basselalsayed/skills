# Technical design

How the system works: one part per file (`<slug>.md`), each linked from the
feature docs it serves. This is engineering design, not UX or visual design.
Keep every invariant, number, threshold, sequence and owner; condense prose.
Why a significant choice was made belongs in an ADR, linked from here.

Each file starts with its status, repeated in the table:

```markdown
# <Part of the system>
- Status: proposed · Features: F-104
```

- `proposed`: under discussion. Do not build from it yet.
- `accepted`: approved. Edit it when the design changes, so it stays current.
  Whether it has shipped is recorded in the feature doc, not here.
- `superseded by [<design>](<slug>.md)`: replaced; kept only while useful.

| Design | Covers | Features | Status |
| --- | --- | --- | --- |
