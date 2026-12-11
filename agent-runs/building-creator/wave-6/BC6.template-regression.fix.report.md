# BC6 template ID collision — deterministic test repair

- Date: 2026-12-11
- Workspace: `D:/projects/Blockscape-creator`
- Scope: `tests/test_bc43_templates.gd` only
- Engine: `scripts/godot.sh` → `Godot 4.8.beta3.official.c51ff06e8`
- Input: `BC6.template-regression.review.md` and the follow-up brief "restart collision
  fixture"

## Verdict

**PASS.** The restart collision fixture now stores its own conflicting template, proves
the capture re-mints that id, and deletes both files before the next test runs. The
assertion that failed in the review (`the saved clash takes a free template id`) keeps
its strict `!=` form. The capture assertion keeps a strict `==` form against the id the
fixture itself stored. bc43 alone, the deliberate `--premint 1` case and the
`test_bc61_workflows.gd` → `test_bc43_templates.gd` order all pass with a fresh
`APPDATA`.

## Change (one file)

`tests/test_bc43_templates.gd`

1. **The fixture owns the conflict** (lines 955–985). It picks a free template id from a
   counter at 4096, skipping any id a blueprint file or a stored template already owns.
   It stores a captured template under that id and asserts the stored record keeps it.
   The incoming `Ids` counter cannot change the chosen id.
2. **The restart capture re-mints it** (lines 988–994). The counter is set to the same
   value, the capture runs, and `check_eq(capture_id, clash_handle)` is an exact match.
3. **The save must move to a free id** (lines 996–1001). `check_true(saved_id !=
   clash_handle)` is unchanged in form and strict.
4. **The fixture cleans up before the next test** (lines 1008–1011). The holder and clash
   files are deleted at the end of the section. This matters: in the first draft they
   stayed in the library until `run_all()` finished, and later tests observed the high
   ids while assembling, so the handle fixture saved `tmpl_35v`. The final run leaves
   the handle fixture at `tmpl_f` (15), its normal low range.
5. **The restart fixture's stored template is registered for cleanup** (line 843). The
   earlier version leaked `bp_bc43_restart_*.tres` on every run; `_keep(saved)` removes
   it with the rest of the file's fixtures.

No production, test-harness, ledger or Git change. The other lane's
`StudioLotContext.gd` / `BuildingStudio.gd` work was not touched.

## What I ran

Every run started with `cd /d/projects/Blockscape-creator`, used a new isolated
`APPDATA` and `LOCALAPPDATA` directory under `/tmp`, and invoked Godot through
`scripts/godot.sh`.

| Run | Command | Result | Exit |
|---|---|---|---|
| bc43 alone | `bash scripts/test.sh bc43_templates` | **347 assertions, 0 failures** | 0 |
| moved counter | ordered_runner `-- test_bc43_templates.gd --premint 1` | **347, 0** | 0 |
| ordered | ordered_runner `-- test_bc61_workflows.gd,test_bc43_templates.gd` | **630 total, 0 failures** (bc61 283/0, bc43 347/0) | 0 |

`grep -c '^FAIL'` is 0 in all three logs.

POST probe of the ordered run:

```
tmpl=0 templates=["tmpl_2","tmpl_corner_storefront","tmpl_f","tmpl_highstreet_tower","tmpl_terrace_porch"]
files=["bc61_plain.tres","bp_5.tres","bp_bc43_handle_15716_15.tres","bp_t.tres"]
```

No `bp_bc43_clash_holder_*`, `bp_bc43_clash_*` or `bp_bc43_restart_*` file remains. The
`bp_bc43_handle_*` file is the handle test's fixture; that leak is outside this task, but
its template id is now a normal low id.

## Local model

Bionic `qwen4-35b-a3b` on `127.0.0.1:1235` was reachable and asked first, per
`AGENTS.md` §3. It returned an empty `content` field (reasoning only; `max_tokens`
exhausted) and no usable answer, as in the review. No escalation.

## Limits

- The full suite was not run. The brief asked for bc43 alone and the two reproduction
  modes. bc43 sorts before the contaminating file in the normal order, so the full-suite
  result is not covered here.
- The ordered run's bc61 assertion count is 283, up from 227 in the review's run; that
  is bc61's own scene coverage after the other lane's repair, not this file. bc43 is
  347/0 in both the alone and ordered runs.
- `bp_bc43_handle_*.tres` still survives the file run. It is the handle fixture's file,
  not the restart collision fixture; changing it was outside this brief.
- I did not view any UI; this change is headless test code only.

## Evidence (`shots/bc6_template_regression/`, gitignored)

| File | Content |
|---|---|
| `fix2_alone.log` | bc43 alone, fresh APPDATA: 347/0, exit 0 |
| `fix2_premint.log` | `--premint 1`: 347/0, exit 0 |
| `fix2_ordered.log` | bc61 → bc43: 630/0, exit 0, including PRE/POST probes |
| `fix_alone.log`, `fix_premint.log`, `fix_ordered.log` | first draft, before the early deletion; kept for comparison |
| `ordered_runner.gd`, `fix_check.gd` | existing review tools, unchanged |

Reproduction:

```bash
cd /d/projects/Blockscape-creator
RUN=/tmp/bc43_fix_check
rm -rf "$RUN" && mkdir -p "$RUN/appdata" "$RUN/local"
export APPDATA="$(cygpath -w "$RUN/appdata")"
export LOCALAPPDATA="$(cygpath -w "$RUN/local")"
bash scripts/test.sh bc43_templates

"$(bash scripts/godot.sh)" --headless --path . \
  -s res://shots/bc6_template_regression/ordered_runner.gd \
  -- test_bc43_templates.gd --premint 1
"$(bash scripts/godot.sh)" --headless --path . \
  -s res://shots/bc6_template_regression/ordered_runner.gd \
  -- test_bc61_workflows.gd,test_bc43_templates.gd
```
