# BM1.1 interface: build drafts and district identity (CR-091)

Status: settled. Code: `core/build_mode/bm1_1_c/BuildDraftStore.gd` (class `BuildDraftStore`, RefCounted).
`SaveService` creates it and registers it, so it exists on the title screen, in every district and in tests.

```gdscript
var drafts := ServiceLocator.get_service(&"build_drafts") as BuildDraftStore   # null-safe: null = memory only

const SCOPE_LIBRARY := "library"          # the title screen's stand-alone builder, no district
func current_scope() -> String            # GameState.district_uid
func put(kind: StringName, subject: String, payload: Dictionary, base_digest: String, scope: String = "") -> bool
func fetch(kind: StringName, subject: String, scope: String = "") -> Dictionary   # {} = no draft
func discard(kind: StringName, subject: String, scope: String = "") -> bool       # true when none is left
func list(scope: String = "") -> Array[Dictionary]                                # newest first, no payload
static func digest(value: Variant) -> String                                      # sha256 hex
```

The trailing `scope` is additive to CR-091. Empty means the district that is open now.

`fetch()` returns `{"kind": StringName, "subject": String, "scope": String, "payload": Dictionary, "base_digest": String, "saved_unix": int}`. `list()` rows are the same without `payload`.

## Rules for the caller (BM1.2)
1. **Hold the scope.** Read it once when the session opens (`BuildDraftStore.SCOPE_LIBRARY` if `standalone`, else `current_scope()`) and pass it to every later `put` and `discard`. A debounced write that fires after another district loaded then still goes to its own district.
2. **Check the memory draft too.** `BuildingRoot._draft` outlives a Load inside the same Main. When its held scope is not the scope you are opening, drop it from memory (its file is already on disk) and fetch again.
3. **Kind** names the surface: use `&"blocks"`. Lower-case letters, digits and `_`, at most 32.
4. **Subject** is `instance:<id>`, `lot:<id>` or `design:<id>`; use `design:new` for a free design never saved to My designs. Choose it at open and keep it: `BlockSession.blueprint()` gives an unsaved design an id by itself, and those ids restart with the game. Any text up to 200 characters is safe; the file name is escaped and carries a hash of the exact subject.
5. **Payload** is plain data: numbers, strings, vectors, transforms, packed arrays, arrays, dictionaries. An Object, Callable, Signal or RID anywhere in it is refused (`false`). It is copied on the way in and out. Unknown keys come back unchanged: keep them and write them back.
6. **`put` is synchronous** and safe from `_exit_tree` and `NOTIFICATION_WM_CLOSE_REQUEST`. Debounce it yourself after a committed step; flush at once on close, focus loss, mode change, window close and `_exit_tree` (the HUD's Quit calls `get_tree().quit()`, which sends no close request).
7. **`put` false** means the earlier draft is untouched. Keep the work in memory and say so; do not close silently.
8. **Discard** only after a successful Apply or Build, or the player's explicit discard. Never on a refused Apply.

## Stale check
Store a digest of the base when the session opens, not `revision`:

| Subject | Base value |
|---|---|
| `instance:<id>` | `{"blueprint": instance.blueprint.to_dict(), "transform": <instance transform>}` |
| `lot:<id>` | `{"polygon": parcel.get_polygon(), "buildings": parcel.get_building_ids()}` |
| `design:<id>` | the library blueprint's `to_dict()` |
| `design:new` | none: pass `""`, which is never stale |

On open: `fetch`, recompute the digest from the live subject, compare. Equal: resume. Different, or the subject is gone: offer it as a new free design, never apply it. The store does not compare for you.

`digest()` ignores dictionary key order, `String`/`StringName`, typed/untyped arrays and `1`/`1.0`. Array order counts. An Object with `to_dict()` is digested through it.

## District identity
- `GameState.district_uid: String`, 32 lower-case hex characters, never empty when read. Saved as the optional key `district_uid` in the `state` section; provider version stays 1.
- New on every new run (`GameState.set_scenario`, which each sandbox or scenario start calls), not from `Ids`.
- A save without the key gets a digest of the file's own content, so reloading that file always gives the same id. The next save writes it down.
- "Save as new" copies keep the id; the stale check covers copies that later differ.
- An invalid stored id counts as missing. A refused load leaves the current id alone.

- **Districts that are gone.** `SaveService` calls `note_saved(save_path, district_uid)` after each save and load. The title screen calls `rescue_abandoned() -> int`: drafts of a district no save file holds move to the `"library"` scope as `design:kept-<hash>`, with no base digest. Call it only while no district is open.
- `Main` closes an open Build screen when a load brings in another district.

## Files
`user://drafts/<scope>/<kind>_<subject>_<hash>.res`, written to `.tmp.res` then renamed. `user://drafts/saved.res` lists which save file holds which district. A draft in a newer format is neither returned nor overwritten.
Test runs use a per-process folder (`BuildDraftStore.root_dir`, set by `tests/run_tests.gd`), so a suite never touches a player's drafts.
