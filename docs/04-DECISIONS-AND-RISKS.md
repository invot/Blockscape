# 04 — Decisions, Risks & Where the Design Doc Is Wrong

Reference for every agent: if a prompt and this file disagree, this file is right about *facts* and
the prompt is right about *work*. Escalate rather than silently pick.

---

## 1. Decisions (ADR log)

Short form: context → decision → consequence. Each has a stable number because prompts cite them.

**ADR-001 — Pin Godot 4.8-beta3.**
The design doc names "4.8 RC 2". The machine has `4.8-beta3` and `4.7-stable`; there is no other
engine on it. → Pin beta3 via `scripts/godot.sh`; 4.7-stable is the documented fallback if a beta
regression blocks a wave. → Consequence: APIs may move between beta releases, so we re-run
`scripts/check.sh` after any engine change and keep engine-specific code in adapters.

**ADR-002 — GDScript only.**
No Mono/.NET editor build is installed, and the installed .NET SDK is 8.0 while Godot's .NET build
needs 10+. The design doc's "C# and GDExtension optimisation paths" are therefore closed. →
Strongly-typed GDScript everywhere; typed GDExtension-free architecture. → Consequence: the 0.3
hot loops must be data-oriented GDScript (`Packed*Array`, worker threads), not C#; budgeted in
skill 06.

**ADR-003 — No GDExtension dependencies.**
Terrain3D and the Road Generator are compiled extensions requiring a matching editor build. There is
no binary for beta3, and building them is a days-long detour on Windows. → Use them as *architecture
references* only; implement terrain and roads in GDScript. → Consequence: more of our own code, but
zero toolchain risk and a reproducible build.

**ADR-004 — Custom chunked heightmap terrain (not a plugin).**
400 m at 256×256 quads, 8×8 chunks, `FORMAT_RF` heightmap, dirty-chunk rebuild. → 131 k triangles,
one `ArrayMesh` per chunk, four chunks rebuilt per frame maximum. → Consequence: Terrain3D's clipmap
streaming is not needed at this scale; a 400 m box is small enough for a single LOD ring.

**ADR-005 — Arc length comes from `Curve3D`, not a hand-rolled LUT.**
Verified on the pinned engine: `Curve3D.bake_interval`, `get_baked_length()` and
`sample_baked(distance)` give true arc-length sampling (a 10 m curve reports 10.000 and samples 5.000
at its midpoint). The design doc asks for a cumulative-chord table; that is re-implementing a
built-in, less correctly. → Use `Curve3D` per segment, cached, invalidated on edit. → Consequence:
one less algorithm to test, and `sample_baked_with_rotation` gives tangents for free.

**ADR-006 — Terrain range is -8 … +80 m, not 0 … 80.**
The doc clamps elevation to 0…80 *and* asks for ponds and drainage canals. A pond needs a bed below
its waterline. → Clamp to -8…80, water at y = 0, and treat -8 as bedrock. → Consequence: the
"elevation clamping 0…80" test in the doc's prompt 2 is replaced by -8…80; buildable grade is still
0…80.

**ADR-007 — Agent counts are per scenario, not global.**
"2 000–5 000 concurrent agents" over a 400 m block is 12 500–31 000 agents/km² — Manhattan density,
which is right for the business-core scenario and absurd for a quiet suburb. → `ScenarioDef` carries
`target_agents` (visible + statistical budgets); a suburb runs 200/800, the core 1 200/6 000. →
Consequence: performance acceptance is per scenario, and the HUD population number is a scenario
target, not a constant claim.

**ADR-008 — Money is `int` cents.**
Floating-point money drifts under repeated undo/refund, and `JSON.parse_string` returns every number
as `float` (verified). → `int` cents in `EconomyManager`, integer maths in every cost function,
formatting only at the UI boundary. → Consequence: `EconomyManager` starts at `25_000_000` for a
$250,000 treasury; every prompt that mentions money says "cents".

**ADR-009 — Saves are `.res` Resources; content is `.tres`/JSON.**
`ResourceSaver`/`ResourceLoader` round-trip typed data and are verified to work headlessly. JSON
cannot represent the integer/float distinction safely. → Player saves `.res` (binary, compact);
authored content and scenarios `.tres` (diffable) with JSON export for sharing, every int cast and
validated on import. → Consequence: `SaveService` owns a section registry; no system writes JSON.

