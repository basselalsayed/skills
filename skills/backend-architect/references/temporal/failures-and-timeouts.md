# Temporal failures, timeouts, and retries

Read this when choosing a timeout or retry policy, raising an error across a
Temporal boundary, or handling one.

## Timeouts

| Option | Bounds | Guidance |
| --- | --- | --- |
| `start_to_close_timeout` | One attempt | Set by default. Slightly above the slowest legitimate attempt. |
| `schedule_to_close_timeout` | All attempts plus queueing and backoff | Set when a user or deadline is waiting. |
| `schedule_to_start_timeout` | Time in the task queue | Rarely. For host-specific queues; expiry is not retried. |
| `heartbeat_timeout` | Gap between heartbeats | Only when the activity heartbeats. |
| `execution_timeout`, `run_timeout` | The workflow | Usually omit. |

An activity needs `start_to_close_timeout` or `schedule_to_close_timeout`.

Prefer a deadline inside the workflow (`workflow.wait_condition(...,
timeout=...)` or a timer) to a workflow timeout. Expiry of a workflow timeout
closes the execution on the server without running any workflow code, so no
cleanup or finalizing activity runs. If you do set one, the database-owned
deadline sweep must be able to finish the aggregate alone.

## Heartbeats

- Heartbeat any activity that runs longer than you are willing to wait to notice
  a dead worker. Without heartbeats, detection waits for
  `start_to_close_timeout`.
- Beat several times per timeout; a third of it is a good interval.
- The SDK throttles what it sends to 80% of the heartbeat timeout, capped at 60
  seconds. However often the code beats, only the remainder is slack for network
  or event-loop delay, so do not choose a tight timeout. Cancellation arrives on a heartbeat response, so it can lag by that long.
- An activity that does not heartbeat is never told it was cancelled.
- Heartbeats have no effect on local activities.

Shapes for opaque and step-wise work are in
[python-patterns.md](python-patterns.md#scope-and-heartbeat-an-activity-invocation).

## Retries

Activities retry forever by default: 1s initial interval, coefficient 2, and a
maximum interval of 100 times the initial one. Workflows do not retry by default;
leave that alone and retry the activity.

```python
from datetime import timedelta

from temporalio.common import RetryPolicy

GENERATION_RETRY = RetryPolicy(
    initial_interval=timedelta(seconds=2),
    maximum_interval=timedelta(minutes=1),
    maximum_attempts=5,
    non_retryable_error_types=["ContentRejectedError"],
)
```

- Unlimited retries suit internal, idempotent, free work. Bound anything billed
  or awaited by a user, by attempts or by `schedule_to_close_timeout`.
- Avoid stacking retries. Provider SDK retries inside an activity multiply with
  Temporal's, and hide attempts from history.
- `maximum_attempts=1` means at most one attempt, not exactly one: the work may
  have happened even though the attempt failed.

## Raising errors

Map domain errors at the activity boundary. A Python exception becomes an
`ApplicationError` whose `type` is the class name, and that string is what
`non_retryable_error_types` matches. Renaming an exception class therefore
changes retry behaviour; test the names.

```python
from temporalio.exceptions import ApplicationError


class ContentRejectedError(Exception):
    """Stands in for the domain error."""


def to_temporal_error(error: ContentRejectedError) -> ApplicationError:
    return ApplicationError(
        "Content was rejected",
        type="ContentRejectedError",
        non_retryable=True,
    )
```

Catch only the specific permanent error in the adapter, and let every other
exception propagate unchanged so that Temporal retries it. Never raise Temporal
errors from domain code.

Error messages are stored in history, including those of chained causes. Use
`raise to_temporal_error(error) from None` when the original text could hold PII
or prompts, and `from error` only when it cannot.

Set `next_retry_delay=` on the `ApplicationError` to honour a provider's
`Retry-After`.

## Handling errors in a workflow

An activity failure reaches the workflow as `ActivityError`; the reason is its
`cause` (`ApplicationError`, `TimeoutError`, or `CancelledError` from
`temporalio.exceptions`).

```python
from temporalio import workflow
from temporalio.exceptions import ActivityError, ApplicationError, is_cancelled_exception


@workflow.defn(name="guarded-workflow")
class GuardedWorkflow:
    @workflow.run
    async def run(self, operation_id: str) -> str:
        try:
            return await workflow.execute_activity(
                "guarded-step",
                operation_id,
                result_type=str,
                start_to_close_timeout=timedelta(minutes=1),
                retry_policy=GENERATION_RETRY,
            )
        except ActivityError as error:
            if is_cancelled_exception(error):
                raise
            raise ApplicationError(
                "Generation failed", type="GenerationFailed"
            ) from error
```

**Only certain exceptions fail a workflow:** Temporal failures such as
`ApplicationError`, `asyncio.TimeoutError`, and types listed in
`failure_exception_types`. So an uncaught `wait_condition(timeout=...)` closes the
workflow without finalizing; always catch it. Any other exception such as
`ValueError` or `KeyError` raised by workflow code fails the workflow *task*,
which is retried until a fixed worker is deployed; the execution stays `RUNNING`.
That is what you want for a bug, and wrong for a business outcome, so raise
`ApplicationError` for those. Alert on workflow-task failures, or such an
execution looks merely slow.
