# Temporal testing

Read this when testing workflows or activity adapters. Business rules belong in
use-case tests that do not involve Temporal.

## Choose an environment

| Test | Tool |
| --- | --- |
| Activity adapter: DTO mapping, heartbeats, error mapping | `ActivityEnvironment` |
| Workflow logic without long timers | `WorkflowEnvironment.start_local()` |
| Workflow logic with timers or timeouts | `WorkflowEnvironment.start_time_skipping()` |
| Compatibility with existing executions | `Replayer` |

`start_local()` runs the real dev server and can be shared across a test session.
Time skipping is global to its environment, so give each test its own. Both
download a binary on first use; cache it in CI.

## Workflow tests

Register fakes under the real activity names. Use a unique task queue and
workflow ID per test.

```python
import uuid
from datetime import timedelta

import pytest
from temporalio import activity, workflow
from temporalio.testing import ActivityEnvironment, WorkflowEnvironment
from temporalio.worker import Replayer, Worker


@workflow.defn(name="reminder-workflow")
class ReminderWorkflow:
    @workflow.run
    async def run(self, user_id: str) -> str:
        await workflow.sleep(timedelta(days=30))
        return await workflow.execute_activity(
            "send-reminder",
            user_id,
            result_type=str,
            start_to_close_timeout=timedelta(seconds=30),
        )


@activity.defn(name="send-reminder")
async def fake_send_reminder(user_id: str) -> str:
    return f"sent:{user_id}"


@pytest.mark.asyncio
async def test_reminder_is_sent_after_a_month() -> None:
    async with await WorkflowEnvironment.start_time_skipping() as env:
        task_queue = str(uuid.uuid4())
        async with Worker(
            env.client,
            task_queue=task_queue,
            workflows=[ReminderWorkflow],
            activities=[fake_send_reminder],
            workflow_failure_exception_types=[Exception],
        ):
            result = await env.client.execute_workflow(
                ReminderWorkflow.run,
                "u1",
                id=str(uuid.uuid4()),
                task_queue=task_queue,
            )
    assert result == "sent:u1"
```

`workflow_failure_exception_types=[Exception]` turns a workflow bug into a test
failure; without it the task retries and the test hangs. Do not copy it into the
production worker.

Cover at least: exhausted retries, cancellation while an activity runs, a message
arriving before `run` starts, a duplicate message, and each deadline.

Test a heartbeat with an activity that outlives its `heartbeat_timeout`. A fake
that returns instantly passes with or without heartbeats.

## Activity tests

```python
@pytest.mark.asyncio
async def test_activity_heartbeats() -> None:
    beats: list[object] = []

    async def adapter() -> str:
        activity.heartbeat("step-1")
        return "done"

    env = ActivityEnvironment()
    env.on_heartbeat = lambda *details: beats.append(details)

    assert await env.run(adapter) == "done"
    assert beats == [("step-1",)]
```

`env.cancel()` simulates cancellation, and `env.info` can be replaced to test a
later attempt or resumed heartbeat details.

## Replay

```python
@pytest.mark.asyncio
async def test_replays_its_own_history() -> None:
    async with await WorkflowEnvironment.start_time_skipping() as env:
        async with Worker(
            env.client,
            task_queue="replay",
            workflows=[ReminderWorkflow],
            activities=[fake_send_reminder],
            max_cached_workflows=0,
        ):
            handle = await env.client.start_workflow(
                ReminderWorkflow.run, "u1", id="replay-1", task_queue="replay"
            )
            await handle.result()
            history = await handle.fetch_history()

    await Replayer(workflows=[ReminderWorkflow]).replay_workflow(history)
```

This catches non-determinism within one version, and `max_cached_workflows=0`
forces a replay on every workflow task. It cannot catch an incompatible *edit*,
because the history comes from the same code. For that, replay histories recorded
by the deployed version:

- Commit a small set of exported histories per workflow type
  (`temporal workflow show --workflow-id ... --output json`), covering success,
  failure, cancellation, and each open patch branch. Load them with
  `WorkflowHistory.from_json(workflow_id, text)`.
- Before deploying, also replay recent real executions, open ones included, with
  `Replayer.replay_workflows(client.list_workflows(query).map_histories())`.
- Give the `Replayer` the same data converter and workflow runner as the
  production worker.
- Exported histories contain full payloads. Do not commit any holding personal
  data.
