---
name: wt
description: Operate Worktrunk (`wt`) worktrees for isolated coding tasks and agent orchestration. Use for `/wt`, `$wt`, Worktrunk requests, creating or switching worktrees with `wt switch`, branching child worktrees from the current committed HEAD with `--base=@`, launching or assigning parallel coding agents in separate worktrees, inspecting their results, and integrating completed branches with `wt merge`.
---

# Worktrunk Orchestration

Use Worktrunk as the isolation and lifecycle layer around coding agents. Keep the
orchestrator in its own worktree, give every worker a unique branch and absolute
worktree path, and integrate completed work back serially.

This skill covers orchestration only. For writing hooks or configuring `wt`, use
Worktrunk's own `worktrunk` skill if installed, or <https://worktrunk.dev>.

## Rules

- Confirm the current repository, worktree, branch, `HEAD`, and status before
  creating or merging anything.
- Treat `@` as the worktree selected by the command's `-C` context. Always pass
  `-C "<parent-path>"` when an orchestrator creates a child.
- Remember that `@` means the current committed `HEAD`. Uncommitted parent
  changes are not inherited; commit the intended baseline or tell the user.
- Use unique, task-derived branch names. Never let two agents edit the same
  worktree.
- Use the platform's native agent/subagent mechanism for orchestration. Do not
  shell-launch an agent merely because Worktrunk supports `--execute`.
- Do not also request the platform's automatic worktree isolation (such as
  Claude Code's `isolation: "worktree"`) for a worker. It makes a second
  worktree under a generated branch name, not necessarily based on the parent.
- Review and validate a child before merging it. Merge children into a shared
  target one at a time.
- Never push, bypass hook approval, discard changes, force-delete a branch, or
  resolve a semantic conflict without explicit authority.
- Preserve unrelated user changes. Prefer a clean target worktree before merge.

## Resolve the CLI Contract

Run `wt --version` and the relevant `wt <command> --help` before relying on exact
flags when the installed version is unknown.

Current Worktrunk names the creation source `--base`, so the supported spelling
for “create from this worktree's HEAD” is:

```bash
wt -C "<parent-path>" switch --create "<child-branch>" --base=@
```

Read [command-contract.md](references/command-contract.md) completely when exact
switch, merge, hook, approval, or structured-output behavior matters.

## Create an Isolated Child

1. Capture the parent worktree's absolute path, branch, and `HEAD`.
2. Verify the intended baseline is committed.
3. Create the child without attempting to change the orchestrator process's
   directory:

```bash
wt -C "<parent-path>" switch \
  --create "<child-branch>" \
  --base=@ \
  --no-cd \
  --format=json
```

Keep hooks enabled unless their setup is intentionally unnecessary. Use
`--no-hooks` only after checking the project configuration and accepting the
consequences.

Parse the JSON object from stdout and use its returned `path`; do not derive the
path from branch naming conventions. Pass the absolute path, branch, ownership
scope, task, and validation command to the worker. Instruct it to keep all edits
inside that worktree and report its status, changed files, checks, and commit
SHA when done.

For sibling agents, run every creation command with the same parent `-C` path
and `--base=@`. This gives them the same committed baseline even if the
orchestrator's ambient working directory later changes.

## Inspect a Completed Child

Before accepting a result:

```bash
git -C "<child-path>" status --short
git -C "<child-path>" log --oneline --decorate "<target>..HEAD"
wt -C "<child-path>" step diff "<target>"
```

Always name the target: without it, `wt step diff` compares against the default
branch and mixes the parent's own commits into the child's diff.

Confirm that the result satisfies the assigned scope, contains no accidental
files or unresolved conflict markers, and passes the relevant checks. Treat
pre-existing failures separately from regressions introduced by the child.

Ask the worker to finish or fix its work when evidence is incomplete. Do not
merge merely because the worker reports success.

## Merge a Completed Child

`wt merge` is destination-oriented: when run from a child, it integrates the
current child branch into the named target. This is the reverse perspective
from `git merge <source>`.

After inspection, ensure no agent still depends on the child worktree and that
its `git status` is clean. By default `wt merge` commits everything left there,
including untracked files such as logs and scratch notes. Then run it from the
parent, so the command's working directory is not the worktree being removed:

```bash
wt -C "<parent-path>" merge "<target-branch>" \
  --branch "<child-branch>" \
  --format=json
```

By default, Worktrunk commits or incorporates working-tree changes, squashes
the child's changes since the target, rebases onto the target, fast-forwards
the target, runs configured hooks, and removes the child worktree and branch.
State this lifecycle before running it when cleanup or history rewriting may
surprise the user.

Use options only for a deliberate outcome:

- `--no-squash`: preserve the child's commits and their messages. Without an LLM
  configured in `[commit.generation]`, squashing several commits produces only
  a generic `Squash commits from <branch>` subject.
- `--no-commit`: require prepared changes; rebase still runs by default.
- `--no-commit --no-rebase`: preserve an already-clean source graph and require
  a fast-forwardable target.
- `--no-remove`: retain the child worktree and branch after integration.
- `--no-ff`: create a merge commit.

A failed merge exits nonzero, with `"merged": false` if it printed JSON. A
conflict leaves the rebase open in the child worktree: resolve it there and
continue, or run `git -C "<child-path>" rebase --abort`. A merge is also refused
when uncommitted changes in the target overlap the incoming files.

Do not start another merge into the same target until the first is complete or
safely recovered. Resolve only mechanical conflicts supported by clear evidence;
escalate semantic choices.

After success, verify the returned JSON, the target `HEAD`, worktree status,
expected ancestry or patch content, and relevant project checks. Report whether
the child was squashed, rebased, and removed.

## Drop a Rejected Child

```bash
wt -C "<parent-path>" remove "<child-branch>"
```

This refuses a dirty worktree. It deletes the branch only if its content is
already in the default branch, so a child of a feature branch usually keeps its
branch, even with no commits of its own. Report the leftover branch; deleting it
with `-D` needs the user's authority.

## Orchestrator Pattern

For a parent with several independent children:

1. Freeze or record the parent baseline.
2. Create each child from the parent's `@` using explicit `-C`.
3. Dispatch agents with non-overlapping ownership where possible.
4. Monitor and review independently.
5. Merge the first accepted child into the parent target.
6. Re-inspect each remaining child against the now-updated target, then merge it
   serially. Let `wt merge` rebase when safe; pause on semantic conflicts.
7. Run an integration check in the parent after every material merge and a full
   relevant check after the final merge.

For nested orchestration, repeat the same pattern from the intermediate agent's
worktree. Its children should use that worktree as `-C`, branch from its `@`,
and merge back into the intermediate branch rather than directly into the
repository default branch.
