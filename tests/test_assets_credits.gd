extends "res://tests/TestCase.gd"
## P6.2 — the asset credit ledger is a build gate (skills/09 §1 and §9).
##
## Every file under res://assets/ must be covered by a row in a CREDITS.md: the
## top-level assets/CREDITS.md, or a pack's own ledger. Every credits file under
## res://assets/ is discovered, so a new pack (assets/models/quaternius/CREDITS.md)
## is honoured with no code change here; the ledger's scope is its own folder
## under assets/.
##
## A row covers a file when its path cell is the file's path, or a folder that
## contains it — the ledger's own rule is "a folder covers everything below it".
## Only the path column counts, so a path mentioned in a Source cell does not
## credit a file. The path column is read from the table header, which names it
## "Path" (top-level table) or "File" (a pack table).
##
## Two details keep the gate honest:
##  - Godot's *.import file inherits the row for the asset it imports, so a new
##    texture still cannot arrive without a row. A *.uid file is skipped outright:
##    it is engine metadata, not an asset.
##  - The "Pending imports" section is ignored. It lists packs that are not in
##    the tree; a later download must get a real row, not inherit a wish.
##
## A missing row is a failing assertion, not a warning. That is what makes the
## ledger real instead of paperwork.

const ASSETS_ROOT := "res://assets"
const LEDGER_FILENAME := "CREDITS.md"
## The folder and file the B1 probe writes. The underscore marks it as scratch.
const PROBE_PACK := "_ledger_probe"
const PROBE_FILE := "probe_model.glb"
## A table header cell that names the path column, lower-cased.
const PATH_HEADERS: Array[String] = ["path", "file"]
## Files that are themselves ledgers, placeholders or editor metadata.
const SKIP_FILENAMES: Array[String] = ["CREDITS.md", ".gitkeep", ".gdignore"]


func test_every_asset_file_has_a_credit_row() -> void:
	_clear_probe()
	var ledgers := _discover_ledgers()
	check_true(
		ledgers.size() >= 2,
		"the top-level and audio ledgers exist (%d ledgers found)" % ledgers.size()
	)
	check_true(_has_ledger(ledgers, "res://assets/CREDITS.md"), "the top-level ledger opened")
	check_true(_has_ledger(ledgers, "res://assets/audio/CREDITS.md"), "the audio pack ledger opened")
	for ledger in ledgers:
		check_true(
			int(ledger["path_column"]) >= 0,
			"%s names its path column in the table header" % str(ledger["path"])
		)
	var files := _collect_files()
	check_true(files.size() > 40, "the walk found the asset tree (%d files)" % files.size())

	var missing: Array[String] = []
	for path in files:
		var relative := path.trim_prefix(ASSETS_ROOT + "/")
		if _is_skipped(relative):
			continue
		if not _is_covered(_ledger_key(relative), ledgers):
			missing.append(relative)
	check_eq(
		missing.size(),
		0,
		"every asset file has a credit row; missing: %s" % ", ".join(PackedStringArray(missing))
	)

	# Name a few packs explicitly, so a green run cannot come from an empty walk
	# or a ledger that covers only the files this test happened to find.
	for expected in [
		"fonts/Fredoka-Variable.ttf",
		"fonts/Inter-Variable.ttf",
		"fonts/OFL.txt",
		"icons/tabler/ti-road.svg",
		"generated/roads/asphalt_albedo.png",
		"audio/ui/ui_click.wav",
		"audio/source/gen_audio.js",
	]:
		check_true(_is_covered(expected, ledgers), "%s is covered" % expected)


func test_the_matcher_needs_a_real_path_cell() -> void:
	var ledgers := _discover_ledgers()
	check_true(_is_covered("icons/tabler/ti-road.svg", ledgers), "a folder row covers an icon")
	check_true(_is_covered("audio/ui/ui_click.wav", ledgers), "the audio pack row covers a cue")
	check_false(
		_is_covered("fonts/Another-Variable.ttf", ledgers),
		"a new font in the fonts folder still needs its own row"
	)
	check_false(
		_is_covered("models/quaternius/storefront.glb", ledgers),
		"an unlisted model is refused"
	)
	check_false(
		_is_covered("models/quaternius/corner_shop.glb", ledgers),
		"the pending-import wish list does not credit a file"
	)


## Regression for B1: the old test read a hard-coded pair of ledgers, so a new
## pack's own CREDITS.md was never opened and its credited files were reported
## missing. A ledger written during the test must be discovered and must credit
## the file next to it; the probe is removed again in the same method.
func test_a_new_pack_ledger_is_honoured() -> void:
	var pack_dir := ASSETS_ROOT + "/" + PROBE_PACK
	var pack_file := pack_dir + "/" + PROBE_FILE
	var pack_ledger := pack_dir + "/" + LEDGER_FILENAME
	var file_relative := PROBE_PACK + "/" + PROBE_FILE

	_clear_probe()
	check_true(
		DirAccess.make_dir_recursive_absolute(pack_dir) == OK,
		"the probe pack folder is made"
	)
	var asset := FileAccess.open(pack_file, FileAccess.WRITE)
	check_ne(asset, null, "the probe asset is written")
	if asset != null:
		asset.store_string("probe")
		asset.close()

	check_false(
		_is_covered(file_relative, _discover_ledgers()),
		"a new pack file is refused until its own ledger names it"
	)

	var ledger_file := FileAccess.open(pack_ledger, FileAccess.WRITE)
	check_ne(ledger_file, null, "the probe pack ledger is written")
	if ledger_file != null:
		ledger_file.store_string(
			"# Probe pack credits\n\n"
			+ "| File | Source | Licence | Date | Modified |\n"
			+ "|:--|:--|:--|:--|:--|\n"
			+ "| `probe_model.glb` | generated for a test | CC0-1.0 | 2026-12-09 | none |\n"
		)
		ledger_file.close()

	var ledgers := _discover_ledgers()
	check_true(
		_has_ledger(ledgers, pack_ledger),
		"a new pack ledger is discovered without a code change"
	)
	check_true(_is_covered(file_relative, ledgers), "the new pack ledger credits its own file")

	_clear_probe()
	check_false(FileAccess.file_exists(pack_ledger), "the probe ledger is removed")
	check_false(DirAccess.dir_exists_absolute(pack_dir), "the probe pack folder is removed")


