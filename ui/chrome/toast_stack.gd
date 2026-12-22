class_name ToastStack
extends Control
## Right-edge notice stack (HUD v2 §1, UX1.3): newest at the bottom, rising from
## just above the bottom panel's right block. One card handles both sources:
## EventBus.toast(severity, message) becomes {"text": message, "severity": severity}
## and EventBus.notice_posted(notice) is used as given (PLAN §3.1).
##
## At most MAX_TOASTS cards show; a 4th pushes out the oldest non-sticky card.
## Identical text within MERGE_WINDOW seconds merges into one card with a ×N count.
## Lifetime, hover pause and merge are advanced through advance_time(), so they are
## testable headless. The history panel (NoticeLog) and its footer button live in
## this subtree; fit() includes them in size.y so HUDRoot._place_toasts docks the
## whole stack above the bottom panel without any HUD root change.

const MAX_TOASTS := 3
const MERGE_WINDOW := 1.0
const BLOCK_GAP := float(Tokens.TOAST_GAP)
## Space kept above a visible planner review card so toasts never cover it.
const AVOID_GAP := float(Tokens.TOAST_GAP)
## History button hit size: Tokens.TOP_BUTTON (28 px).
const HISTORY_SIZE := float(Tokens.HIT_SIZE)
## Top-row panels the stack must stay below (duck-typed by node name).
const TOP_PANEL_NAMES: Array[StringName] = [&"ViewPanel", &"ToolStrip", &"MoneyPanel"]

var _column: VBoxContainer = null
var _cards: Array[ToastCard] = []
var _log: NoticeLog = null
var _history_button: IconButton = null
## Visible planner review card to clear, when one exists under the same HUD.
var _review_card: Control = null
## Cards detached during their own button signal are freed on the next idle (or on
## exit): Godot refuses to free an object while it is emitting.
var _retired: Array[ToastCard] = []
## Session clock advanced by advance_time(); drives the 1 s merge window.
var _clock := 0.0
## Cached top-row panels, resolved lazily for the free-space cap.
var _top_panels: Array[Control] = []
var _top_panels_resolved := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	if not EventBus.toast.is_connected(_on_toast):
		EventBus.toast.connect(_on_toast)
	if not EventBus.notice_posted.is_connected(_on_notice_posted):
		EventBus.notice_posted.connect(_on_notice_posted)
	if not EventBus.stack_changed.is_connected(_on_stack_changed):
		EventBus.stack_changed.connect(_on_stack_changed)
	var viewport := get_viewport()
	if viewport != null and not viewport.size_changed.is_connected(_on_environment_resized):
		viewport.size_changed.connect(_on_environment_resized)
	var parent_control := get_parent() as Control
	if parent_control != null and not parent_control.resized.is_connected(_on_environment_resized):
		parent_control.resized.connect(_on_environment_resized)


func _on_environment_resized() -> void:
	if is_inside_tree():
		call_deferred(&"fit")


func _on_toast(severity: int, message: String) -> void:
	push_notice({"text": message, "severity": severity})


func _on_notice_posted(notice: Dictionary) -> void:
	push_notice(notice)


func _on_stack_changed(_can_undo: bool, _can_redo: bool) -> void:
	for card in _cards:
		card.refresh_actions()
	fit()


func _process(delta: float) -> void:
	_flush_retired()
	advance_time(delta)
	if _review_card != null and is_instance_valid(_review_card) and _review_card.is_visible_in_tree():
		fit()


func _exit_tree() -> void:
	_flush_retired()


func push_toast(severity: int, message: String) -> ToastCard:
	return push_notice({"text": message, "severity": severity})


