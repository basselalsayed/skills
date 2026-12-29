# Worktrunk Command Contract

Read this reference when exact CLI behavior affects a Worktrunk operation.
Verify against the installed `wt` help because flags may evolve.

## `wt switch`

Current syntax:

```text
wt switch [OPTIONS] [BRANCH] [-- <EXECUTE_ARGS>...]
```

Relevant options and shortcuts:

- `-c`, `--create`: create a new branch and worktree.
- `-b`, `--base <BASE>`: select the creation base; defaults to the repository's
  default branch.
- `@`: current branch/worktree.
- `^`: default branch.
- `-`: previous worktree.
- `-C <path>`: evaluate the command from an explicit working directory.
- `--no-cd`: do not request a directory change after switching.
- `--format=json`: print a structured switch result to stdout.
- `-x`, `--execute <program>`: run one program in the worktree after switching.
  Its arguments follow `--`; shell syntax needs an explicit `sh -c`.
- `--no-hooks`: skip hooks.

For an orchestrator, prefer:

```bash
wt -C "<parent-path>" switch \
  --create "<child-branch>" \
  --base=@ \
  --no-cd \
  --format=json
```

The JSON result includes the action, branch, worktree path, whether a branch was
created, and the base branch. Logs may still appear on stderr; parse stdout,
not combined terminal text.

`@` resolves from the command's working-directory context. Use `-C` to prevent
an orchestrator's ambient directory from selecting the wrong parent.

`--base=@` branches from committed `HEAD`; it does not copy unstaged, staged, or
untracked changes into the child.

### Hooks and agent launch

Switch creation runs blocking setup hooks before background hooks and before
`--execute`. Hooks can install dependencies or provision per-worktree state.
Do not use `--no-hooks` as a routine speed optimization.

`--execute` is useful when a human explicitly asks to start an agent CLI:

```bash
wt switch --create "<branch>" --base=@ -x "<agent-cli>" -- "<task>"
```

An orchestrator with a native agent tool should instead create with `--no-cd`,
parse the returned path, and give that path to the native agent. This retains
session supervision and avoids terminal-multiplexer assumptions.

## `wt merge`

Current syntax:

```text
wt merge [OPTIONS] [TARGET]
```

The source is the current worktree's branch, or the one named by
`-b`/`--branch`, which must have a worktree. `TARGET` defaults to the
repository's default branch. Unlike `git merge <branch>`, `wt merge <target>`
sends the source into the target.

Default pipeline:

1. Stage uncommitted source changes, including untracked files.
2. Run pre-commit hooks, then commit, squashing everything since the target.
3. Rebase the result onto the target when needed.
4. Run blocking pre-merge validation hooks.
5. Fast-forward the target.
6. Run removal hooks and remove the source worktree and branch.
7. Run background post-remove and post-merge hooks.

Working-tree changes included during squash are backed up under
`refs/wt-backup/<branch>`. This is recovery support, not a substitute for
reviewing status before merge.

The target is local. `wt merge` does not fetch remote updates. Fetch and
reconcile intentionally when freshness matters.

Relevant options:

- `--no-squash`: preserve commit history.
- `--no-commit`: skip commit and squash; rebase remains enabled.
- `--no-rebase`: require the target to fast-forward to the resulting source.
- `--no-remove`: retain the source worktree and branch.
- `--no-ff`: create a merge commit.
- `--stage=all|tracked|none`: control what the commit/squash stages; the default
  is `all`.
- `--format=json`: emit structured completion data.
- `--no-hooks`: skip hooks; use only with explicit justification.

Structured merge output reports the source branch, target, and whether the
operation committed, squashed, rebased, and removed.

## Non-interactive approvals

Project hooks and aliases can require first-run approval. In a non-interactive
agent session, do not add `--yes` merely to get past the prompt. Stop and ask
the user to review and approve with:

```bash
wt config approvals add
```

Use `--yes` only when the user explicitly authorizes the one-shot bypass or the
trusted CI environment owns that policy decision.

## Concurrency

Creation of independent child worktrees may run concurrently. Merges into the
same target must be serialized because every accepted merge advances and may
temporarily operate on the target worktree. Re-evaluate remaining children
against the updated target before each subsequent merge.

## Primary documentation

- <https://worktrunk.dev/switch/>
- <https://worktrunk.dev/merge/>
- <https://worktrunk.dev/claude-code/>
- <https://worktrunk.dev/hook/>
