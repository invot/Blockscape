class_name HudFormat
extends RefCounted
## The one money formatter (skill 07 §6). Cents in, display string out.
## Money is int cents; this is the only place that divides by 100 for display.

## § 13,166,522 — space after the sign, comma groups. Negative: -§ 1,234.
static func format_money(cents: int) -> String:
	var sign := "-" if cents < 0 else ""
	return "%s§ %s" % [sign, _group(absi(cents) / 100)]


## +28,150/mo or −281,500/mo. Zero has no sign.
static func format_delta(cents: int) -> String:
	if cents == 0:
		return "0/mo"
	var sign := "−" if cents < 0 else "+"
	return "%s%s/mo" % [sign, _group(absi(cents) / 100)]


static func _group(value: int) -> String:
	var digits := str(absi(value))
	var out := ""
	var counted := 0
	for i in range(digits.length() - 1, -1, -1):
		out = digits[i] + out
		counted += 1
		if counted % 3 == 0 and i > 0:
			out = "," + out
	return out