## Render one notice (PLAN §3.1) and record it in the history. Returns the card, or
## null when all three slots are sticky and the notice stays only in history.
func push_notice(notice: Dictionary) -> ToastCard:
	if _column == null:
		_build()
	if _log != null:
		_log.record(notice)
	if _history_button != null and not _history_button.visible:
		_history_button.visible = true
	var text := str(notice.get("text", ""))
	var severity := clampi(int(notice.get("severity", 0)), 0, 2)

	# Identical text within 1 s bumps the count instead of stacking.
	for index in range(_cards.size() - 1, -1, -1):
		var existing := _cards[index]
		if existing.get_message() == text and _clock - existing.event_clock <= MERGE_WINDOW:
			existing.event_clock = _clock
			existing.merge_repeat()
			fit()
			return existing

	if _cards.size() >= MAX_TOASTS:
		var evict_index := -1
		for index in _cards.size():
			if not _cards[index].is_sticky():
				evict_index = index
				break
		if evict_index < 0:
			# All three are sticky: they stay until dismissed, so the new card stays
			# in history only and the visible stack keeps its cap.
			fit()
			return null
		var evicted: ToastCard = _cards[evict_index]
		_cards.remove_at(evict_index)
		_discard_card(evicted)

	var card := ToastCard.new()
	var cap := float(Tokens.TOAST_WIDTH)
	if size.x > 0.0:
		cap = minf(cap, size.x)
	card.set_max_width(cap)
	card.setup_notice(notice)
	card.event_clock = _clock
	card.size_flags_horizontal = Control.SIZE_SHRINK_END
	_column.add_child(card)
	card.dismissed.connect(_on_card_dismissed)
	card.undo_requested.connect(_on_card_undo)
	card.show_me_requested.connect(_frame_focus)
	_cards.append(card)
	fit()
	call_deferred("fit")
	return card


func advance_time(delta: float) -> void:
	_clock += delta
	for i in range(_cards.size() - 1, -1, -1):
		if _cards[i].advance_time(delta):
			var card := _cards[i]
			_cards.remove_at(i)
			_discard_card(card)
	fit()


func clear() -> void:
	for card in _cards:
		_discard_card(card)
	_cards.clear()
	fit()


func clear_history() -> void:
	if _log != null:
		_log.clear()


func get_toast_count() -> int:
	return _cards.size()


func get_messages() -> Array[String]:
	var messages: Array[String] = []
	for card in _cards:
		messages.append(card.get_message())
	return messages


func get_cards() -> Array[ToastCard]:
	return _cards


func get_column() -> VBoxContainer:
	return _column


func get_log() -> NoticeLog:
	return _log


func get_history_button() -> IconButton:
	return _history_button


func is_history_open() -> bool:
	return _log != null and _log.is_open()


## Toggle the history panel open/closed. Returns the new open state.
func toggle_history() -> bool:
	if _log == null:
		return false
	var open := _log.toggle()
	if _history_button != null:
		_history_button.set_tint(Tokens.INK_900 if open else Tokens.INK_700)
	fit()
	return open


func _on_card_dismissed(card: ToastCard) -> void:
	_remove_card(card)


## Undo from a card calls CommandStack.undo() and closes the card.
func _on_card_undo(card: ToastCard) -> void:
	CommandStack.undo()
	_remove_card(card)


func _remove_card(card: ToastCard) -> void:
	var index := _cards.find(card)
	if index >= 0:
		_cards.remove_at(index)
	if is_instance_valid(card):
		_discard_card(card)
	fit()


## Detach first so the column's minimum height drops at once. A card detached from
## its own button signal cannot be freed until the signal returns, so queue it and
## flush on the next idle, the next process tick, or on exit.
func _discard_card(card: ToastCard) -> void:
	if card == null or not is_instance_valid(card):
		return
	var parent := card.get_parent()
	if parent != null:
		parent.remove_child(card)
	card.hide()
	_retired.append(card)
	call_deferred("_flush_retired")


func _flush_retired() -> void:
	if _retired.is_empty():
		return
	var pending := _retired.duplicate()
	_retired.clear()
	for card in pending:
		if is_instance_valid(card):
			if card.get_parent() != null:
				card.get_parent().remove_child(card)
			card.queue_free()


## Duck-typed Show me: frame the point through the active camera. The root
## viewport's camera answers in tests and in a plain window; the live world camera
## sits in the world SubViewport, so fall back to WorldRefs when the root has none.
func _frame_focus(focus: Vector3) -> bool:
	var camera := _active_camera()
	if camera == null or not camera.has_method(&"frame_position"):
		return false
	camera.call(&"frame_position", focus, 30.0)
	return true


func _active_camera() -> Camera3D:
	var viewport: Viewport = get_viewport() if is_inside_tree() else null
	var camera: Camera3D = viewport.get_camera_3d() if viewport != null else null
	if camera != null:
		return camera
	var refs := WorldRefs.current
	if refs != null and is_instance_valid(refs) and refs.camera != null:
		return refs.camera
	return null


