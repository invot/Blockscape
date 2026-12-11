## CP4.4 — Review, commit confirmation, drafts and community overview (lane H)

- Files created:
  - `ui/community/community_overview.gd` (+ `.uid`) — read-only registry/parcel view for
    the flyout and the Review name default.
  - `ui/community/dev/cp44_probe.gd`, `ui/community/dev/cp44_probe_body.gd` (+ `.uid`) —
    720p windowed proof over the real `Main` scene.
  - `tests/test_cp44_hud_review.gd` (+ `.uid`).
- Files edited (all in lane H's grant):
  - `ui/community/community_planner_hud.gd`
  - `ui/community/community_planner_hud_host.gd`
  - `ui/flyout/flyout_content.gd` (Community tab rows only, plus the one context key they read)
- Tests added: `tests/test_cp44_hud_review.gd`, 101 assertions, all passing.
- Commands run (from the repo root):

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: 469 scripts, 0 parse failures` |
| `bash scripts/test.sh cp44_hud_review` | **0** | `tests: 101 assertions, 0 failures` |
| `bash scripts/test.sh cp15_hud` | **0** | `tests: 302 assertions, 0 failures` |
| `bash scripts/test.sh cp35_hud_panels` | **0** | `tests: 173 assertions, 0 failures` |
| `bash scripts/test.sh cp36` | **0** | `tests: 103 assertions, 0 failures` |
| `bash scripts/test.sh hud_binding` | **0** | `tests: 635 assertions, 0 failures` |
| `bash scripts/test.sh hud_chrome` | **0** | `tests: 519 assertions, 0 failures` |
| `bash scripts/test.sh architecture` | **0** | `tests: 813 assertions, 0 failures` |
| `bash scripts/test.sh` | **0** | `tests: 46135 assertions, 0 failures` |
| `"$(bash scripts/godot.sh)" --path . -s res://ui/community/dev/cp44_probe.gd` | **0** | `PROBE PASS cp44_hud_review_720p`, 25 checks, 4 screenshots |

Gate history: the first two runs of the shared gate failed on **other lanes' in-flight files**
(`systems/community/CommunityPlannerSession.gd`, `systems/community/commit/*`,
`generation/StreetSynth.gd`, `site/NeighbourSnap.gd` parse errors at 03:5x; later
`test_cp41_commit`, `test_cp42_site`, `test_cp45_presets`). My files always parsed
individually. After one retry cycle the full gate is green with no failures anywhere.

### What the HUD now does

- **Commit confirmation** from `snapshot.commit_confirm`: line items and amounts, `Total`,
  `Balance after`, one acknowledge checkbox per advisory, `Back` and `Commit`.
  `Confirm` is disabled until every advisory is acknowledged (`is_modal_confirm_enabled()`).
  Committing sends `confirm_commit` with the exact `quote_revision` the modal displayed.
- **Changed cost.** A refused `confirm_commit` makes the host refresh and call
  `CommunityPlannerHud.show_commit_refused()`: the modal reopens with the gold banner
  **"The plan's cost changed"**, the republished numbers, a reset acknowledgement and the
  new `quote_revision`. The hint strip repeats "The plan's cost changed."
- **Close with a dirty plan**: the Discard button opens a **Keep draft / Discard / Cancel**
  modal (`open_close_modal()`); `Keep draft` sends `keep_draft`, `Discard` sends `discard`,
  `Cancel` closes the modal with no intent. The CP1.5 contract is preserved: the title
  contains "Discard" and the primary button still sends `discard`. Plain Esc still falls
  through to the session cascade (CP2.1 review-fix), unchanged.
- **Name in Review**: a `LineEdit` seeded from `snapshot.name`, or
  `CommunityOverview.next_name()` → **"Community 3"** with two committed plans. Submitting or
  blurring a changed, non-empty value sends `set_name {name}`; an unchanged name sends nothing.
- **Presets in Streets**: a button per `snapshot.presets` row (label, description as tooltip),
  shown only on the Streets step and only when the list is non-empty. A press sends
  `apply_preset {preset, id}`.
- **Community overview** in the Community flyout: one card per committed plan
  (`name`, `lots · built · m²`) with **Edit** / **Delete**, and one card per kept draft
  (`name (draft)`) with **Resume**.

### Interface handoffs (names and signatures created for later prompts)

```gdscript
# ui/community/community_overview.gd
class_name CommunityOverview extends RefCounted
static func rows() -> Array[Dictionary]     # {id, name, lots, built_lots, area_m2, is_draft, summary}
static func count() -> int                  # committed plans
static func draft_count() -> int
static func next_name() -> String           # "Community %d" % (count + 1)

# ui/community/community_planner_hud.gd (new public surface)
func show_commit_refused() -> void
func open_close_modal() -> void
func get_modal_extra_button() -> Button
func get_commit_notice_text() -> String
func is_commit_modal_changed() -> bool
func get_advisory_checkbox_count() -> int
func get_advisory_checkbox(index: int) -> CheckBox
func is_modal_confirm_enabled() -> bool
func get_modal_line_texts() -> Array[String]
func get_name_field() -> LineEdit
func get_visible_presets() -> int
func get_preset_button(id: StringName) -> Button

# ui/flyout/flyout_content.gd
const COMMUNITY_EDIT := &"edit_community"
const COMMUNITY_DELETE := &"delete_community"
const COMMUNITY_RESUME := &"resume_draft"
static func community_action_id(action: StringName, community_id: StringName) -> StringName
static func community_action_parts(bus_action: StringName) -> Dictionary  # {action, community_id}
# current_context() gained "community_overviews": CommunityOverview.rows()
```

Snapshot keys the HUD reads from CP4.1/CP4.5 (all optional, all additive):

- `commit_confirm`: `items[{label, cents}]`, `total_cents`, `balance_after_cents`,
  `advisories[{reason|code}]`, `quote_revision`. Falls back to `quote` + `revision` when absent.
- `presets`: `[{id, label, description?}]`. `name`: the plan's name.
- `apply_preset` payload: `{preset: id, id: id}` (both spellings sent, as `set_param` already does).

### Visual check (windowed, 1280×720)

Ran, with screenshots in `agent-runs/community-planner/wave-4/evidence/`:

| Shot | What it shows |
|---|---|
| `cp44_720p_commit_modal.png` | real district behind the modal; lines, Total `$12,500`, Balance after, unchecked advisory, Back/Commit, all inside 720p |
| `cp44_720p_changed_cost.png` | gold "The plan's cost changed", Total `$15,000`, Streets `$13,500`, Fresh acknowledgement, hint strip repeats it |
| `cp44_720p_close_modal.png` | "Discard this plan?" with Keep draft (focused, label legible), Discard, Cancel |
| `cp44_720p_community_overview.png` | real flyout: Sunny Park / Cedar Row with Edit+Delete, Mill Creek (draft) with Resume |

**Limitation, stated plainly:** the planner session still cannot commit (CP4.1 landed mid-run
but this proof binds a fake session to the real HUD host), so the windowed check proves the HUD
half — layout at 720p, exact intents, rows a player sees — **not** a charged, committed
community. The integrated commit/undo/redo windowed check remains the integrator's.
The third flyout card is clipped at the right edge of a 720p window (the drawer scrolls
horizontally by design); the Resume button is reachable, not fully visible.

### Defects found and fixed during verification

1. **Focused pill lost its label.** `ThemeBuilder` gives `PillButton` no `font_focus_color`, so a
   focused pearl pill drew its text in the default white (the close modal's "Keep draft" was
   blank in the first 720p shot). Worked around per button inside the modal; the theme itself is
   `ui/theme/**`, outside this grant.
2. **`CommunityPlan` inherits an empty `get_name()`**, and `WorldRead.read_member()` tries methods
   before properties, so the overview fell back to generated names. `CommunityOverview` now reads
   the `name` property first.

### Proposed contract requests (for the integrator to file; I did not edit CONTRACT-REQUESTS.md)

**CR-A — `EventBus.action_requested` cannot carry `{community_id}`.**
- Requested by: lane H (CP4.4).
- Why: the flyout signal and the bus carry an id only (`action_requested(id, target: Object)`),
  and `HUDRoot._on_flyout_action` forwards only `tool:`/`launch:` ids with a null target.
  `ui/chrome/flyout_drawer.gd` and `ui/HUDRoot.gd` are outside this grant.
- Proposed signature: `signal action_requested(action_id: StringName, payload: Dictionary)` on
  `FlyoutDrawer`, or `EventBus.action_payload(action_id, payload: Dictionary)`; additive.
- Fallback used: the community travels inside the action id —
  `launch:edit_community:community_3` → bus `edit_community:community_3`, split by
  `FlyoutContent.community_action_parts()` (the `music_track:` convention).
- Blocks: nothing. **CP5.2/CP5.1 must split the bus id on `:`** to recover
  `{community_id}` for `edit_community`, `delete_community` and `resume_draft`.

**CR-B — a refused `confirm_commit` must republish `commit_confirm`.**
- Requested by: lane H (CP4.4), caller `CommunityPlannerHudHost.submit()` → `show_commit_refused()`.
- Why: the changed-cost state reads the refreshed snapshot; if CP4.1 clears `commit_confirm` on
  refusal, the modal falls back to `quote` and `quote_revision: 0`.
- Proposed behaviour (no signature change): on refusal set `commit_confirm` to the re-prepared
  quote, advisories and new revision.
- Fallback: `quote` items + `revision`; reconciling CP4.1 already does this in `tests/test_cp41_commit.gd`.
- Blocks: nothing (HUD degrades).

**CR-C — `keep_draft` should close the session.**
- Requested by: lane H (CP4.4), caller `CommunityPlannerHud._on_modal_extra()`.
- Why: the host hides its shell on an accepted `keep_draft` (`ENDING_ACTIONS`), but the current
  session keeps `active == true`, so the world still has an open planner behind a closed HUD.
- Proposed: `keep_draft` keeps the draft and sets `active = false` (as `discard` already does).
- Fallback: host-side hide; the session stays open until another close.
- Blocks: nothing; matters for CP5.2's close/reopen loop.

### Known gaps / remaining work

- Integrated windowed commit through the modal (real session, treasury, undo/redo) — integrator.
- Real registry rows in the proof show `0 lots · 0 built · 0 m²` because the probe seeds no
  parcels; the numbers path is covered by `test_overview_lists_two_communities_and_both_actions`.
- The theme's missing `font_focus_color` for `PillButton` still affects every other focused pill in
  the game (lane H, `ui/theme/**`).
- `WorldRead.road_profile_library()` raises "Left operand of `is` is a previously freed instance"
  when a freed road network survives in `RoadService` between suites (`ui/world_read.gd:177`).
  My test now uses the pure `tabs_for()` builder to avoid it; the latent bug is unfixed (lane H).
- `community_at`, edit/delete/resume behaviour are not implemented here — CP5.2 owns them; the rows
  only send the intents.
- No git operations were run; the checkout was not mutated (only `git status` for this report).
- Follow-up (after the CP4.1 720p gate showed 30+ acknowledgements): a single accessible
  **Acknowledge all N advisories** control for multi-advisory modals — see
  `CP4.4.followup.report.md`.
