extends "res://tests/TestCase.gd"
## Command pattern: push, refusal, undo/redo, depth, merge, reentrancy, clear.
## Contract: skills/01-architecture-contracts.md §4.

const MAX_DEPTH := 100


class FakeCommand extends EditorCommand:
	var value: int = 0
	var execute_count: int = 0
	var undo_count: int = 0
	var fail_execute: bool = false
	var fail_undo: bool = false
	var on_execute: Callable = Callable()
	var on_undo: Callable = Callable()

	func _init(p_name: StringName = &"fake", p_value: int = 0) -> void:
		super(p_name, 0)
		value = p_value

	func execute() -> bool:
		execute_count += 1
		if not on_execute.is_null():
			on_execute.call()
		return not fail_execute

	func undo() -> bool:
		undo_count += 1
		if not on_undo.is_null():
			on_undo.call()
		return not fail_undo

	func can_merge_with(other: EditorCommand) -> bool:
		return other is FakeCommand and other.command_name == command_name

	func merge_with(other: EditorCommand) -> void:
		var fake := other as FakeCommand
		if fake != null:
			value += fake.value


## Charges a signed cost in execute() and refunds it in undo(), so a merged stroke
## proves the money contract, not just the geometry merge.
class CostlyCommand extends FakeCommand:
	func _init(p_name: StringName = &"stroke", cost: int = 0) -> void:
		super(p_name, 0)
		cost_cents = cost

	func execute() -> bool:
		if fail_execute:
			return false
		execute_count += 1
		if cost_cents != 0:
			EconomyManager.deduct(-cost_cents, String(command_name))
		return true

	func undo() -> bool:
		undo_count += 1
		if cost_cents != 0:
			EconomyManager.credit(-cost_cents, String(command_name))
		return true

	func merge_with(other: EditorCommand) -> void:
		var other_costly := other as CostlyCommand
		if other_costly != null:
			cost_cents += other_costly.cost_cents


## Applies its signed cost and records its own order, so a group can prove the member
## order, the reverse-order undo, the redo order and an exact refund.
class TracedCostlyCommand extends EditorCommand:
	var order: Array = []
	var applied := false
	var fail_execute := false

	func _init(p_name: StringName, cost: int, p_order: Array) -> void:
		super(p_name, cost)
		order = p_order

	func execute() -> bool:
		if fail_execute or applied:
			return false
		applied = true
		if cost_cents != 0:
			EconomyManager.deduct(-cost_cents, String(command_name))
		order.append(String(command_name))
		return true

	func undo() -> bool:
		if not applied:
			return false
		applied = false
		if cost_cents != 0:
			EconomyManager.credit(-cost_cents, String(command_name))
		order.append("%s:undo" % String(command_name))
		return true


func _reset() -> void:
	CommandStack.clear()
	CommandStack.max_depth = MAX_DEPTH


func test_commit_pushes_and_emits() -> void:
	_reset()
	var committed: Array = []
	var stack_events: Array = []
	var on_commit := func(cmd: EditorCommand) -> void: committed.append(cmd)
	var on_stack := func(can_undo: bool, can_redo: bool) -> void: stack_events.append([can_undo, can_redo])
	EventBus.command_committed.connect(on_commit)
	EventBus.stack_changed.connect(on_stack)

	var command := FakeCommand.new(&"first", 5)
	var ok := CommandStack.commit(command)

	EventBus.command_committed.disconnect(on_commit)
	EventBus.stack_changed.disconnect(on_stack)
	check_true(ok, "commit returns true")
	check_eq(command.execute_count, 1, "execute called once")
	check_eq(CommandStack.get_undo_count(), 1, "undo depth is 1")
	check_eq(CommandStack.get_redo_count(), 0, "redo is empty")
	check_eq(committed.size(), 1, "one command_committed")
	check_eq(stack_events, [[true, false]], "one stack_changed(true,false)")


func test_refused_command_leaves_no_trace() -> void:
	_reset()
	var committed: Array = []
	var on_commit := func(cmd: EditorCommand) -> void: committed.append(cmd)
	EventBus.command_committed.connect(on_commit)

	var command := FakeCommand.new(&"refused")
	command.fail_execute = true
	var ok := CommandStack.commit(command)

	EventBus.command_committed.disconnect(on_commit)
	check_false(ok, "refused commit returns false")
	check_eq(CommandStack.get_undo_count(), 0, "nothing pushed")
	check_false(CommandStack.can_undo(), "can_undo stays false")
	check_eq(committed.size(), 0, "no command_committed")


