# Changelog

An engineering journal: one file per branch, saying why the change was made and
listing its commits. This is not a curated release changelog in the
Keep-a-Changelog sense.

Activation boundary: `<sha>`

## Format

`docs/changelog/YYYY-MM-DD-<branch>.md`, dated the day the branch started:

```markdown
# <What the branch does, in plain words>
- PR: #49 · Refs: F-104, ADR-0007, todo flaky-ci

Why this was needed and what is different now, in one to four sentences.

**Watch out:** follow-up steps, risks or surprises. Leave out if none.

## Commits
- <commit subject, verbatim>
```

## Rules

- **Activation boundary:** the commit above is the first one checked. Commits
  before it are never checked.
- **Scope:** development commits as they appear in a PR. Merge commits,
  squash-merge commits created by GitHub on `main`, and commits authored by
  `renovate[bot]` are exempt.
- **Entry rule:** each in-scope commit adds (in its own diff) a `- <subject>`
  line equal to its subject. At the end of the range that line is under
  `## Commits` in a file with a title and a summary. `fixup!`, `squash!` and
  `amend!` commits need no line when their target is listed. The file with a
  revert says what it undoes.
- **History rewrites:** after a rebase that changes a subject, update its line in
  that commit. The checker verifies the final PR commits.
- **New branch, new file.** Files already merged are not edited.
- **Checker:** `check-changelog.mjs <base>..<head>` (from the `docs-changelog`
  skill) runs in CI on every pull request and push.
