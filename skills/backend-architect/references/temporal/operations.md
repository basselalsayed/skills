# Temporal operations and troubleshooting

Read this when running workers in production or diagnosing an execution.

## Limits

| Limit | Value |
| --- | --- |
| One payload | 2 MB |
| One gRPC message | 4 MB |
| History per run | 51,200 events or 50 MB; warnings from 10,240 events or 10 MB |
| Pending activities, children, or signals out, per run | 2,000 each |
| Signals received per run | 10,000 |
| Updates per run | 10 in flight, 2,000 total |

These are Temporal Cloud values; self-hosted servers can change some. Check the
[current limits](https://docs.temporal.io/evaluate/cloud/limits) before relying on one.
Many small payloads in one workflow task can exceed the 4 MB message limit
together, so bound fan-out as well as payload size.

## Observe

- Use `workflow.logger` in workflows; it stays silent during replay. `print` and
  ordinary loggers repeat on every replay. Use `activity.logger` in activities.
- Export SDK metrics by configuring one `Runtime` with `PrometheusConfig` or
  `OpenTelemetryConfig` before creating any client.

| Signal | Usually means |
| --- | --- |
| Schedule-to-start latency rising | Too few workers or slots |
| Workflow-task failures | Non-determinism or a workflow bug; executions are stuck |
| No pollers on a queue | Wrong queue name, or workers down |
| Activity retries rising | A dependency is failing |
| Sticky cache evictions with replay latency | Cache too small, or histories too long |

## Protect data

Payloads, error messages, and heartbeat details are readable in the UI by anyone
with namespace access, for the whole retention period. Pass references first. If
sensitive values must travel, add a `PayloadCodec` that encrypts them, and set it
on every client, worker, and `Replayer`. Error text needs separate treatment:
`DefaultFailureConverterWithEncodedAttributes`. Workflow IDs and search
attributes are never encrypted.

## Diagnose

Start with `temporal workflow describe --workflow-id <id>`, which lists pending
activities with their attempt and last failure, then
`temporal workflow show --workflow-id <id>` for history.

| Symptom | Check |
| --- | --- |
| `RUNNING`, last event is `WorkflowTaskScheduled` | No worker on that queue, or none for its pinned version |
| `RUNNING`, repeated `WorkflowTaskFailed` | The recorded failure. An ordinary exception is a bug: deploy a fix and it resumes |
| `NondeterminismError` | An unversioned edit. Restore the old command order, then reapply the edit behind a patch. Executions that already progressed on the bad code may need a reset |
| Pending activity, attempt climbing | Its last failure; permanent errors must be non-retryable |
| Activity fails at exactly the heartbeat timeout | It does not heartbeat, or a blocking call stalls the event loop |
| Sporadic heartbeat timeouts across unrelated activities | A blocking call in one `async def` activity |
| `[TMPRL1101]` potential deadlock | Workflow code blocked its thread for two seconds: CPU work or blocking I/O |
| Activity ran twice | Expected at-least-once behaviour; fix the idempotency key |
| Workflow cancelled, but its activity keeps running | The activity does not heartbeat; `TRY_CANCEL` did not wait for it |
| Cancel requested, workflow waits or completes normally | `WAIT_CANCELLATION_COMPLETED` on an activity that does not heartbeat or swallows the cancellation |

Prefer `cancel` to `terminate`; terminate skips cleanup. `reset` re-runs work
after the chosen event, so its activities must be idempotent. Confirm with the
user before terminating or resetting anything outside local development.

## Local development

`temporal server start-dev` runs a server and UI, in memory unless given
`--db-filename`. It is not for production. After an incompatible workflow edit,
terminate local executions instead of adding patches for them.
