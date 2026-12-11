class_name PlanGolden
extends RefCounted
## CP5.3 - deterministic signatures for one evaluation result (DESIGN.md §7).
##
## The performance work must not change a single generated item, so the test records one
## hash per fixture **before** any optimisation and re-asserts it after. A signature
## covers everything the player can see - boundary, entries, street graph, blocks, lots,
## zones, paths, counts, issues and the quote - and nothing that is allowed to differ
## between two equal runs:
##
##   timings_usec        wall clock, by definition different
##   revision            the sequence stamp, not the plan
##   _block_cache        reuse bookkeeping
##   _blocks_cache       reuse bookkeeping
##   reused_* / tile_*   CP5.3 instrumentation counters
##   quote.revision      copied from the stamp above
##
## `stage_signatures()` localises a drift to one pipeline stage, which is what makes a
## golden failure a two-minute diagnosis instead of a bisect.

## Keys that may differ between two runs of the same plan. Anything not listed here is
## part of the signature, so a new result key is covered automatically.
const VOLATILE_KEYS: Array[StringName] = [
	&"timings_usec",
	&"revision",
	&"_block_cache",
	&"_blocks_cache",
	&"reused_blocks",
	&"reused_block_stage",
	&"cancelled",
	&"partial",
]

## Stages of DESIGN.md §7 in pipeline order, for `stage_signatures()`.
const STAGES: Array[StringName] = [
	&"boundary", &"entries", &"street_graph", &"blocks", &"lots", &"zones", &"paths",
	&"counts", &"issues", &"quote",
]


## The result with the volatile keys removed, recursively for the quote. Deep, so the
## caller's result is never mutated. This is the value the signature hashes.
static func comparable(result: Dictionary) -> Dictionary:
	var copy: Dictionary = result.duplicate(true)
	for key in copy.keys():
		# `_`-prefixed keys are the pipeline's own caches (`_block_cache`, `_blocks_cache`,
		# `_graph_base`, `_graph_key`). They are never part of the plan, and new ones must
		# not move a golden hash by simply existing.
		if String(key).begins_with("_"):
			copy.erase(key)
	for key in VOLATILE_KEYS:
		copy.erase(String(key))
		copy.erase(key)
	var quote: Variant = copy.get("quote", null)
	if quote is Dictionary:
		var cleaned: Dictionary = (quote as Dictionary).duplicate(true)
		cleaned.erase("revision")
		copy["quote"] = cleaned
	return copy


## The golden hash: stable across runs, engine builds and processes. `<length>-<hash>`
## plus the reversed-text hash, so a truncation or a same-length edit cannot collide
## with the FNV-1a 32-bit collision space alone.
static func signature(result: Dictionary) -> String:
	var text := var_to_str(comparable(result))
	return "%d-%s-%s" % [
		text.length(),
		BlockExtractor.stable_hash(text),
		BlockExtractor.stable_hash(text.reverse()),
	]


## One hash per DESIGN §7 stage. A stage that is absent hashes its absence, so adding a
## key to the result shows up as a diff instead of silently passing.
static func stage_signatures(result: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for stage in STAGES:
		out[String(stage)] = BlockExtractor.stable_hash(var_to_str(result.get(stage, null)))
	return out


## The first stage whose hash differs, or "" when the two results agree on every stage.
## Used by a failing golden assertion to name the stage that moved.
static func first_difference(left: Dictionary, right: Dictionary) -> String:
	var a := stage_signatures(left)
	var b := stage_signatures(right)
	for stage in STAGES:
		if String(a[String(stage)]) != String(b[String(stage)]):
			return String(stage)
	return ""
