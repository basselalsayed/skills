# Greptile: review PRs against the ADRs

Use when the user wants Greptile to consider past decisions. Greptile reads the
ADR index, not every ADR, so the cost stays small and the index must stand alone
(see [adr-madr.md](adr-madr.md)).

## `.greptile/files.json`

Add one entry. Replace the scope with the project's source globs; without a
`scope` the file is loaded for every review.

```json
{
  "files": [
    {
      "path": "docs/adr/README.md",
      "description": "Index of architecture decisions: what was decided, where it applies and whether it still holds",
      "scope": ["src/**"]
    }
  ]
}
```

## `.greptile/config.json`

Append to the existing `instructions` string:

```text
docs/adr/README.md lists past decisions. If a change contradicts an accepted decision, or reintroduces a rejected or superseded one, name the ADR and ask whether the change is intentional; do not report it as a bug. Read the full ADR first if you can open it, otherwise rely on its row in the index. If the PR also amends or supersedes the ADR, the change is intentional. Do not cite proposed ADRs as rules.
```

## Rules

- Merge with existing `.greptile/` files; never overwrite them. If the project
  uses `greptile.json` instead, note that a `.greptile/` folder in the same
  directory makes Greptile ignore it, and ask before switching.
- Do not list individual ADRs in `files.json` by default. Add one, scoped to its
  paths, only when its one-sentence decision is not enough to review against.
- For the few decisions that must never be missed (safety, security, data loss),
  also add a scoped entry to `rules` in `config.json`, naming the ADR.
- Treat its comments on infrastructure and deployment decisions with more care.
  [A study of 980 ADRs](https://arxiv.org/abs/2602.07609) (February 2026) found
  LLMs accurate on explicit decisions visible in code, and weaker on implicit
  ones and those that depend on deployment configuration.
- Do not point Greptile at plans or technical designs as decision sources. They hold
  dropped and superseded options that read like rules.
- A PR that changes a decision edits its ADR in the same PR.

## What is and is not documented

From Greptile's [file reference](https://www.greptile.com/docs/code-review/greptile-config-reference.md),
checked 27-12-2026: `files.json` takes `path`, `description` and `scope`; entries
with a scope load only when a reviewed file matches; paths and globs are relative
to the directory containing `.greptile/`. Not documented: a size limit, globs in
`path`, or whether the reviewer follows links from a context file. That last gap
is why each `Decision` cell must make sense by itself.

Greptile's onboarding can also import `CLAUDE.md`, `AGENTS.md` and Cursor rules
as organisation-wide context ([changelog](https://www.greptile.com/changelog),
15-07-2026). Ask the user to check Memory → Custom rules in the dashboard, so the
same guidance is not loaded twice.
