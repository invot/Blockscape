extends Node
## Signal-only bus. Zero state, zero logic.
##
## Frozen v1 signal list: skills/01-architecture-contracts.md §3. Add signals, never
## re-sign one. Each signal is emitted only by its owning service.

# time
signal sim_tick(tick: int)
signal hour_changed(hour: int, day: int, month: int, year: int)
signal speed_changed(speed_index: int, paused: bool)

# money
signal funds_changed(balance_cents: int, delta_cents: int)
signal transaction_posted(amount_cents: int, reason: String)
signal insufficient_funds(required_cents: int, available_cents: int)

# commands / undo
signal command_committed(cmd: EditorCommand)
signal command_undone(cmd: EditorCommand)
signal command_redone(cmd: EditorCommand)
signal stack_changed(can_undo: bool, can_redo: bool)

# world mutations
signal terrain_edited(rect: Rect2)
signal road_network_changed()
signal parcel_changed(parcel_id: StringName)
signal parcel_removed(parcel_id: StringName)
signal building_placed(instance_id: StringName)
signal building_removed(instance_id: StringName)

# interaction
signal tool_activated(tool_id: StringName)
signal tool_deactivated(tool_id: StringName)
signal tool_options_changed()
signal selection_changed(target: Object)
signal hover_changed(target: Object)
signal action_requested(action_id: StringName, target: Object)

# ui / meta
signal ui_mode_changed(mode: StringName)
signal overlay_toggled(overlay_id: StringName, enabled: bool)
signal toast(severity: int, message: String)
signal save_completed(ok: bool)
signal objective_updated(objective_id: StringName, progress: float)

# usability pack seams (PLAN §3.1; additive)
signal notice_posted(notice: Dictionary)
signal setting_changed(key: StringName, value: Variant)