func _build() -> void:
	if _column != null:
		return
	_column = VBoxContainer.new()
	_column.name = "Column"
	_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_theme_constant_override("separation", 8)
	add_child(_column)

	_log = NoticeLog.new()
	_log.name = "NoticeLog"
	_log.visible = false
	add_child(_log)
	_log.show_me_requested.connect(_frame_focus)

	_history_button = IconButton.new()
	_history_button.name = "HistoryButton"
	_history_button.visible = false
	add_child(_history_button)
	# IconButton._ready() sets 30; the stack's minimum hit size is 28.
	_history_button.custom_minimum_size = Vector2(HISTORY_SIZE, HISTORY_SIZE)
	_history_button.setup(&"ti-stack-2", "Notice history", 16.0)
	_history_button.pressed.connect(toggle_history)
	fit()


## The stack is not a container, so it grows itself when its blocks change. The
## column is deliberately unanchored: setting an anchored Control's size would be
## undone by the anchor layout on the next parent resize. Top to bottom: history
## panel (when open), card column, history button at the foot.
func fit() -> void:
	if _column == null:
		return
	var width := size.x
	if width <= 0.0 or width > float(Tokens.TOAST_WIDTH):
		width = float(Tokens.TOAST_WIDTH)
	var has_log := _log != null and _log.visible
	var has_button := _history_button != null and _history_button.visible
	# Keep the whole stack (cards, history panel and button) above a visible
	# planner review card. HUDRoot._place_toasts anchors the stack's bottom edge,
	# so extra height at the foot lifts the content without moving the anchor.
	var bottom_clearance := _review_card_clearance() if is_inside_tree() else 0.0
	var max_content := _max_content_height(bottom_clearance)

	var column_height := _column_height()
	if has_log:
		_log.set_max_height(0.0)
	var log_height := _log.desired_height() if has_log else 0.0
	if max_content > 0.0:
		# Fit the free space between the top strip and the bottom anchor: shrink the
		# history list first (its ScrollContainer keeps all rows reachable), then
		# degrade the card area by dropping the oldest non-sticky card if still needed.
		if has_log:
			var room := max_content - _fixed_height(column_height, has_log, has_button)
			if room < log_height:
				_log.set_max_height(maxf(room, _log.min_height()))
				log_height = _log.desired_height()
		var fixed := _fixed_height(column_height, has_log, has_button)
		var guard := 0
		while fixed + log_height > max_content + 0.01 and guard < MAX_TOASTS:
			guard += 1
			var evict_index := -1
			for index in _cards.size():
				var candidate := _cards[index]
				if not candidate.is_sticky() and candidate.is_layout_settled():
					evict_index = index
					break
			if evict_index < 0:
				# A card that has not been laid out yet is never evicted for its
				# temporary width-0 label height; fit again once layout has run.
				if _has_unsettled_card() and is_inside_tree():
					call_deferred(&"fit")
				break
			var evicted: ToastCard = _cards[evict_index]
			_cards.remove_at(evict_index)
			_discard_card(evicted)
			column_height = _column_height()
			fixed = _fixed_height(column_height, has_log, has_button)
			if has_log:
				_log.set_max_height(maxf(max_content - fixed, _log.min_height()))
				log_height = _log.desired_height()

	var y := 0.0
	if has_log:
		_log.position = Vector2.ZERO
		_log.size = Vector2(width, log_height)
		y += log_height + BLOCK_GAP
	_column.position = Vector2(0.0, y)
	if _column.size != Vector2(width, column_height):
		_column.size = Vector2(width, column_height)
	y += column_height
	if has_button:
		if column_height > 0.0:
			y += BLOCK_GAP
		_history_button.size = Vector2(HISTORY_SIZE, HISTORY_SIZE)
		_history_button.position = Vector2(width - HISTORY_SIZE, y)
		y += HISTORY_SIZE
	var total_height := y + bottom_clearance
	if absf(size.y - total_height) > 0.001:
		size.y = total_height


## Card column height from each card's measured height plus the column gap.
## Uses the card's own measurement while it is not laid out yet, because a
## wrapped Label reports its height at width 0 until the first layout pass.
func _column_height() -> float:
	var total := 0.0
	var count := 0
	for card in _cards:
		if card == null or not is_instance_valid(card):
			continue
		var card_height := card.measured_height()
		if card_height <= 0.0:
			card_height = card.get_combined_minimum_size().y
		total += card_height
		count += 1
	if count > 1:
		total += float(_column.get_theme_constant(&"separation")) * float(count - 1)
	return total


