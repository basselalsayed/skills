# Temporal messages, cancellation, and lifecycle

Read this when a workflow accepts signals, queries, or updates; must clean up or
compensate; fans out; or can run long enough to outgrow its history.

## Contents

- [Choose a message type](#choose-a-message-type)
- [Handlers](#handlers)
- [Cancellation and cleanup](#cancellation-and-cleanup)
- [Compensation](#compensation)
- [Fan-out](#fan-out)
- [Child workflows](#child-workflows)
- [Continue-as-new](#continue-as-new)

## Choose a message type

| Need | Use |
| --- | --- |
| Read current state | Query. Read-only, needs a running worker, writes no history. |
| Tell the workflow something, no answer | Signal. Accepted even while workers are down. |
| Change state and get a result or rejection | Update. Needs a running worker. |

Do not serve user-facing reads from queries. Read the database state that
activities persist, so reads survive a Temporal outage or history expiry.

Treat messages as at-least-once. Give each an ID and make the handler ignore one
it has already applied.

## Handlers

```python
import asyncio
from dataclasses import dataclass, field
from datetime import timedelta

from temporalio import workflow
from temporalio.exceptions import ApplicationError


@dataclass(frozen=True, slots=True)
class ReviewInput:
    review_id: str
    seen: list[str] = field(default_factory=list)


@workflow.defn(name="review-workflow")
class ReviewWorkflow:
    @workflow.init
    def __init__(self, command: ReviewInput) -> None:
        # Handlers can run before run(), so initialise all state here.
        self._seen = list(command.seen)
        self._decision: str | None = None

    @workflow.signal
    def note(self, message_id: str) -> None:
        if message_id not in self._seen:
            self._seen.append(message_id)

    @workflow.query
    def decision(self) -> str | None:
        return self._decision

    @workflow.update
    async def decide(self, decision: str) -> str:
        self._decision = decision
        return decision

    @decide.validator
    def validate_decide(self, decision: str) -> None:
        if decision not in ("approve", "reject"):
            raise ValueError("Unknown decision")
        if self._decision is not None:
            raise ValueError("Already decided")

    @workflow.run
    async def run(self, command: ReviewInput) -> str:
        try:
            await workflow.wait_condition(
                lambda: self._decision is not None, timeout=timedelta(days=7)
            )
        except asyncio.TimeoutError:
            self._decision = "expired"
        await workflow.wait_condition(workflow.all_handlers_finished)
        return self._decision or "expired"
```

- `@workflow.init` gives `__init__` the same arguments as `run`. The parameter
  types must match exactly.
- Queries and update validators must not mutate state or await. A rejecting
  validator writes nothing to history, so put cheap checks there.
- Keep handlers short. An `async` handler that awaits an activity interleaves
  with `run` at every await; guard shared state with `asyncio.Lock`.
- Wait for `workflow.all_handlers_finished` before returning or continuing as
  new. Otherwise callers of unfinished updates get an error.
- To create-or-message atomically, use signal-with-start (`start_signal=` on
  `client.start_workflow`) or `client.execute_update_with_start_workflow`.

## Cancellation and cleanup

Cancellation is a request, delivered once at an await point. A cancelled
activity surfaces as `ActivityError` with a `CancelledError` cause; a cancelled
timer or condition surfaces as `asyncio.CancelledError`. Match both with
`is_cancelled_exception`, or use `finally`.

A `finally` block is not enough alone: a cancellation that arrives *while cleanup
is running* interrupts the cleanup. `asyncio.shield` alone does not fix it either,
because the outer await still raises and the workflow closes under the shielded
task. Wait for the task to finish, then report the cancellation:

```python
from collections.abc import Coroutine
from typing import Any


async def finish_despite_cancellation(work: Coroutine[Any, Any, None]) -> None:
    task = asyncio.create_task(work)
    cancelled: asyncio.CancelledError | None = None
    while not task.done():
        try:
            await asyncio.shield(task)
        except asyncio.CancelledError as error:
            cancelled = error
    task.result()
    if cancelled is not None:
        raise cancelled


@workflow.defn(name="cleanup-workflow")
class CleanupWorkflow:
    @workflow.run
    async def run(self, operation_id: str) -> None:
        try:
            await workflow.execute_activity(
                "long-step",
                operation_id,
                start_to_close_timeout=timedelta(minutes=10),
                heartbeat_timeout=timedelta(seconds=30),
                cancellation_type=workflow.ActivityCancellationType.WAIT_CANCELLATION_COMPLETED,
            )
        finally:
            await finish_despite_cancellation(self._finalize(operation_id))

    async def _finalize(self, operation_id: str) -> None:
        await workflow.execute_activity(
            "finalize-step",
            operation_id,
            start_to_close_timeout=timedelta(seconds=30),
        )
```

- The default, `TRY_CANCEL`, resumes the workflow while the activity may still be
  running. Use `WAIT_CANCELLATION_COMPLETED` when cleanup must not overlap it;
  that requires the activity to heartbeat. Without heartbeats the activity runs to
  completion and the cancellation is silently lost.
- In the activity, let `asyncio.CancelledError` propagate after cleanup.
  Swallowing it reports success.
- Always re-raise after cleanup, so the execution closes as cancelled.
- `terminate` and workflow timeouts run no workflow code at all.

## Compensation

Register each compensation *before* running its step. A step can take effect and
still fail, for example by timing out after the provider accepted the call. The
compensation must therefore tolerate the step never having happened. It must also
fence the operation ID, so that a timed-out attempt still running somewhere
becomes a no-op instead of taking effect after its own compensation.

```python
@workflow.defn(name="saga-workflow")
class SagaWorkflow:
    @workflow.run
    async def run(self, operation_id: str) -> None:
        undo: list[str] = []
        try:
            for step, compensation in (
                ("reserve", "release-if-reserved"),
                ("charge", "refund-if-charged"),
            ):
                undo.append(compensation)
                await workflow.execute_activity(
                    step,
                    operation_id,
                    start_to_close_timeout=timedelta(minutes=1),
                    heartbeat_timeout=timedelta(seconds=15),
                    cancellation_type=workflow.ActivityCancellationType.WAIT_CANCELLATION_COMPLETED,
                )
        except BaseException:
            await finish_despite_cancellation(self._undo(undo, operation_id))
            raise

    async def _undo(self, undo: list[str], operation_id: str) -> None:
        for compensation in reversed(undo):
            await workflow.execute_activity(
                compensation,
                operation_id,
                start_to_close_timeout=timedelta(minutes=1),
            )
```

The forward activities must heartbeat, as in the cleanup example.
`except Exception` would miss an `asyncio.CancelledError` from a timer. Leave
compensation retries unbounded, or persist and alert on the failure; a swallowed
one is silent inconsistency.

## Fan-out

`asyncio.gather` is safe in a workflow. Use `workflow.wait` and
`workflow.as_completed` instead of the `asyncio` versions, which the sandbox
rejects as non-deterministic. `asyncio.sleep` is also safe: on the workflow event
loop it records a durable timer, exactly like `workflow.sleep`.

Bound concurrency:

```python
@workflow.defn(name="fan-out-workflow")
class FanOutWorkflow:
    @workflow.run
    async def run(self, item_ids: list[str]) -> list[str]:
        slots = asyncio.Semaphore(10)

        async def process(item_id: str) -> str:
            async with slots:
                return await workflow.execute_activity(
                    "process-item",
                    item_id,
                    result_type=str,
                    start_to_close_timeout=timedelta(minutes=1),
                )

        return list(await asyncio.gather(*(process(i) for i in item_ids)))
```

`gather` raises the first failure and leaves the siblings running. Use
`return_exceptions=True` when partial results matter, and inspect every result.

## Child workflows

Default to activities. Use a child when part of the work needs its own history
budget, workflow ID, or lifetime. A child is not a code-organisation
tool: use a function or helper class for that.

`parent_close_policy` decides what happens when the parent closes. The default
terminates the child. For fire-and-forget, use `ABANDON` and await
`workflow.start_child_workflow(...)`, which returns once the child has started; a
parent that closes earlier may never start it.

## Continue-as-new

A long loop, or an entity workflow receiving many signals, eventually exceeds the
history limit. Continue when the server suggests it, not after a guessed number
of iterations.

```python
@dataclass(frozen=True, slots=True)
class EntityState:
    pending: list[str] = field(default_factory=list)
    closed: bool = False


@workflow.defn(name="entity-workflow")
class EntityWorkflow:
    @workflow.init
    def __init__(self, state: EntityState) -> None:
        self._pending = list(state.pending)
        self._closed = state.closed

    @workflow.signal
    def add(self, item_id: str) -> None:
        self._pending.append(item_id)

    @workflow.signal
    def close(self) -> None:
        self._closed = True

    @workflow.run
    async def run(self, state: EntityState) -> None:
        while True:
            await workflow.wait_condition(lambda: bool(self._pending) or self._closed)
            if not self._pending:
                return
            await workflow.execute_activity(
                "apply-item",
                self._pending[0],
                start_to_close_timeout=timedelta(minutes=1),
            )
            self._pending.pop(0)
            if workflow.info().is_continue_as_new_suggested():
                await workflow.wait_condition(workflow.all_handlers_finished)
                workflow.continue_as_new(EntityState(self._pending, self._closed))
```

- Carry everything a handler can change forward in the input: pending messages,
  flags such as `closed`, deduplication IDs, and deadlines. In-memory state does not survive. Bound the deduplication set.
- Call it from `run`, never from a handler.
- The new run may execute newer code, so its input is a versioned contract.
