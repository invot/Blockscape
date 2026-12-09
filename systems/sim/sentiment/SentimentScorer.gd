class_name SentimentScorer
extends RefCounted
## Pure subjective scoring (skills/06 §5, P4.3 item 3). No Node, no service, no
## RNG: given six sampled facts and one citizen's traits it answers a 0..100 score
## plus the top two contributing causes. That is what makes a breakpoint test exact
## and a replay reproducible.
##
##   score = 50 + f(noise) * (1 - noise_tolerance)
##              + f(grocery distance) * (1 - errand_patience)
##              + f(canopy) * green_affinity
##              + f(commute) * (1 - commute_patience)
##              + f(utility reliability)
##              - f(pollution)
##
## A cause is a term whose rounded delta is not zero. A score of exactly 50 with
## no causes is the documented neutral state, not a bug; a non-neutral score always
## carries at least one cause, and `causes` is capped at two (a chip the player
## cannot act on is noise).

const BASELINE := 50.0
## A delta smaller than this rounds to 0 and is not worth a chip.
const CAUSE_EPSILON := 0.5
const MAX_CAUSES := 2
## Tone ids match the inspectable contract §7: 1 good, 3 bad.
const TONE_GOOD := 1
const TONE_BAD := 3


## Score one citizen. `traits` holds the four 0..1 draws from the agent seed;
## a missing trait reads as 0.5 so a half-filled dictionary still scores.
static func score(
	noise_db: float,
	grocery_m: float,
	canopy_pct: float,
	commute_delay_min: float,
	utility_reliability: float,
	pollution_aqi: float,
	traits: Dictionary
) -> Dictionary:
	var noise_tolerance := clampf(float(traits.get("noise_tolerance", 0.5)), 0.0, 1.0)
	var green_affinity := clampf(float(traits.get("green_affinity", 0.5)), 0.0, 1.0)
	var errand_patience := clampf(float(traits.get("errand_patience", 0.5)), 0.0, 1.0)
	var commute_patience := clampf(float(traits.get("commute_patience", 0.5)), 0.0, 1.0)

	var terms: Array[Dictionary] = []
	var total := BASELINE
	_add_term(
		terms, SentimentCurves.NOISE_DB, noise_db, 1.0 - noise_tolerance
	)
	_add_term(
		terms, SentimentCurves.GROCERY_M, grocery_m, 1.0 - errand_patience
	)
	_add_term(terms, SentimentCurves.CANOPY_PCT, canopy_pct, green_affinity)
	_add_term(
		terms, SentimentCurves.COMMUTE_DELAY_MIN, commute_delay_min, 1.0 - commute_patience
	)
	_add_term(terms, SentimentCurves.UTILITY_RELIABILITY, utility_reliability, 1.0)
	_add_term(terms, SentimentCurves.POLLUTION_AQI, pollution_aqi, 1.0)
	# The score is the sum of the *rounded* terms, so every point above or below 50
	# comes from a term a chip can show. A non-neutral score therefore always ships
	# at least one cause (P4.3 item 3); six sub-half-point terms score a neutral 50
	# with no chip, instead of a bare "51" nobody can explain.
	var rounded_total := 0
	for term in terms:
		total += float(term["delta"])
		rounded_total += roundi(float(term["delta"]))

	return {
		"score": clampi(50 + rounded_total, 0, 100),
		"raw_total": total,
		"terms": terms,
		"causes": _top_causes(terms),
	}


## The top two terms by absolute delta, ties keeping the earlier curve. Returned
## in that order, so cause[0] is always the strongest complaint or praise.
static func _top_causes(terms: Array[Dictionary]) -> Array[Dictionary]:
	var best_a := -1
	var best_b := -1
	var best_a_magnitude := 0.0
	var best_b_magnitude := 0.0
	for index in terms.size():
		var magnitude := absf(float(terms[index]["delta"]))
		# A term below the chip threshold rounds to 0 and cannot move the score.
		if magnitude < CAUSE_EPSILON:
			continue
		# Strict "greater" keeps the earlier curve on an exact tie.
		if magnitude > best_a_magnitude:
			best_b = best_a
			best_b_magnitude = best_a_magnitude
			best_a = index
			best_a_magnitude = magnitude
		elif magnitude > best_b_magnitude:
			best_b = index
			best_b_magnitude = magnitude

	var causes: Array[Dictionary] = []
	_append_cause(causes, terms, best_a)
	_append_cause(causes, terms, best_b)
	return causes


static func _append_cause(
	out: Array[Dictionary], terms: Array[Dictionary], index: int
) -> void:
	if index < 0 or out.size() >= MAX_CAUSES:
		return
	var delta := roundi(float(terms[index]["delta"]))
	if delta == 0:
		return
	var cause: StringName = terms[index]["cause"]
	# The copy follows the sign: praise for a positive delta, complaint for a
	# negative one (P4.3 check A1).
	out.append({
		"cause": cause,
		"delta": delta,
		"label": SentimentCurves.cause_label(cause, delta),
		"tone": TONE_GOOD if delta > 0 else TONE_BAD,
	})


static func _add_term(
	out: Array[Dictionary], cause: StringName, input: float, weight: float
) -> void:
	var raw := SentimentCurves.evaluate(cause, input)
	var clamped_weight := clampf(weight, 0.0, 1.0)
	out.append({
		"cause": cause,
		"input": input,
		"raw": raw,
		"weight": clamped_weight,
		"delta": raw * clamped_weight,
	})


## The score for a citizen with no local data: neutral inputs and any traits. Used
## by the degraded path and by the neutral test.
static func neutral_score(traits: Dictionary = {}) -> int:
	var result := score(
		SentimentCurves.neutral_input(SentimentCurves.NOISE_DB),
		SentimentCurves.neutral_input(SentimentCurves.GROCERY_M),
		SentimentCurves.neutral_input(SentimentCurves.CANOPY_PCT),
		SentimentCurves.neutral_input(SentimentCurves.COMMUTE_DELAY_MIN),
		SentimentCurves.neutral_input(SentimentCurves.UTILITY_RELIABILITY),
		SentimentCurves.neutral_input(SentimentCurves.POLLUTION_AQI),
		traits
	)
	return int(result["score"])