func _has_unsettled_card() -> bool:
	for card in _cards:
		if card != null and is_instance_valid(card) and not card.is_layout_settled():
			return true
	return false


## Height of everything except the history list: cards, gaps and the history button.
func _fixed_height(column_height: float, has_log: bool, has_button: bool) -> float:
	var total := column_height
	if has_log:
		total += BLOCK_GAP
	if has_button:
		if column_height > 0.0:
			total += BLOCK_GAP
		total += HISTORY_SIZE
	return total


## Free height between the stack's bottom anchor and the top strip. Returns 0 when
## the stack is not laid out against a HUD (standalone tests keep the old growth).
func _max_content_height(bottom_clearance: float) -> float:
	if not is_inside_tree():
		return 0.0
	var top_reserve := _top_reserve()
	if _is_bottom_anchored():
		var anchor_bottom := global_position.y + size.y
		if anchor_bottom <= 0.0:
			return 0.0
		return maxf(anchor_bottom - bottom_clearance - top_reserve, 0.0)
	if top_reserve > 0.0:
		return maxf(get_viewport_rect().size.y - bottom_clearance - top_reserve, 0.0)
	return 0.0


## HUDRoot docks the stack's bottom edge above the bottom panel and lets it grow
## upward; standalone stacks added to the root in tests do not.
func _is_bottom_anchored() -> bool:
	var parent := get_parent()
	return parent != null and parent.has_method(&"layout_for_size") and parent.has_method(&"get_toast_stack")


## Lowest visible top-strip panel edge that overlaps the stack horizontally, plus
## the standard gap. Reads the live rects of ViewPanel / ToolStrip / MoneyPanel.
func _top_reserve() -> float:
	if not is_inside_tree():
		return 0.0
	var stack_left := global_position.x
	var stack_right := stack_left + (size.x if size.x > 0.0 else float(Tokens.TOAST_WIDTH))
	var reserve := 0.0
	for panel in _resolve_top_panels():
		if panel == null or not is_instance_valid(panel) or not panel.is_visible_in_tree():
			continue
		var rect := panel.get_global_rect()
		if rect.size.y <= 0.0 or rect.end.y <= 0.0:
			continue
		if rect.end.x <= stack_left or rect.position.x >= stack_right:
			continue
		reserve = maxf(reserve, rect.end.y)
	if reserve > 0.0:
		reserve += BLOCK_GAP
	return reserve


func _resolve_top_panels() -> Array[Control]:
	if _top_panels_resolved:
		for panel in _top_panels:
			if not is_instance_valid(panel):
				_top_panels_resolved = false
				break
		if _top_panels_resolved:
			return _top_panels
	_top_panels.clear()
	var tree := get_tree()
	if tree == null:
		return _top_panels
	for panel_name in TOP_PANEL_NAMES:
		for node in tree.root.find_children(String(panel_name), "Control", true, false):
			if node is Control:
				_top_panels.append(node as Control)
				break
	_top_panels_resolved = true
	return _top_panels


func _review_card_clearance() -> float:
	if not is_inside_tree():
		return 0.0
	var review := _find_review_card()
	if review == null or not review.is_visible_in_tree():
		return 0.0
	var review_rect := review.get_global_rect()
	if not (global_position.x < review_rect.end.x and review_rect.position.x < global_position.x + size.x):
		return 0.0
	var anchor_bottom := global_position.y + size.y
	return maxf(anchor_bottom - review_rect.position.y + AVOID_GAP, 0.0)


## Duck-typed lookup of the planner's review card by its node name; the card
## belongs to the planner lane and is never touched, only read for its rect.
func _find_review_card() -> Control:
	if _review_card != null and is_instance_valid(_review_card):
		return _review_card
	_review_card = null
	var tree := get_tree()
	if tree == null:
		return null
	for node in tree.root.find_children("PlannerReviewCard", "", true, false):
		if node is Control:
			var candidate := node as Control
			if _review_card == null or candidate.is_visible_in_tree():
				_review_card = candidate
			if candidate.is_visible_in_tree():
				break
	if _review_card != null:
		if not _review_card.visibility_changed.is_connected(_on_review_card_changed):
			_review_card.visibility_changed.connect(_on_review_card_changed)
		if not _review_card.resized.is_connected(_on_review_card_changed):
			_review_card.resized.connect(_on_review_card_changed)
	return _review_card


func _on_review_card_changed() -> void:
	if is_inside_tree():
		call_deferred(&"fit")
