# Temporal workflow versioning

Read this before editing a workflow that may have running executions.

## Does this change need versioning?

Replay compares the commands the code issues with those in history.

| Change | Safe without versioning? |
| --- | --- |
| Activity implementation | Yes |
| Timeouts, retry policy, or task queue of an existing activity call | Yes, for activities scheduled from now on |
| New query or update handler | Yes |
| New signal handler | Only if no open execution has already received that signal name; replay delivers it to the new handler |
| Changing a timer's duration | Yes, except to or from zero |
| New DTO field with a default | Yes |
| Adding, removing, or reordering any command: activities (local too), timers, children, Nexus operations, signals or cancels to other workflows, memo or search-attribute upserts, completing or continuing as new | **No** |
| Changing an activity, child, or workflow name, or an explicit activity or child ID | **No** |
| Changing what an existing signal or update handler schedules | **No** |
| Changing a branch that decides any of the above | **No** |

Renaming or retyping a DTO field, or removing one that older workers still need,
breaks payload compatibility instead. Patching does not fix that: add a new field
or a new contract version.

Replay does not compare activity arguments, so a changed argument passes a replay
test and still reaches the activity with a different meaning.

## Choose a mechanism

| Situation | Use |
| --- | --- |
| Executions finish within the time you can keep old workers running | Worker Versioning, `PINNED` |
| Executions outlive deployments | `AUTO_UPGRADE` plus patching, or `PINNED` with upgrade on continue-as-new |
| Only one worker version can run at a time | Patching |
| A rewrite sharing little with the old workflow | A new workflow type name |

None of these versions DTOs. Payload compatibility is a separate duty: a pinned
workflow can still call an activity, or signal a workflow, running other code.

## Patching

```python
from datetime import timedelta

from temporalio import workflow


@workflow.defn(name="order-workflow")
class OrderWorkflow:
    @workflow.run
    async def run(self, order_id: str) -> str:
        if workflow.patched("add-fraud-check"):
            await workflow.execute_activity(
                "check-fraud", order_id, start_to_close_timeout=timedelta(minutes=1)
            )
        return await workflow.execute_activity(
            "take-payment",
            order_id,
            result_type=str,
            start_to_close_timeout=timedelta(minutes=1),
        )
```

Each step is a separate deployment:

1. Add `patched()` and keep the old branch.
2. When no execution from before the patch is open, or retained and still
   queried, delete the old branch and call
   `workflow.deprecate_patch("add-fraud-check")`.
3. When no execution from step 1 remains, delete the `deprecate_patch` call.

Find what is still open; each query must return nothing:

```bash
# Before step 2: executions without this patch, including ones with other patches
temporal workflow list --query \
  'WorkflowType = "order-workflow" AND ExecutionStatus = "Running" AND (TemporalChangeVersion IS NULL OR TemporalChangeVersion != "add-fraud-check")'
# Before step 3: executions with it (also matches those started during step 2)
temporal workflow list --query \
  'WorkflowType = "order-workflow" AND ExecutionStatus = "Running" AND TemporalChangeVersion = "add-fraud-check"'
```

For step 3, exclude executions started after the step 2 rollout by adding a
`StartTime` bound. Drop the `ExecutionStatus` filter to include closed executions
you still query. Before step 2, keep both halves of the `OR`: `IS NULL` alone
misses executions that carry some other patch, and do not rely on `!=` alone to
match executions where the attribute is unset.

Use a new, descriptive ID per change and never reuse one. The result is memoized
per execution, so in a loop a patch flips for a whole execution, not per pass.

## Worker Versioning

```python
from temporalio.client import Client
from temporalio.common import VersioningBehavior, WorkerDeploymentVersion
from temporalio.worker import Worker, WorkerDeploymentConfig


def build_versioned_worker(client: Client, task_queue: str, build_id: str) -> Worker:
    return Worker(
        client,
        task_queue=task_queue,
        workflows=[OrderWorkflow],
        deployment_config=WorkerDeploymentConfig(
            version=WorkerDeploymentVersion(
                deployment_name="orders", build_id=build_id
            ),
            use_worker_versioning=True,
            default_versioning_behavior=VersioningBehavior.PINNED,
        ),
    )
```

Derive the build ID from the commit or image digest, through `Config`. Ignore
examples using the older `build_id=`/`use_worker_versioning=` worker arguments or
task-queue compatibility sets; those APIs are deprecated.

Starting a new version routes nothing to it. Roll it out explicitly:

```bash
temporal worker deployment set-ramping-version \
  --deployment-name orders --build-id "$BUILD_ID" --percentage 5 --yes
temporal worker deployment set-current-version \
  --deployment-name orders --build-id "$BUILD_ID" --yes
```

Keep the old workers running until their version has drained. Stopping them early
strands pinned executions: they stay `RUNNING` with no worker able to advance
them. `PINNED` therefore needs a rainbow deployment, with several versions live at
once. With blue-green deployments use `AUTO_UPGRADE` plus patching. An ordinary
rolling update removes the old version.

For pinned entity workflows, check
`workflow.info().is_target_worker_deployment_version_changed()` before
continuing as new and pass
`initial_versioning_behavior=ContinueAsNewVersioningBehavior.AUTO_UPGRADE`. This
is experimental in the Python SDK, and idle workflows upgrade only when something wakes them.

## Gate

Replay representative histories in CI before merging any workflow edit; see
[testing.md](testing.md#replay).
