# ADR-only adoption

For a project that wants decision records without the feature registry, or that
already has `docs/` content the full check would reject. The marker
`<!-- docs-features:adr -->` in a guidance file records the choice.

| Step | In ADR-only mode |
| --- | --- |
| Init | Copy only `assets/docs/adr/` into `docs/adr/`, creating only missing files |
| Guidance file | Insert the block below instead of the `<!-- docs-features -->` block, in the same position. If this creates the shared section, leave out its "Read `docs/README.md` for the map" sentence, since that file is not set up |
| Approved plan | Write, amend or supersede ADRs for its significant decisions. Create no registry rows, change blocks or design docs. When its work ships, list what the ADRs do not cover and ask before deleting the plan ([rules](plan-conversion.md#deleting-the-plan)) |
| Check | `scripts/check-docs.mjs [<root>] --only adr` |

```markdown
<!-- docs-features:adr -->
| Why something was decided | `docs/adr/README.md` | Read before changing an area it covers. Significant decisions get a MADR ADR; amend or supersede rather than duplicate. Follow `docs-features` (ADR-only) |
```

ADR rules are the same in both modes: [adr-madr.md](adr-madr.md).

## Extracting ADRs from existing docs

1. List candidate decisions from plans, specs and rejected todos. Keep those
   that pass the significance test in [adr-madr.md](adr-madr.md).
2. Check each one against the code. A decision the code has since reversed is
   recorded as superseded or skipped, never as accepted. A decision that is
   agreed but not implemented is `accepted` and says so under Confirmation,
   linking the todo that tracks it.
3. Leave the source docs in place and link them from More Information.

## Moving to the full layout

Replace the ADR-only marker and row with the `<!-- docs-features -->` block from
[agents-md-section.md](agents-md-section.md), run the normal init, then fix what
the full check reports. The ADRs do not change.