# --- the walk ---------------------------------------------------------------

func _collect_files() -> Array[String]:
	var out: Array[String] = []
	_walk(ASSETS_ROOT, out)
	out.sort()
	return out


func _walk(directory_path: String, out: Array[String]) -> void:
	var directory := DirAccess.open(directory_path)
	if directory == null:
		push_warning("assets_credits: cannot open %s" % directory_path)
		return
	directory.list_dir_begin()
	var entry := directory.get_next()
	while not entry.is_empty():
		var path := directory_path.path_join(entry)
		if directory.current_is_dir():
			_walk(path, out)
		else:
			out.append(path)
		entry = directory.get_next()
	directory.list_dir_end()


func _is_skipped(relative: String) -> bool:
	var file_name := relative.get_file()
	if SKIP_FILENAMES.has(file_name):
		return true
	return file_name.ends_with(".uid")


## An import sidecar inherits its asset's row; it is generated by Godot.
func _ledger_key(relative: String) -> String:
	if relative.ends_with(".import"):
		return relative.trim_suffix(".import")
	return relative


## The B1 probe writes into the real assets tree. Clear it before either test
## runs, so a run killed mid-probe cannot red the next gate.
func _clear_probe() -> void:
	var pack_dir := ASSETS_ROOT + "/" + PROBE_PACK
	for path in [pack_dir + "/" + LEDGER_FILENAME, pack_dir + "/" + PROBE_FILE]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	if DirAccess.dir_exists_absolute(pack_dir):
		DirAccess.remove_absolute(pack_dir)


# --- the ledgers ------------------------------------------------------------

## Every CREDITS.md under assets/, with its scope (its folder relative to
## assets/) and the path rows it claims. No pack is hard-coded.
func _discover_ledgers() -> Array[Dictionary]:
	var files := _collect_files()
	var ledgers: Array[Dictionary] = []
	for path in files:
		if path.get_file() != LEDGER_FILENAME:
			continue
		var scope := path.get_base_dir().trim_prefix(ASSETS_ROOT).trim_prefix("/")
		ledgers.append(_parse_ledger(path, scope))
	return ledgers


func _has_ledger(ledgers: Array[Dictionary], path: String) -> bool:
	for ledger in ledgers:
		if str(ledger["path"]) == path:
			return true
	return false


## Every path in a ledger's path column, written relative to assets/. The column
## is found from the table header ("Path" or "File"), so a pack with its own
## layout needs no test edit. A folder claim keeps its trailing slash. The
## "Pending imports" section is dropped: it names packs not in the tree yet.
func _parse_ledger(path: String, scope: String) -> Dictionary:
	var claims := PackedStringArray()
	var path_column := -1
	var column_found := -1
	var header_seen := false
	var in_pending := false
	for raw_line in FileAccess.get_file_as_string(path).split("\n"):
		var line := raw_line.strip_edges()
		if line.begins_with("## "):
			in_pending = line.to_lower().contains("pending")
			header_seen = false
			path_column = -1
			continue
		if in_pending:
			continue
		if not line.begins_with("|"):
			header_seen = false
			path_column = -1
			continue
		if not header_seen:
			header_seen = true
			path_column = _path_column_of(line)
			if path_column >= 0 and column_found < 0:
				column_found = path_column
			continue
		if path_column < 0:
			continue
		var cells := line.split("|")
		if cells.size() <= path_column + 1:
			continue
		var cell := str(cells[path_column + 1]).replace("`", "")
		for piece in cell.split(","):
			var claim := piece.strip_edges()
			if _is_separator(claim):
				continue
			claim = claim.trim_prefix("res://")
			if claim.begins_with("assets/"):
				claim = claim.trim_prefix("assets/")
			elif not scope.is_empty() and not claim.begins_with(scope + "/"):
				claim = scope + "/" + claim
			claims.append(claim)
	return {"path": path, "scope": scope, "path_column": column_found, "claims": claims}


## The 0-based column whose cell holds the path, or -1. Cells are split with a
## leading and a trailing empty piece, so cell n sits at index n + 1.
func _path_column_of(header_line: String) -> int:
	var cells := header_line.split("|")
	for index in range(1, cells.size()):
		var name := str(cells[index]).strip_edges().to_lower()
		if PATH_HEADERS.has(name):
			return index - 1
	return -1


## A markdown separator cell ("---", ":--:", "|") is not a path.
func _is_separator(cell: String) -> bool:
	var rest := cell
	for character in ["-", ":", " ", "|"]:
		rest = rest.replace(character, "")
	return rest.is_empty()


func _is_covered(relative: String, ledgers: Array[Dictionary]) -> bool:
	for ledger in ledgers:
		for claim_value in ledger["claims"]:
			var claim := str(claim_value)
			if claim.ends_with("/"):
				if relative.begins_with(claim):
					return true
			elif relative == claim:
				return true
	return false
