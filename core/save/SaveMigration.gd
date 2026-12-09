class_name SaveMigration
extends RefCounted
## The save-format upgrade chain. One small function per version step; each takes a
## SaveGame at version N and leaves it at N+1. A gap in the chain is an error, not
## a best guess: opening a file with a version this build cannot read is worse than
## refusing it.
##
## The chain runs in memory, on the Resource loaded from disk. The file on disk is
## only rewritten at the next save, so a failed migration never damages the player's
## file.

## Upgrade in place to `target`. ERR_FILE_UNRECOGNIZED when the file is newer than
## the target, ERR_INVALID_DATA when a step is missing.
static func upgrade(game: SaveGame, target: int = SaveGame.CURRENT_SAVE_VERSION) -> Error:
	if game == null:
		return ERR_INVALID_PARAMETER
	if game.save_version > target:
		return ERR_FILE_UNRECOGNIZED
	while game.save_version < target:
		match game.save_version:
			1:
				_v1_to_v2(game)
			_:
				push_error(
					"SaveMigration: no upgrade step from save version %d (target %d)."
					% [game.save_version, target]
				)
				return ERR_INVALID_DATA
	return OK


## v1 (P0.1) recorded sections only. v2 adds the per-provider version table so a
## later wave can migrate one section without guessing the others. Every provider
## in 0.1 answers get_save_version() == 1, which is what a v1 file therefore meant.
## v1 had no absent list; it stays empty, and the loader still treats a missing
## section as absent, so the empty list is never read as "everything existed".
static func _v1_to_v2(game: SaveGame) -> void:
	for raw_id in game.sections.keys():
		var id := StringName(str(raw_id))
		if not game.provider_versions.has(id):
			game.provider_versions[id] = 1
	game.save_version = 2