func test_undo_and_redo() -> void:
	_reset()
	var undone: Array = []
	var redone: Array = []
	var on_undo := func(cmd: EditorCommand) -> void: undone.append(cmd)
	var on_redo := func(cmd: EditorCommand) -> void: redone.append(cmd)
	EventBus.command_undone.connect(on_undo)
	EventBus.command_redone.connect(on_redo)

	var command := FakeCommand.new(&"stroke")
	CommandStack.commit(command)
	var undo_ok := CommandStack.undo()

	check_true(undo_ok, "undo returns true")
	check_eq(command.undo_count, 1, "undo called once")
	check_eq(CommandStack.get_undo_count(), 0, "undo stack empty")
	check_eq(CommandStack.get_redo_count(), 1, "redo stack has one")
	check_eq(undone.size(), 1, "one command_undone")

	var redo_ok := CommandStack.redo()
	EventBus.command_undone.disconnect(on_undo)
	EventBus.command_redone.disconnect(on_redo)
	check_true(redo_ok, "redo returns true")
	check_eq(command.execute_count, 2, "redo re-executes")
	check_eq(CommandStack.get_undo_count(), 1, "redo pushes back to undo")
	check_eq(CommandStack.get_redo_count(), 0, "redo stack empty")
	check_eq(redone.size(), 1, "one command_redone")


func test_empty_undo_redo_are_noops() -> void:
	_reset()
	var events: Array = []
	var on_stack := func(can_undo: bool, can_redo: bool) -> void: events.append([can_undo, can_redo])
	EventBus.stack_changed.connect(on_stack)

	check_false(CommandStack.undo(), "undo on empty stack is false")
	check_false(CommandStack.redo(), "redo on empty stack is false")
	EventBus.stack_changed.disconnect(on_stack)
	check_eq(events.size(), 0, "no stack_changed for a no-op")


func test_depth_limit_drops_oldest() -> void:
	_reset()
	var commands: Array = []
	for i in MAX_DEPTH + 5:
		var command := FakeCommand.new(&"cmd_%d" % i, i)
		commands.append(command)
		CommandStack.commit(command)
	check_eq(CommandStack.get_undo_count(), MAX_DEPTH, "depth capped at max_depth")
	for i in MAX_DEPTH:
		CommandStack.undo()
	check_eq((commands[4] as FakeCommand).undo_count, 0, "the oldest five were dropped")
	check_eq((commands[5] as FakeCommand).undo_count, 1, "the sixth is the new oldest")
	check_eq((commands[104] as FakeCommand).undo_count, 1, "the newest was undone")


func test_merge_collapses_a_stroke() -> void:
	_reset()
	var first := FakeCommand.new(&"brush", 1)
	var second := FakeCommand.new(&"brush", 2)
	CommandStack.commit(first)
	CommandStack.commit(second)

	check_eq(CommandStack.get_undo_count(), 1, "merged into one entry")
	check_eq(first.value, 3, "merge_with absorbed the tick")
	CommandStack.undo()
	check_eq(first.undo_count, 1, "undo targets the merged command")
	check_eq(CommandStack.get_redo_count(), 1, "merged command moved to redo")


func test_merged_stroke_refunds_the_full_cost_once() -> void:
	_reset()
	EconomyManager.reset()
	var start := EconomyManager.get_balance_cents()

	var first := CostlyCommand.new(&"stroke", -100_000)
	var second := CostlyCommand.new(&"stroke", -150_000)
	CommandStack.commit(first)
	CommandStack.commit(second)

	check_eq(CommandStack.get_undo_count(), 1, "two ticks merge into one entry")
	check_eq(first.cost_cents, -250_000, "merge_with absorbed the cost")
	check_eq(EconomyManager.get_balance_cents(), start - 250_000, "both ticks were charged")
	CommandStack.undo()
	check_eq(EconomyManager.get_balance_cents(), start, "one undo refunds the full stroke")
	check_eq(first.undo_count, 1, "only the merged command undoes")


