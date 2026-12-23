## BM1.2 — B · Builder history and recoverable drafts: report

**Revision.** `69cb682` (tag `build-mode-wave-1-start`) plus the wave's in-flight files. Nothing committed.

**Files edited.** `systems/building_editor/BlueprintLibrary.gd`, `BuildingRoot.gd`, `blocks/BlockBuilder.gd`, `blocks/BlockSession.gd`.
**Files created.** `systems/building_editor/build_mode/bm1_2_b/BlockDraftBook.gd`, `tests/test_bm1_2_b.gd` (+ `.uid`), `BM1.2.interface.md`, `BM1.2.evidence/` (probe, log, four screenshots), this report.

### What changed
| Finding | Result |
|---|---|
| Draft lost on restart; closing discarded edits | Drafts go through `&"build_drafts"` one second after a step, and at once on close, focus loss, mode change, window close and exit. Closing no longer asks twice unless the write failed |
| Template replacement | Unsaved work it replaces goes to a new shelf group, "Unfinished" |
| Stale or orphaned draft | Set aside as a free design on that shelf, never applied |
| CR-090 | Untouched Apply is a no-op. A shell with `authoring` is refused in the district and saved only as a copy. A plain shell needs a second press, for Apply and for Save |
| CR-092, builder half | `BlockBuilder.cancel_gesture(reason)`: Esc, right press, focus loss, dialog, mode change, lost release. Plan, selection and redo return; the late release does nothing |
| Swapped buttons | Middle orbits, right pans, wheel zooms at the pointer; pivots follow BM1.3's settings live. `F` selection, `Home` building |
| Key repeat | Only undo and redo repeat |
| Enter in the title's builder | Says why and saves nothing. Enter and the button share `build_status()` |
| `set_paint` without undo, selection lost on undo | Fixed. A step that changes nothing leaves no trace |
| New: Ctrl+Z right after opening a standing building replaced it with the starter cottage | Fixed: history starts at the building |
| New: a typed name was lost on Close, Build and Save | Fixed: the field is left first |

### Behaviour changes to know about
- **Build and Apply never overwrite a design in My designs.** Building a new design still adds it once. A refused Build no longer saves.
- **Save from a standing building makes a new design** the first time, then updates that one. Before, it overwrote the template the building came from, or hid a stock design.
- Buildings placed from the three creator stock designs (corner storefront, high-street tower, terrace porch) carry `authoring`, so blocks can no longer reshape them. That is CR-090 as written; Fine-tune is offered instead.

### Commands
| Command | Exit |
|---|---|
| `bash scripts/check.sh` | 0 |
| `bash scripts/test.sh bm1_2_b` | 0 (213 assertions) |
| `bash scripts/test.sh architecture` | 0 (962 assertions) |
| `bash scripts/test.sh`, first run | 1: only `test_ux12_input` failed, on `RTSCamera3D._drag_pan` while BM1.3 was changing it. That filter passes since |
| `bash scripts/test.sh`, second run | 0 (67,190 assertions, 0 failures) |
| `BM1.2.evidence/run.sh` make, edit, recover, title, title again | 0, every check passed |

### Windowed check
A scripted run with synthetic input, each phase its own process, on a throwaway user folder (`BM1.2.evidence/windowed.log`). Seen: a held drag taken back by focus loss, orbit, pan, held undo and redo, a second gesture cancelled, a release over the toolbar, Build closed with house and funds unchanged, the draft back after a real restart, one Apply (7,201,500 cents), one undo that restored house and funds.

**NOT RUN**
- A real Alt-Tab. The focus-out notification was sent by the probe.
- A real mouse or keyboard, including the operating system's own key repeat.
- The new-lot flow in the window. It is covered headless only (`test_building_on_a_lot_uses_up_its_draft_and_undoes_once`).
- `godot --path . -- --dev` by hand, and the combined check with BM1.4: the integrator's final gate.

### Interface
[BM1.2.interface.md](BM1.2.interface.md): snapshot keys, actions, `gesture_changed`, `message_level`, shelf rows. BM1.4 already reads it. BM1.1's store and BM1.3's settings are used as published.

### Contract requests
None.

### Known gaps
- Shift releases the half-metre snap to 0.25 m, the finest grid walls accept. Two part edges only 0.25 m apart share one grid line, so the outline can differ from the wall by that much.
- The builder keeps its own pitch range (about 5 to 83 degrees), wider than the district's 25 to 80, for low views.
- Left-drag on empty space still orbits, as before; the gesture table does not cover it.
- "Unfinished" designs stay until opened or discarded. The session accepts `discard_draft` with a row id, but the shelf has no button for it.
- After "Build it", the draft is deleted when that design is placed; cancelling the placement keeps it.
- For BM1.1: `CONTROLS.md` needs the new builder buttons, `F`/`Home` and the draft behaviour.
