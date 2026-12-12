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


## Whole units for the HUD bar: "§ 12,345". The bar never shows cents (HUD v2 §8.2);
## the fraction is dropped toward zero, so -0.50 reads "§ 0".
static func format_money_whole(cents: int) -> String:
	var units := absi(cents) / 100
	var text := EconomyManager.format_cents(units * 100)
	if cents < 0 and units > 0:
		text = "-" + text
	return text


## +28,150/mo or −281,500/mo in whole units. Zero has no sign.
static func format_delta_whole(cents: int) -> String:
	var units := absi(cents) / 100
	if units == 0:
		return "0/mo"
	var sign := "−" if cents < 0 else "+"
	return "%s%s/mo" % [sign, format_grouped(units)]