func test_commit_is_reentrant_safe() -> void:
	_reset()
	var inner_result: Array = []
	var outer := FakeCommand.new(&"outer")
	outer.on_execute = func() -> void:
		inner_result.append(CommandStack.commit(FakeCommand.new(&"inner")))

	var ok := CommandStack.commit(outer)

	check_true(ok, "outer commit still succeeds")
	check_eq(inner_result, [false], "nested commit is rejected")
	check_eq(CommandStack.get_undo_count(), 1, "only the outer command is pushed")


func test_new_commit_clears_redo() -> void:
	_reset()
	CommandStack.commit(FakeCommand.new(&"a"))
	CommandStack.undo()
	check_eq(CommandStack.get_redo_count(), 1, "undo fills redo")
	CommandStack.commit(FakeCommand.new(&"b"))
	check_eq(CommandStack.get_redo_count(), 0, "a new commit clears redo")
	check_eq(CommandStack.get_undo_count(), 1, "the new command is the only undo entry")


func test_refused_commit_preserves_redo() -> void:
	_reset()
	CommandStack.commit(FakeCommand.new(&"a"))
	CommandStack.undo()
	var refused := FakeCommand.new(&"c")
	refused.fail_execute = true
	CommandStack.commit(refused)
	check_eq(CommandStack.get_redo_count(), 1, "a refused commit leaves redo intact")
	check_eq(CommandStack.get_undo_count(), 0, "a refused commit pushes nothing")


func test_failed_undo_restores_the_entry() -> void:
	_reset()
	var command := FakeCommand.new(&"fragile")
	command.fail_undo = true
	CommandStack.commit(command)
	var ok := CommandStack.undo()

	check_false(ok, "failed undo returns false")
	check_eq(CommandStack.get_undo_count(), 1, "command stays on the undo stack")
	check_eq(CommandStack.get_redo_count(), 0, "nothing moved to redo")


func test_clear_drops_history_and_emits() -> void:
	_reset()
	CommandStack.commit(FakeCommand.new(&"one"))
	var events: Array = []
	var on_stack := func(can_undo: bool, can_redo: bool) -> void: events.append([can_undo, can_redo])
	EventBus.stack_changed.connect(on_stack)

	CommandStack.clear()

	EventBus.stack_changed.disconnect(on_stack)
	check_eq(CommandStack.get_undo_count(), 0, "undo cleared")
	check_eq(CommandStack.get_redo_count(), 0, "redo cleared")
	check_eq(events, [[false, false]], "clear emits stack_changed(false,false)")


# --- CR-024 option a: one group, one undo entry ------------------------------

func test_a_group_is_one_undo_entry_in_reverse_and_one_redo_entry_in_order() -> void:
	_reset()
	EconomyManager.reset()
	var start := EconomyManager.get_balance_cents()
	var order: Array = []
	var first := TracedCostlyCommand.new(&"first", -10_000, order)
	var second := TracedCostlyCommand.new(&"second", -20_000, order)

	CommandStack.begin_group(&"bulldoze")
	check_true(CommandStack.is_group_open(), "a group is open")
	check_true(CommandStack.commit(first), "the first member commits")
	check_true(CommandStack.commit(second), "the second member commits")
	check_eq(CommandStack.get_undo_count(), 0, "nothing reaches the stack while the group is open")
	check_false(CommandStack.undo(), "Ctrl+Z waits for the gesture to end")
	check_eq(EconomyManager.get_balance_cents(), start - 30_000, "both members applied their own cost")
	check_eq(order, ["first", "second"], "members run in commit order")

	CommandStack.end_group()
	check_false(CommandStack.is_group_open(), "the group is closed")
	check_eq(CommandStack.get_undo_count(), 1, "two members are one undo entry")

	check_true(CommandStack.undo(), "one undo")
	check_eq(order, ["first", "second", "second:undo", "first:undo"], "and it reverses them")
	check_eq(EconomyManager.get_balance_cents(), start, "with the whole charge refunded exactly")
	check_eq(CommandStack.get_redo_count(), 1, "one redo entry")

	check_true(CommandStack.redo(), "one redo")
	check_eq(order.slice(4), ["first", "second"], "redo re-applies them in order")
	check_eq(EconomyManager.get_balance_cents(), start - 30_000, "and re-charges exactly")
	check_eq(CommandStack.get_undo_count(), 1, "still exactly one entry")


