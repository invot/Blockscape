class_name HudFormat
extends RefCounted
## Thin HUD wrapper over the single core cents formatter (CR-001).
## No second grouping rule lives here.

static func format_money(cents: int) -> String:
	return EconomyManager.format_cents(cents)


## Thousands grouping for counts and areas (parcels, m²). Delegates to the one
## grouping rule in core so the HUD never grows a second one (docs/04 C11).
##   1234 -> "1,234"; 0 -> "0"; -1234 -> "-1,234"
static func format_grouped(value: int) -> String:
	if value < 0:
		return "-" + format_grouped(-value)
	var money := EconomyManager.format_cents(value * 100)
	return money.trim_prefix("§ ").trim_suffix(".00")


## +28,150/mo or −281,500/mo. Zero has no sign.
static func format_delta(cents: int) -> String:
	if cents == 0:
		return "0/mo"
	var sign := "−" if cents < 0 else "+"
	var money := EconomyManager.format_cents(absi(cents))
	return "%s%s/mo" % [sign, money.trim_prefix("§ ")]