**ADR-010 — The 3D world renders into a `SubViewport`.**
The glass HUD needs a texture it can blur, and 2D UI scale must stay independent of render
resolution. → `SubViewportContainer > SubViewport > World`, HUD in a `CanvasLayer` above. →
Consequence: mouse coordinates come from `WorldViewport.get_mouse_position()`, input reaches the
interaction controller only through the container, and this must be spike-tested in P0.3.

**ADR-011 — SDFGI off in 0.1; SSAO + SSIL on.**
SDFGI is a multi-bounce GI solution whose cost scales with scene complexity; a 400 m block with 1 500
buildings is exactly its bad case, and the art direction is daylight. → SSAO + SSIL + one directional
light with 2 shadow cascades; revisit SDFGI after the Wave 5 perf numbers. → Consequence: less
"grounded" GI than the doc's vibes promise; recover with baked trim shading and contact shadows.

**ADR-012 — Four HUD modes.**
The mock has Community / Build / Settings; the doc's §7 adds an overlays/data mode. → Ship four:
Community, Build, Data, Settings, styled from the mock's mode button. → Consequence: one extra mode
button, and the `Data` mode owns the overlay toggles the doc puts in the top-right strip.

**ADR-013 — The theme is built in code, not hand-authored `.tres`.**
A 40-node `.tres` theme is unreadable in a diff, easy for an agent to corrupt, and untestable. →
`ui/theme/theme_builder.gd` builds the Theme from `tokens.gd` at startup. → Consequence: theme bugs
are code bugs, testable headlessly; the design tokens live in one file.

**ADR-014 — Tool options are data (`ToolOption`), and the UI never types a tool.**
Five lanes ship five tools; if each needed HUD edits, the HUD lane becomes a bottleneck in every
wave. → `ToolBase.get_option_specs()` returns options; `ToolOptionsBar` renders them generically. →
Consequence: adding a tool is zero UI work, and the "adding a tool must require zero UI edits" test
enforces it.

**ADR-015 — Five agents maximum, three typical.**
Five is the user's ceiling and Wave 1's natural width (five independent verticals). Later waves have
three-way dependency boundaries. → Never fan out wider than the dependency graph. → Consequence:
Wave 1 is the showcase; the rest are deliberately narrower.

**ADR-016 — No CSG for runtime geometry.**
`CSGPolygon3D` is an editor/prototyping tool: it rebuilds on change and produces unpredictable
topology. → `ArrayMesh` + `SurfaceTool`, or `Geometry2D` for plan-space booleans. → Consequence:
junction and wall geometry must be generated procedurally, which the skills specify.

**ADR-017 — The architecture test is a gate, not a guideline.**
Five agents will not voluntarily respect layering under deadline. → `tests/test_architecture.gd`
fails the build on a `ui/ -> systems/` import, a missing autoload, or an autoload file that does not
exist. → Consequence: occasionally annoying, always cheaper than the alternative.

**ADR-018 — One generic configuration sheet; no entity layer.**
The mock was built for a different game ("Township Planner"): it models named entities with an
active-context radio that gates building placement. Blockscape's GDD has no entity layer — it has
zones and buildings. → Adopt the mock's modal plus chip/slider/dual-knob controls as a single
`ConfigSheet` that renders a schema (tool options or inspectable fields); drop entity rows in favour
of parcel-derived groupings and the policy cards. → Consequence: the Community tab shows real data
instead of inert fictional entities, and one modal serves tools, inspectors and settings.

---

## 2. Non-goals for V0.1

Interiors and furniture · citizens and traffic · scenarios and objectives · day/night cycle · audio
mix and music · bridges and grade separation · mod support · multiplayer · localisation ·
controllers/gamepad · save thumbnails · Steam integration · macOS/Linux builds · crosswalks,
traffic signals and stop signs (they need the 0.2 traffic model).

Each is either a later wave or explicitly out of scope; none may be started inside a 0.1 prompt.

---

## 3. Risk register

| # | Risk | Trigger to watch for | Mitigation already in the plan |
|---|---|---|---|
| R1 | Beta engine regression breaks an API mid-wave | `check.sh` fails on files nobody edited | pin; 4.7 fallback; adapters for new APIs |
| R2 | Lane collision clobbers work | two reports name the same file | ownership table, architecture test, integrator-only commits |
| R3 | Glass shader underdelivers or costs too much | P0.3 spike over 0.4 ms or visibly wrong | mandatory flat fallback; blur only when the camera moves |
| R4 | Road junctions consume the project | a lane spends > 2 sessions there | 2D union + closing recipe; disc fallback; tests define "good enough" |
| R5 | Agents invent APIs instead of reading the contract | parse errors on nonexistent methods | exact signatures in skills; parse gate in seconds |
| R6 | Scope creep into 0.2 features during 0.1 | prompts referencing agents/utilities | the V0.1 exit test is the only acceptance criterion |
| R7 | Terrain edits stutter | frame time spikes while painting | dirty chunks, 4/frame flush, worker-thread full rebuild |
| R8 | Save/load silently loses state | a section missing after reload | section registry records absent providers; round-trip test with 3 systems |
| R9 | Asset licensing debt | a model with no CREDITS row | `assets_credits` test; CC0/MIT/OFL only |
| R10 | HUD unreadable over bright sky | white-on-white panels | fixed tokens include a 1 px inner border and a shadow; legibility is in the P0.4 acceptance |

