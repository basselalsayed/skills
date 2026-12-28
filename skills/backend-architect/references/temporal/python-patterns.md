# Temporal Python patterns

Read this when implementing Temporal Python SDK adapters. Verify exact API
names against the installed SDK and current official documentation. The examples
in this directory were run against `temporalio` 1.38.

## Contents

- [Schedule by registered activity name](#schedule-by-registered-activity-name)
- [Scope and heartbeat an activity invocation](#scope-and-heartbeat-an-activity-invocation)
- [Keep blocking code off the event loop](#keep-blocking-code-off-the-event-loop)
- [Assemble the worker](#assemble-the-worker)
- [Start a stable logical execution](#start-a-stable-logical-execution)

## Schedule by registered activity name

Keep DTOs side-effect free and avoid importing an infrastructure-heavy activity
module into the workflow sandbox.

```python
from dataclasses import dataclass
from datetime import timedelta

from temporalio import workflow


@dataclass(frozen=True, slots=True)
class GenerateInput:
    operation_id: str
    logical_attempt: int


@dataclass(frozen=True, slots=True)
class GenerateResult:
    item_id: str


@workflow.defn(name="generate-item-workflow")
class GenerateItemWorkflow:
    @workflow.run
    async def run(self, command: GenerateInput) -> GenerateResult:
        return await workflow.execute_activity(
            "generate-item",
            command,
            result_type=GenerateResult,
            start_to_close_timeout=timedelta(minutes=10),
            # Only valid because generate-item heartbeats; see below.
            heartbeat_timeout=timedelta(seconds=30),
        )
```

Always pass `result_type` when scheduling by name; without it the result is
decoded as plain JSON types, not the DTO.

If DTOs live in another module, import only that checked, side-effect-free module
inside `workflow.unsafe.imports_passed_through()`.

## Scope and heartbeat an activity invocation

`heartbeat_timeout` is a promise by the activity. An activity that never calls
`activity.heartbeat()` is timed out and retried once that interval passes, even
when `start_to_close_timeout` is much longer. Set both sides or neither.

Bind the application container to the adapter, then create one request scope per
activity attempt. When the application operation is one opaque await, heartbeat
from a background task:

```python
import asyncio
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager

from dishka import AsyncContainer
from temporalio import activity


@asynccontextmanager
async def heartbeating() -> AsyncIterator[None]:
    """Heartbeat at a third of the timeout while the body runs."""
    timeout = activity.info().heartbeat_timeout
    if timeout is None:
        yield
        return

    async def beat() -> None:
        while True:
            activity.heartbeat()
            await asyncio.sleep(timeout.total_seconds() / 3)

    task = asyncio.create_task(beat())
    try:
        yield
    finally:
        task.cancel()
        await asyncio.wait([task])


class ItemActivities:
    def __init__(self, container: AsyncContainer) -> None:
        self._container = container

    @activity.defn(name="generate-item")
    async def generate_item(self, command: GenerateInput) -> GenerateResult:
        async with heartbeating(), self._container() as request_container:
            operation = await request_container.get(GenerateItemUseCase)
            result = await operation(
                operation_id=command.operation_id,
                logical_attempt=command.logical_attempt,
            )
        return GenerateResult(item_id=result.id)
```

A background heartbeat proves that the worker process and its event loop are
alive, not that the operation is progressing. `start_to_close_timeout` still has
to bound a hung call, and the gateway still needs its own client timeout.

When the activity can see its own steps, heartbeat from the loop instead and
record a resumable position:

```python
from collections.abc import Awaitable, Callable, Sequence


async def process_from_checkpoint(
    item_ids: Sequence[str], process: Callable[[str], Awaitable[None]]
) -> None:
    details = activity.info().heartbeat_details
    start = details[0] if details else 0
    for index in range(start, len(item_ids)):
        await process(item_ids[index])
        activity.heartbeat(index + 1)
```

Each step must finish well inside the heartbeat timeout. The SDK throttles
heartbeats, so the last recorded position can lag: keep every step idempotent.

Register the bound method, not the adapter class. Let the resolved application
operation own UoWs, validation, authorization, and stale-attempt fencing.

## Keep blocking code off the event loop

Async activities share the worker's event loop. One blocking call stalls every
other async activity in the process, including their heartbeats.

- This stack is async throughout, so default to `async def` activities. The
  official guidance defaults to sync activities because it cannot assume that.
- Wrap an unavoidable blocking call in `asyncio.to_thread`. Cancelling the
  activity does not stop the thread, so give the call its own timeout.
- For a wholly synchronous activity, use `def` and pass the worker an
  `activity_executor`; the worker refuses to start without one. Size it to at
  least `max_concurrent_activities`.
- Run CPU-heavy work on a separate task queue and worker process.

## Assemble the worker

```python
from temporalio.client import Client
from temporalio.worker import Worker


def build_worker(client: Client, config: Config, activities: ItemActivities) -> Worker:
    return Worker(
        client,
        task_queue=config.task_queue,
        workflows=[GenerateItemWorkflow],
        activities=[activities.generate_item],
        max_concurrent_activities=config.max_concurrent_activities,
        graceful_shutdown_timeout=timedelta(seconds=config.shutdown_drain_seconds),
    )
```

`graceful_shutdown_timeout` defaults to zero, which cancels running activities
as soon as shutdown begins. Set it explicitly, and keep it below the
orchestrator's kill grace period. Close the Dishka container after the worker
exits, not before.

## Start a stable logical execution

Start by registered workflow name from non-worker processes to avoid importing
the sandboxed workflow package.

```python
from datetime import timedelta

from temporalio.common import (
    WorkflowIDConflictPolicy,
    WorkflowIDReusePolicy,
)


await client.start_workflow(
    config.workflow_name,
    command,
    id=f"resource/{command.operation_id}/{command.logical_attempt}",
    task_queue=config.task_queue,
    id_conflict_policy=WorkflowIDConflictPolicy.USE_EXISTING,
    id_reuse_policy=WorkflowIDReusePolicy.REJECT_DUPLICATE,
    rpc_timeout=timedelta(seconds=config.command_rpc_timeout_seconds),
)
```

Use these duplicate policies only when the same workflow ID represents the same
durable obligation. The conflict policy covers a running execution; the reuse
policy covers a closed one, and `REJECT_DUPLICATE` then raises
`WorkflowAlreadyStartedError`. Keep connection/TLS setup in the infrastructure
gateway.
