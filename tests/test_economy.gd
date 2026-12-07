extends "res://tests/TestCase.gd"
## Treasury: cents formatting, start balance, afford/deduct/credit, refusal,
## infinite funds, cashflow, restore.
## Contract: skills/01-architecture-contracts.md §2, docs/04 ADR-008/C11.

const START := 25_000_000


func _reset() -> void:
	EconomyManager.reset(START)


func test_format_cents() -> void:
	check_eq(EconomyManager.format_cents(1_316_652_200), "§ 13,166,522", "spaced grouped dollars")
	check_eq(EconomyManager.format_cents(START), "§ 250,000", "starting treasury")
	check_eq(EconomyManager.format_cents(0), "§ 0", "zero")
	check_eq(EconomyManager.format_cents(100), "§ 1", "one unit")
	check_eq(EconomyManager.format_cents(1250), "§ 12.50", "cent part shown")
	check_eq(EconomyManager.format_cents(-1250), "-§ 12.50", "negative")
	check_eq(EconomyManager.format_cents(5), "§ 0.05", "sub-unit positive")
	check_eq(EconomyManager.format_cents(123_456_789), "§ 1,234,567.89", "two groups")


func test_starting_balance() -> void:
	_reset()
	check_eq(EconomyManager.get_balance_cents(), START, "starts at §250,000 in cents")
	check_eq(EconomyManager.get_hourly_cashflow_cents(), 0, "cashflow starts at zero")
	check_false(EconomyManager.is_infinite_funds, "infinite funds off by default")


func test_can_afford_boundaries() -> void:
	_reset()
	check_true(EconomyManager.can_afford(START), "exact balance is affordable")
	check_true(EconomyManager.can_afford(0), "zero is affordable")
	check_false(EconomyManager.can_afford(START + 1), "one cent over is not")
	check_false(EconomyManager.can_afford(-1), "negative amount is invalid")


func test_deduct_and_credit_emit_and_move_exact_cents() -> void:
	_reset()
	var funds: Array = []
	var posted: Array = []
	var on_funds := func(balance: int, delta: int) -> void: funds.append([balance, delta])
	var on_posted := func(amount: int, reason: String) -> void: posted.append([amount, reason])
	EventBus.funds_changed.connect(on_funds)
	EventBus.transaction_posted.connect(on_posted)

	var spent := EconomyManager.deduct(1_000_000, "road")
	var earned := EconomyManager.credit(500_000, "grant")

	EventBus.funds_changed.disconnect(on_funds)
	EventBus.transaction_posted.disconnect(on_posted)
	check_true(spent, "deduct succeeds")
	check_true(earned, "credit succeeds")
	check_eq(EconomyManager.get_balance_cents(), 24_500_000, "balance moved by exact cents")
	check_eq(funds, [[24_000_000, -1_000_000], [24_500_000, 500_000]], "funds_changed pairs")
	check_eq(posted, [[-1_000_000, "road"], [500_000, "grant"]], "transactions posted")


func test_insufficient_funds_changes_nothing() -> void:
	_reset()
	var funds: Array = []
	var posted: Array = []
	var insufficient: Array = []
	var on_funds := func(balance: int, delta: int) -> void: funds.append([balance, delta])
	var on_posted := func(amount: int, reason: String) -> void: posted.append([amount, reason])
	var on_insufficient := func(required: int, available: int) -> void: insufficient.append([required, available])
	EventBus.funds_changed.connect(on_funds)
	EventBus.transaction_posted.connect(on_posted)
	EventBus.insufficient_funds.connect(on_insufficient)

	var ok := EconomyManager.deduct(START + 1, "tower")

	EventBus.funds_changed.disconnect(on_funds)
	EventBus.transaction_posted.disconnect(on_posted)
	EventBus.insufficient_funds.disconnect(on_insufficient)
	check_false(ok, "deduct refuses")
	check_eq(EconomyManager.get_balance_cents(), START, "balance untouched")
	check_eq(funds.size(), 0, "no funds_changed")
	check_eq(posted.size(), 0, "no transaction")
	check_eq(insufficient, [[START + 1, START]], "insufficient_funds(required, available)")


func test_infinite_funds_posts_without_moving_balance() -> void:
	_reset()
	EconomyManager.is_infinite_funds = true
	var posted: Array = []
	var on_posted := func(amount: int, reason: String) -> void: posted.append([amount, reason])
	EventBus.transaction_posted.connect(on_posted)

	var ok := EconomyManager.deduct(START * 10, "sandbox")

	EventBus.transaction_posted.disconnect(on_posted)
	check_true(ok, "infinite funds always afford")
	check_eq(EconomyManager.get_balance_cents(), START, "balance does not move")
	check_eq(posted, [[-START * 10, "sandbox"]], "transaction is still posted")
	check_true(EconomyManager.can_afford(1_000_000_000), "can afford anything")


func test_rejects_negative_amounts() -> void:
	_reset()
	var balance := EconomyManager.get_balance_cents()
	check_false(EconomyManager.deduct(-1, "bad"), "deduct(-1) refused")
	check_false(EconomyManager.credit(-1, "bad"), "credit(-1) refused")
	check_eq(EconomyManager.get_balance_cents(), balance, "balance unchanged")


func test_set_balance_emits_the_delta() -> void:
	_reset()
	var funds: Array = []
	var on_funds := func(balance: int, delta: int) -> void: funds.append([balance, delta])
	EventBus.funds_changed.connect(on_funds)

	EconomyManager.set_balance_cents(100)

	EventBus.funds_changed.disconnect(on_funds)
	check_eq(EconomyManager.get_balance_cents(), 100, "balance set")
	check_eq(funds, [[100, 100 - START]], "delta is the difference")


func test_cashflow_setter() -> void:
	_reset()
	EconomyManager.set_hourly_cashflow(-123_456)
	check_eq(EconomyManager.get_hourly_cashflow_cents(), -123_456, "negative cashflow kept exactly")