---

## 4. Where the design document is wrong (with the arithmetic)

These are corrections, not preferences. Every one is already reflected in the skills and prompts.

| # | Claim in the doc | Reality | What we do |
|---|---|---|---|
| C1 | "Half-square-mile district (~1,320 ft × 1,320 ft)" | 1,320 ft square = 1,742,400 ft² = **1/16 sq mi** (0.0625), not 0.5. A true half-square-mile is 3,733 ft ≈ 1,138 m per side. The rest of the doc (400 m × 400 m, `Rect2(-200,-200,400,400)`) is consistent with 1/16 sq mi. | Canonical **400 m × 400 m**; the "half-square-mile" phrase is dropped from all prompts |
| C2 | Mock shows "Pop. 8,412" on that block | 8,412 / 0.16 km² = **52,575 residents/km²**, ~1.9× Manhattan (≈27,000/km²). 5,000 agents would be 31,250/km². | Population is a scenario target (ADR-007), not a constant; typical 0.1 scene 600–2,500 |
| C3 | "Godot 4.8 RC 2", standard *and* .NET builds | Installed: `4.8.beta3.official.c51ff06e8`, **standard only**; .NET SDK is 8.0, Godot .NET needs 10+ | Pin beta3, GDScript only (ADR-001/002) |
| C4 | "built-in multi-bounce ambient occlusion" | Godot has **SSAO** (screen-space, single-bounce) and **SDFGI** (multi-bounce indirect *lighting*); there is no multi-bounce AO feature | SSAO + SSIL on, SDFGI off in 0.1 (ADR-011) |
| C5 | "mip-level texture streaming" | Godot 4 has **no texture streaming**; it has VRAM compression + mipmaps + `visibility_range` LOD | VRAM compression, 2K cap, per-prop visibility ranges |
| C6 | Terrain3D / RoadGenerator as dependencies | GDExtension binaries must match the editor build; nothing exists for beta3, and building them on Windows is a multi-day detour | Architecture reference only (ADR-003/004) |
| C7 | "clamp elevation 0 m to 80 m" | Makes ponds, canals and drainage impossible (water sits at 0) | Range **-8…80 m** (ADR-006) |
| C8 | "arc-length reparameterization via a cumulative-chord LUT" | `Curve3D` already bakes by arc length on this engine (verified: 10 m curve → 10.000 baked length, midpoint at 5.000) | Use `sample_baked` (ADR-005) |
| C9 | Acute-angle test `dot(v1,v2) > cos(45°)` | Correct **only** if both vectors point *away* from the node. Segment tangents point along travel, so a straight continuation (180°) would be rejected and a sliver accepted — exactly backwards | `interior_angle_deg()` uses departure vectors; full test matrix in skill 03 §5 |
| C10 | `Geometry2D.is_polygon_clockwise()` as the winding authority | Verified on 4.8-beta3: it is a plain shoelace test (`signed_area < 0`), **not** a screen-space predicate — `(0,0),(0,1),(1,1),(1,0)` → `true` with shoelace `-1.0`; the reverse → `false` with `+1.0`. It is not wrong, but "clockwise" is ambiguous once the axis convention is plan-space `(x, z)` rather than screen `(x, y)` | One definition, `Geom2D.signed_area()`, plus `ensure_upward()` on generated triangles (skill 04 §2). **Up** means Godot's front face (clockwise as seen by the viewer, `Plane(a,b,c).normal`), so a face visible from above has right-hand `(b-a).cross(c-a).y < 0`; test with `Geom2D.faces_up()` (CR-009) |
| C11 | `§13,166,522` in the modal vs `§ 13,166,522` in the bar | Two formats in one mock | One formatter, spaced form, `ui/format.gd` |
| C12 | Mock: "March 15, Yr 286" | No calendar is defined anywhere | `GameClock` starts 1 Jan Year 1; 30-day months, 12 months |
| C13 | Doc §7 adds a top-right utility strip and cursor toolbar the mock lacks | Mock covers chip + bar + flyout + modal only | Build both from GDD, styled with the mock's tokens (P0.4) |
| C14 | Starting treasury $250,000 vs mock's $13.1 M | Mock is illustrative | $250,000 (25_000_000 cents); scenarios may override |
| C15 | "curved/rounded wall segments" | True arcs need tessellation for mesh, analytic length for cost | `arc_bulge` on `WallSegment`; 8-segment tessellation; cost on the analytic arc length |
| C16 | Gable/hip roofs implied for any footprint | Roof generation on concave polygons is a week of geometry work for a rare shape | Flat/parapet any polygon; gable/hip convex-only with a one-toast fallback (P1.4) |
| C17 | The mock's entity layer: Subdivisions / Shopping Centres / Parks & Amenities, ~11 config fields each, plus a radio-selected "active context" that gates building placement | Not in the GDD's data model, which zones **parcels** and places **buildings**. Two zoning models would double `ParcelManager` and confuse the player. | Keep the mock's *controls* (chips, sliders, dual-knob range, modal sheet) as one generic `ConfigSheet`; drop the entity layer (ADR-018) |
| C18 | "Road & Path Tool", with crosswalks, signalised intersections and stop signs in V0.1 | Paths cost one lane-less profile; signals and crosswalks only mean something once traffic exists (0.2) | `WALKWAY`/`BIKE` profile kinds in P1.2; crosswalks, signals and stop signs move to 0.2 |

