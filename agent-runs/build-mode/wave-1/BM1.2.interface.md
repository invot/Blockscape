# BM1.2 interface (lane B): builder state for the HUD

Status: implemented and tested (`tests/test_bm1_2_b.gd`). Everything is additive; old keys keep their meaning unless marked **changed**.
The HUD still knows the session only by shape: `get_snapshot()`, `request_action()`, `list_designs()`, signals.

## 1. New snapshot keys (`BlockSession.get_snapshot()`)
| Key | Type | Meaning |
|---|---|---|
| `can_build` **changed** | bool | False also when Build/Apply is not offered: title builder, nothing changed yet, a shell made in the detailed editor. Enter follows the same rule |
| `build_reason` | String | Why `can_build` is false, ready to show. Empty when it is true |
| `applied_state` | StringName | `&"new"` not built yet, `&"same"` equals the standing building, `&"changed"` unapplied edits |
| `saved_state` | StringName | `&"unsaved"` not in My designs, `&"saved"` My designs holds exactly this, `&"changed"` My designs holds an older version |
| `draft_state` | StringName | `&"none"`, `&"pending"` (written within a second), `&"kept"` (on disk), `&"memory"` (this run only), `&"failed"` |
| `recovery` | Dictionary | `{"state": &"none" / &"restored" / &"stale", "text": String}`. Show `text` while `state` is not `&"none"`. Cleared by the next edit or `dismiss_recovery` |
| `can_discard` | bool | `discard_draft` would do something |
| `source_kind` | StringName | the standing building's origin: `&""` new, `&"blocks"`, `&"plain"` (Apply asks twice), `&"authored"` (Apply refused, offer Fine-tune) |
| `can_fine_tune` | bool | `advanced` opens the detailed Studio |
| `snap_m` | float | grid step of a drag: 0.5, or 0.25 while Shift is held |
| `selected_id` | int | selected part id, 0 = none. `selected` (the part's fields) is unchanged |

`dirty` now means "differs from the saved/standing state it opened with", so undoing back to the start clears it for a standing building.

## 2. New actions (`request_action(action, payload)`)
| Action | Effect |
|---|---|
| `discard_draft` | Throw the unfinished work away: back to the standing building, or a fresh starter house. One undo step; the stored draft is deleted |
| `dismiss_recovery` | Hide the recovery line, keep the work |
| `frame_selection` | `F`: frame the selected part, or the building when none is selected |
| `frame` | `Home`: frame the whole building (unchanged). The **Center** button's tooltip should say Home |
| `advanced` | existing: Fine-tune in the detailed Studio. No HUD button offers it today; needed for `source_kind == &"authored"` |

`undo`/`redo` return false while a slider stroke or pointer gesture is open. `begin_stroke`/`end_stroke` still wrap a slider; a stroke that ends where it began leaves no step.

## 3. Live gesture (cheap; do not call `get_snapshot()` from it)
```gdscript
signal gesture_changed(gesture: Dictionary)
var gesture: Dictionary   # {} when nothing is held or aimed
# {"kind": &"draw" / &"move" / &"resize" / &"raise" / &"paint" / &"build" / &"orbit" / &"pan" / &"aim",
#  "held": bool, "ok": bool, "reason": String, "size": Vector2 (metres), "floors": int,
#  "snap_m": float, "at": Vector2 (pointer, builder pixels)}
```
`ok == false` with a `reason` is a blocked gesture: show the reason near `at`. `&"aim"` is a shape tool hovering with no button down.

## 4. Messages
`message_posted(text)` is unchanged. Read `session.message_level` in the handler: `&"info"`, `&"success"`, `&"warning"`, `&"error"`.

## 5. Shelf
`list_designs()` may return a leading group `"Unfinished"`: recovered drafts whose building or lot is gone or changed, and designs replaced before they were saved. Ids start with `draft:`. `load_design` and `preview_mesh` accept them, so the shelf needs no change.

## 6. Keys, focus, gestures
- The builder does not see keys while a `LineEdit`/`TextEdit` has focus. A click on the canvas releases that focus first, and so do Close, Build and Save, so a typed name is committed by your `focus_exited` handler.
- Held gesture: every key but `Esc` is ignored. `Esc`: templates, held gesture, tool, selection, close.
- Undo and redo repeat while held; `Ctrl+S`, `Ctrl+D` and everything else ignore repeats.
- `BlockBuilder.cancel_gesture(reason: StringName) -> void`, `has_held_gesture() -> bool`: same reasons and rules as BM1.3.
- Middle drag orbits, right drag pans, wheel zooms at the pointer. Defaults and settings are read from the district camera (BM1.3 section 3).
- Closing no longer asks twice: the work is kept as a draft. It asks only when the draft could not be written.
