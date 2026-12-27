# ADRs (MADR 4.0)

`docs/adr/NNNN-title-with-dashes.md`, indexed in `docs/adr/README.md`
(number, title, decision, applies to, status, date). Copy `docs/adr/template.md` to start.

```markdown
---
status: proposed | accepted | rejected | deprecated | superseded by ADR-NNNN
date: DD-MM-YYYY          # the decision date, not the reformatting date
decision-makers: <names>
---
# ADR-NNNN: short title naming the problem and the solution
## Context and Problem Statement
## Decision Drivers            (optional)
## Considered Options
## Decision Outcome
Chosen option: "...", because ...
### Consequences               (good / bad)
### Confirmation               (required when accepted: the check, test, lint or review that fails if violated)
## Pros and Cons of the Options (optional)
## More Information            (feature IDs, design docs, task IDs, supersession, source plan section)
```

## Rules

- **Numbers** are assigned at write time from `ls docs/adr`: the next free
  number. Never reuse or renumber an existing file.
- **Significant decisions only.** Write an ADR when the decision is hard to
  reverse, surprising without its context, and the result of a real trade-off
  between alternatives. If any of the three is missing, it belongs in a design
  doc or nowhere. A rejected idea that someone is likely to propose again also
  qualifies, with `status: rejected`.
- **Extracting from existing docs.** List candidates from plans, specs and
  rejected todos, and keep those that pass the test above. One the code has since
  reversed is recorded as superseded or skipped, never as accepted.
- **Amend or supersede, never duplicate.** A change to an existing decision
  edits that ADR (amendment noted under More Information) or adds a new ADR
  and sets the old one to `superseded by ADR-NNNN`. Keep the old file: what was
  tried and dropped, and why, is what stops it being proposed again.
- **Check the code before accepting.** Confirm that the code follows the
  decision before setting `accepted`. If it is agreed but not fully
  implemented, list the exceptions under Confirmation and link the todo that
  tracks them.
- **Accepted needs Confirmation**: name the check that fails if the decision
  is violated (a lint, xtask, test or review step).
- **Reformatting an existing ADR** into MADR keeps its content verbatim under
  the new headings, its original decision date and its status meaning (a gate
  that is open but blocked becomes `status: proposed` with the gate evidence
  verbatim under Confirmation). Task-ID references stay.
- Optional sections stay optional; omit rather than pad.
- The index lists every ADR file with the same status as its frontmatter.
- **The index stands alone.** `Decision` is one sentence stating the outcome as a
  constraint ("Rate limits are enforced at the HTTP boundary, never in use
  cases"), and `Applies to` names the paths or areas it covers. Put paths in
  backticks, relative to the project root and with a slash (`src/`, not `src`):
  for accepted ADRs the check fails if one does not exist. A glob is checked up
  to its first wildcard; anything without a slash is not checked. Write a path that
  contains spaces as a link (`[Editor](../../Assets/Editor%20Resources/)`), which
  the link check covers; in backticks it reads as a command. Reviewers read
  the index first and open an ADR only when a change seems to contradict it.
  Indexes without these two columns still pass the check; add both, for every
  row, when next editing one.