---

## 5. Open questions (defaults chosen, changeable cheaply)

| # | Question | Default | Cost to change |
|---|---|---|---|
| Q1 | Stay on 4.8-beta3 or move to stable when it lands? | beta3 until Wave 3 | re-run gates; likely a day |
| Q2 | Import CC0 kits before Wave 1, or greybox until Wave 5? | greybox | none now; a day later |
| Q3 | 6 scenarios tuned, or 3 tuned + 3 stubs? | 3 + 3 | content only |
| Q4 | `.res` or `.tres` for player saves? | `.res` (smaller), `.tres` for content | one setting in `SaveService` |
| Q5 | Windows-only for 0.1? | Windows; Linux preset in P5.3 | an export config |
| Q6 | Keep the `§` currency glyph? | keep | one token in `ui/format.gd` |

---

## 6. Verification appendix — what was actually checked

Run on **2026-12-07** on this machine, against `Godot_v4.8-beta3_win64_console.exe`.

| Check | Result |
|---|---|
| Engine version | `4.8.beta3.official.c51ff06e8` |
| Installed builds | 4.8-beta3 (standard), 4.7-stable; **no Mono/.NET build** |
| .NET SDK | 8.0.413 (Godot .NET requires 10+, so the C# path is closed) |
| Default renderer | `forward_plus`; physics 60 Hz |
| API probe (74 assertions) | `Geometry2D` polygon ops, `Curve3D` baked length/sampling, `SurfaceTool`, `ArrayMesh`, `MultiMesh` (+ custom data), `visibility_range_*`, `NavigationServer3D.bake_from_source_geometry_data`, `AStar3D/2D`, `Environment` SSAO/SSIL/SDFGI/glow/fog, `SubViewport(.Container)`, `StyleBoxFlat` (corners/shadow), `Theme`, `Camera3D.project_ray_*` — all present |
| Static methods | `ImageTexture.create_from_image`, `JSON.stringify/parse_string` work (the instance probe missed them because statics are not in the instance method list) |
| `quit(n)` exit code | propagates to the shell (tested with 0, 1, 2) |
| `--check-only` | exits **1** and prints `SCRIPT ERROR: Parse Error: ...` on bad code; 0 and silent on good code |
| Runtime parse error | exits 1, script does not run |
| Headless IO | `Image.save_png`, `ResourceSaver.save` both succeed under `--headless` |
| `JSON.parse_string` | returns `{"a": 1.0}` — **numbers become floats** (drives ADR-008/009) |
| Node leaks in `-s` scripts | un-freed nodes print `RID allocations ... leaked` at exit |
| `--headless` rendering | dummy renderer — no screenshots, `--write-movie` produces nothing useful |

**Not verified, and therefore not claimed:**

- any windowed rendering, the glass shader, or the blur chain (P0.3 spike is where those get proven);
- the SubViewport input-routing assumption (skill 11 §1 marks it as a spike item);
- asset downloads, licences beyond naming the sources, or Blender export;
- frame-time numbers at 400 m / 1 200 agents (Wave 5 measures them).
