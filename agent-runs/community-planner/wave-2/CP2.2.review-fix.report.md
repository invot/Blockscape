# CP2.2 review-fix — stale delivery, revision sequencing, plain handoff, shutdown

- **Outcome:** PASS. Five review findings fixed in `PreviewPipeline.gd`, each covered by a new
  test; the 4.8-beta3 PREDELETE error is gone from the test log.
- **Checkout:** shared Wave 2 checkout, no git mutation. CP2.1 files untouched.
- **Model routing:** Tier 1 local.

## Findings and fixes

### 1. Deferred delivery could emit a stale result

`poll()` accepted A and queued `call_deferred("deliver_pending")`. If B was submitted before the
deferred call ran, `deliver_pending()` still emitted A, painting an older plan over the newer
request.

Fix: `deliver_pending()` now returns unless `_latest_revision == _requested_revision`. The newer
job delivers its own result; A is never emitted.

Test `test_deferred_delivery_never_emits_a_stale_result`: submit A → poll until A is accepted →
submit B → `deliver_pending()` → **0 emissions**; poll until B is accepted → `deliver_pending()`
→ exactly `[rev_b]`.

### 2. `evaluate_now()` with an explicit revision could poison the sequence

`evaluate_now()` accepted a caller revision (say 11) into `_latest` while `_requested_revision`
stayed at 1. Every later `submit()` produced a revision below 11, `_accept()` ignored it, and
`deliver_pending()` never emitted again.

Fix: an explicit revision **above** the pipeline's sequence is adopted
(`_requested_revision = revision`), so the pending older job is discarded as stale and later
submits continue above it. A revision below the sequence is still evaluated and returned, but
`_accept()`'s existing guard keeps it from regressing `get_latest()`. The no-revision path is
unchanged (bump and accept).

Test `test_evaluate_now_explicit_revision_cannot_poison_sequencing`: submit A (rev 1), then
`evaluate_now` with revision 11 → latest 11; the pending A job is discarded; `submit()` returns
12 and is delivered; delivery log is `[12]`.

### 3. Plain copied snapshots and worker handoff

- `submit()` and `evaluate_now()` deep-copy and validate the snapshot with the new
  `PreviewPipeline.is_plain()` (primitives, vectors/transforms, packed arrays, and arrays/
  dictionaries of those; Objects, Resources and Callables are rejected). A non-plain snapshot is
  refused: `submit()` returns 0 (the session already ignores 0) and `evaluate_now()` returns `{}`.
- The worker handoff now copies the previous result (`_task_previous = _previous.duplicate(true)`)
  and validates both sides. `_previous` is also `_latest`, which `get_latest()` hands to callers,
  so sharing it across threads was not safe. Measured cost: **1.53 ms** per job on the 126-lot
  fixture; the warm path is ~11.8 ms (was 10.3 ms, still 4× better than the 46.9 ms baseline).

Test `test_snapshots_are_plain_copies`: a plan snapshot is plain; a snapshot containing a `Node`
is refused by both paths; mutating the caller's snapshot after `submit()` does not change the
evaluated lot count; the worker result is plain.

### 4. Shutdown with a pending job

`shutdown()` is now idempotent, waits for the running task, clears the handoff dictionaries, and
`has_pending()` returns false once shut down. `deliver_pending()` never emits after shutdown.

Test `test_shutdown_with_pending_job_is_clean`: submit → `poll()` (job running) → `shutdown()` →
`has_pending()` false, `deliver_pending()` emits nothing, `get_latest()` is empty.

### 5. PREDELETE shutdown error (CP2.1 P3)

The old handler called `shutdown()` from `NOTIFICATION_PREDELETE`; on 4.8-beta3 that logs
`Attempt to call function 'shutdown' in base 'null instance'`. A first inline version still
touched the `_on_process_frame` method reference and logged
`Invalid access to property or key '_on_process_frame' on a base object of type 'null instance'`
(9 lines in the cp22 run). The final handler touches only fields and static APIs: it sets
`_shut_down`, waits for a pending task, and increments a static counter. Godot removes the
`process_frame` connection itself when the object is freed.

Test `test_predelete_with_pending_job_is_clean`: create a pipeline, submit, `poll()` (job
running), drop the reference, wait for `get_predelete_count()` to advance. The cp22 run now has
**zero** `SCRIPT ERROR` lines.

## Checks

| Command | Exit | Evidence |
|---|---|---|
| `bash scripts/check.sh` | 0 | `check: 431 scripts, 0 parse failures` |
| `bash scripts/test.sh cp22_preview` | 0 | `151 assertions, 0 failures` (was 131; +20 for the five review tests) |
| `bash scripts/test.sh architecture` | 0 | `759 assertions, 0 failures` |
| `bash scripts/test.sh cp25` | 0 | `265 assertions, 0 failures` |
| windowed probe | 0 | `PROBE OK`, `lots=81 blocks=4 street_m=250.4 quote_cents=2648112 issues=18` |

`test.sh cp21` remains red in the shared checkout (6 Escape-cascade failures in a file that uses
`FakePipeline` and never calls this pipeline); unchanged from the follow-up report and not caused
by these edits.

## Contract

No frozen signature changed. Additive surface: `PreviewPipeline.is_plain(value)`,
`PreviewPipeline.get_predelete_count()`. `submit()` returns 0 and `evaluate_now()` returns `{}`
for a non-plain snapshot — a new refusal for invalid input, not a change for valid input.
`get_latest()`, `get_latest_revision()`, `get_delivery_log()`, `get_stats()`, `has_pending()`,
`shutdown()` and the `result_ready(revision, result)` signal keep their shapes.

## Files touched

- `systems/community/pipeline/PreviewPipeline.gd` — stale-delivery guard, explicit-revision
  adoption, plain-copy validation, previous-result copy at handoff, idempotent shutdown,
  guarded PREDELETE, `is_plain`, `get_predelete_count`.
- `tests/test_cp22_preview.gd` — five review tests.
- No CP2.1 file, no `docs/CONTRACT-REQUESTS.md`, no git mutation.
