class_name HudFormat
extends RefCounted
## Thin HUD wrapper over the single core cents formatter (CR-001).
## No second grouping rule lives here.

static func format_money(cents: int) -> String:
	return EconomyManager.format_cents(cents)


## +28,150/mo or −281,500/mo. Zero has no sign.
static func format_delta(cents: int) -> String:
	if cents == 0:
		return "0/mo"
	var sign := "−" if cents < 0 else "+"
	var money := EconomyManager.format_cents(absi(cents))
	return "%s%s/mo" % [sign, money.trim_prefix("§ ")]