func test_a_nested_group_is_refused_and_leaves_the_outer_group_alone() -> void:
	_reset()
	var command := FakeCommand.new(&"member")
	CommandStack.begin_group(&"outer")
	CommandStack.begin_group(&"inner")
	check_true(CommandStack.is_group_open(), "the outer group is still open")
	check_true(CommandStack.commit(command), "a commit still joins the outer group")
	CommandStack.end_group()
	check_eq(CommandStack.get_undo_count(), 1, "the outer group is the one undo entry")
	check_eq(CommandStack.get_redo_count(), 0, "and it was not replaced by a nested group")


func test_an_empty_group_adds_no_entry_and_emits_nothing() -> void:
	_reset()
	CommandStack.commit(FakeCommand.new(&"before"))
	var events: Array = []
	var on_stack := func(can_undo: bool, can_redo: bool) -> void: events.append([can_undo, can_redo])
	EventBus.stack_changed.connect(on_stack)

	CommandStack.begin_group(&"empty")
	CommandStack.end_group()

	EventBus.stack_changed.disconnect(on_stack)
	check_eq(CommandStack.get_undo_count(), 1, "the history is unchanged")
	check_eq(events.size(), 0, "an empty group is not a stack mutation")


func test_a_group_never_merges_into_the_previous_entry() -> void:
	_reset()
	CommandStack.commit(FakeCommand.new(&"brush", 1))
	CommandStack.begin_group(&"gesture")
	CommandStack.commit(FakeCommand.new(&"brush", 2))
	CommandStack.end_group()
	check_eq(CommandStack.get_undo_count(), 2, "a gesture is its own entry, even for a mergeable name")


func test_a_failed_member_rolls_back_the_members_already_executed() -> void:
	_reset()
	EconomyManager.reset()
	var start := EconomyManager.get_balance_cents()
	var order: Array = []
	var first := TracedCostlyCommand.new(&"first", -10_000, order)
	var second := TracedCostlyCommand.new(&"second", -20_000, order)
	var refused := FakeCommand.new(&"refused")
	refused.fail_execute = true

	CommandStack.begin_group(&"gesture")
	check_true(CommandStack.commit(first), "the first member runs")
	check_true(CommandStack.commit(second), "the second member runs")
	check_eq(EconomyManager.get_balance_cents(), start - 30_000, "both were charged")

	check_false(CommandStack.commit(refused), "the failing member is refused")
	check_eq(order, ["first", "second", "second:undo", "first:undo"],
		"the applied members rolled back, newest first")
	check_eq(EconomyManager.get_balance_cents(), start, "and their charges were refunded exactly")
	check_eq(CommandStack.get_undo_count(), 0, "the aborted group is not on the stack")

	CommandStack.end_group()
	check_eq(CommandStack.get_undo_count(), 0, "the matching end_group() adds no entry")
	check_eq(CommandStack.get_redo_count(), 0, "and nothing is redoable")


func test_a_commit_from_a_group_rollback_is_rejected() -> void:
	_reset()
	var inner_result: Array = []
	var rollback := FakeCommand.new(&"rollback")
	rollback.on_undo = func() -> void:
		inner_result.append(CommandStack.commit(FakeCommand.new(&"leaked")))
	var refused := FakeCommand.new(&"refused")
	refused.fail_execute = true

	CommandStack.begin_group(&"gesture")
	CommandStack.commit(rollback)
	check_false(CommandStack.commit(refused), "the failing member is refused")
	CommandStack.end_group()

	check_eq(inner_result, [false], "a commit from a rollback is rejected (contract §4 rule 4)")
	check_eq(CommandStack.get_undo_count(), 0, "and nothing leaks onto the stack")


func test_clear_drops_an_open_group() -> void:
	_reset()
	CommandStack.begin_group(&"gesture")
	CommandStack.commit(FakeCommand.new(&"member"))
	CommandStack.clear()
	check_false(CommandStack.is_group_open(), "clear drops the live group")
	check_eq(CommandStack.get_undo_count(), 0, "the member was never an entry")
	check_eq(CommandStack.get_redo_count(), 0, "and nothing is redoable")
