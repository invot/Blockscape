extends Node
## Treasury in integer cents. Money never leaves this service as a float.
## Contract: skills/01-architecture-contracts.md §2, docs/04 ADR-008.
##
## Display formatting lives here as a static function so the HUD (P0.3's
## ui/format.gd) delegates instead of inventing a second grouping rule (docs/04 C11).

const STARTING_BALANCE_CENTS := 25_000_000 ## § 250,000
const CURRENCY_GLYPH := "§"

var balance_cents: int = STARTING_BALANCE_CENTS
var hourly_cashflow_cents: int = 0
## Infinite funds still post transactions but do not move balance_cents.
var is_infinite_funds: bool = false


func get_balance_cents() -> int:
	return balance_cents


func get_hourly_cashflow_cents() -> int:
	return hourly_cashflow_cents


func set_hourly_cashflow(cents: int) -> void:
	hourly_cashflow_cents = cents


func can_afford(amount_cents: int) -> bool:
	if amount_cents < 0:
		return false
	return is_infinite_funds or balance_cents >= amount_cents


## Spend amount_cents (must be >= 0). Returns false and emits insufficient_funds
## without changing anything when the treasury is short.
func deduct(amount_cents: int, reason: String = "") -> bool:
	if amount_cents < 0:
		push_error("EconomyManager.deduct(): amount must be >= 0; use credit() to refund.")
		return false
	if amount_cents == 0:
		return true
	if not is_infinite_funds and balance_cents < amount_cents:
		EventBus.insufficient_funds.emit(amount_cents, balance_cents)
		return false

	var applied_delta := 0
	if not is_infinite_funds:
		balance_cents -= amount_cents
		applied_delta = -amount_cents
	EventBus.transaction_posted.emit(-amount_cents, reason)
	EventBus.funds_changed.emit(balance_cents, applied_delta)
	return true


## Refund amount_cents (must be >= 0). Always succeeds.
func credit(amount_cents: int, reason: String = "") -> bool:
	if amount_cents < 0:
		push_error("EconomyManager.credit(): amount must be >= 0; use deduct() to spend.")
		return false
	if amount_cents == 0:
		return true

	var applied_delta := 0
	if not is_infinite_funds:
		balance_cents += amount_cents
		applied_delta = amount_cents
	EventBus.transaction_posted.emit(amount_cents, reason)
	EventBus.funds_changed.emit(balance_cents, applied_delta)
	return true


## Force a balance (scenario start, save load, tests). Emits one funds_changed.
func set_balance_cents(value: int, _reason: String = "set") -> void:
	var delta := value - balance_cents
	balance_cents = value
	EventBus.funds_changed.emit(balance_cents, delta)


func reset(balance: int = STARTING_BALANCE_CENTS) -> void:
	hourly_cashflow_cents = 0
	is_infinite_funds = false
	set_balance_cents(balance, "reset")


# --- save contract §5b ------------------------------------------------------

func get_save_version() -> int:
	return 1


func save_state() -> Dictionary:
	return {
		"balance_cents": balance_cents,
		"hourly_cashflow_cents": hourly_cashflow_cents,
		"is_infinite_funds": is_infinite_funds,
	}


func load_state(state: Dictionary) -> Error:
	balance_cents = int(state.get("balance_cents", STARTING_BALANCE_CENTS))
	hourly_cashflow_cents = int(state.get("hourly_cashflow_cents", 0))
	is_infinite_funds = bool(state.get("is_infinite_funds", false))
	EventBus.funds_changed.emit(balance_cents, 0)
	return OK


## The single money formatter. Whole units are grouped with commas; a non-zero
## cent part is shown with two digits. Spaced glyph, per docs/04 C11.
##   format_cents(1316652200) -> "§ 13,166,522"
##   format_cents(25000000)   -> "§ 250,000"
##   format_cents(-150)       -> "-§ 1.50"
static func format_cents(cents: int) -> String:
	var negative := cents < 0
	var absolute := absi(cents)
	var units := absolute / 100
	var fraction := absolute % 100
	var digits := str(units)
	var grouped := ""
	var count := 0
	for i in range(digits.length() - 1, -1, -1):
		grouped = digits[i] + grouped
		count += 1
		if count % 3 == 0 and i > 0:
			grouped = "," + grouped
	var text := "%s %s" % [CURRENCY_GLYPH, grouped]
	if fraction != 0:
		text += ".%02d" % fraction
	if negative:
		text = "-" + text
	return text
