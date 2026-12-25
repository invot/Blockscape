# Asset Credits

Every file under `assets/` must have a row here, or in a pack's own `CREDITS.md`. A pack keeps its
ledger beside its files; `assets/audio/CREDITS.md` is one. `tests/test_assets_credits.gd` finds
every `CREDITS.md` under `assets/` and reads the path column that the file's table header names
(`Path` here, `File` in a per-file pack table), so a new pack needs no test change. Godot's
`*.import` sidecars are covered by the row for the asset they import.

**Folder rows.** A path that ends in `/` covers every file below it, including files added later.
That is the policy: one row can credit a whole pack. The cost is that the gate cannot see a file
dropped into an already-credited folder, so a new pack or a new licence needs its own row and a
reviewer must check it. Per-file rows are used where the source or the licence differs per file, as
in `assets/audio/CREDITS.md`.

Allowed licences only: **CC0**, **MIT**, **SIL OFL**. No CC-BY-NC, no "free for personal use", no
ripped assets. When a pack contains mixed licences, credit the pack and name the exception.

| Asset / pack | Path | Source | Licence | Date | Modified |
|---|---|---|---|---|---|
| Streetcraft vector segments, RB1.2 | `assets/road_building/` | User-supplied segments/SVG/Standalone. Individual source names and SHA-256 in surface_table.gd. | Licence unspecified. Local project use only. Exclude artwork from distribution pending clearance. | 2026-12-23 | Original GDScript bake and resolver, 3× librsvg RGBA crops, masks and paint, lossless mipmapped pages. |
| Streetcraft vector segments, RB0.2 local proof | `assets/road_building/proof/` | User-supplied segments/SVG, README.txt and Parking guide.txt. No source URL or author stated. | Unknown. No licence supplied. Exclude artwork from distribution. | 2026-12-23 | Original inventory and proof tools, 13 Standalone samples rendered with librsvg into export-excluded swatches. The source describes some details as traced approximations. |
| Cosmo, Low Poly Cars | `assets/models/cosmo/cars/` | https://cosmo-art.itch.io (user-supplied lowpoly_cars_free.zip, `license.txt`) | CC0-1.0 | 2026-12-22 | All 12 GLBs. Shared traffic meshes assembled at runtime with paint variants, working lamps, adjusted orientation and scale. |
| Quaternius Stylized Nature MegaKit, Standard | `assets/models/quaternius/nature/` | https://quaternius.com/packs/stylizednaturemegakit.html (user-supplied Standard ZIP, `license_standard.txt`) | CC0-1.0 | 2026-12-22 | Selected 14 glTF meshes with shared textures. Lowercase paths and updated buffer and texture references. In-game foliage tint, scale, and distance variants. |
| Fredoka (variable) | `assets/fonts/Fredoka-Variable.ttf` | https://github.com/google/fonts/tree/main/ofl/fredoka | OFL-1.1 | 2026-12-08 | none |
| Inter (variable) | `assets/fonts/Inter-Variable.ttf` | https://github.com/google/fonts/tree/main/ofl/inter | OFL-1.1 | 2026-12-08 | none |
| Tabler Icons 3.56.0 | `assets/icons/tabler/` | https://tabler.io/icons (npm `@tabler/icons@3.56.0`, fetched by `scripts/fetch_tabler_icons.sh`) | MIT | 2026-12-08 | 69 official SVGs; `currentColor` → `#000000` and 24 → 48 px import size, paths untouched |
| Road surface textures (asphalt, sidewalk slabs, brick path) | `assets/generated/roads/` | Generated locally (ComfyUI, `flux-2-klein-base-4b`); prompts and seeds in `assets/generated/roads/source/PROMPTS.md` | CC0-1.0 (project-generated) | 2026-12-08 | flattened, made tileable, slab joints / brick layout / normal maps drawn by `scripts/bake_road_textures.gd` |
| Font licence texts (Fredoka + Inter) | `assets/fonts/OFL.txt` | https://github.com/google/fonts/tree/main/ofl/fredoka and https://github.com/google/fonts/tree/main/ofl/inter | OFL-1.1 | 2026-12-08 | none |
| UI, build and ambience audio (placeholders) | `assets/audio/` | Generated locally by `assets/audio/source/gen_audio.js` (sine synthesis, no samples); per-file rows in `assets/audio/CREDITS.md` | CC0-1.0 (project-generated) | 2026-12-09 | none |
| Original Building Creator starter templates (Terrace Porch House, Corner Store and Drive-Through, High Street Mixed-Use Tower) | `assets/blueprints/creator/` | Original content authored in this project by the BC5.5 lane through `ExteriorAssembly` and the Building Creator template record. No third-party art, UI or models copied. | CC0-1.0 (project-generated) | 2026-12-10 | authored, not imported; see `agent-runs/building-creator/wave-5/BC5.5.report.md` |
| Original Building Creator finish materials (masonry brick, lap siding, concrete panel, corrugated metal, tinted curtain glass, painted trim) | `assets/materials/building_creator/` | Original procedural PBR textures and materials made in this project by a GDScript generator. No third-party art copied. | CC0-1.0 (project-generated) | 2026-12-10 | 256 px tileable albedo + normal + roughness maps drawn procedurally |
| Blockscape application icon (Windows `.ico` 16–256 px + 512 px PNG) | `assets/icons/app/` | Generated locally (ComfyUI, `flux-2-klein-base-4b`, 768 px, 12 steps, seed 3002; prompt: cozy stylized 3D miniature of a square town block with a ring road, cars, market plaza) | CC0-1.0 (project-generated) | 2026-12-11 | white background cut to alpha with a soft drop shadow, cropped, resized; ≤48 px frames lightly sharpened |
| Build mode architectural material families (manifest, roof shader, 14 tileable albedo/normal/mask sets, masks for the reused Building Creator brick, siding and panel maps, 62 materials, ten preview renders) | `assets/build-mode/styles/` | Original, made in this project by `assets/build_mode/bm2_3_a/generate_styles.gd` and `render_styles.gd`; no third-party art, nothing downloaded | CC0-1.0 (project-generated) | 2026-12-22 | procedural 256 px maps; previews rendered in Godot |
| Build mode style generator and renderer scripts | `assets/build_mode/bm2_3_a/` | Authored in this project (BM2.3) | CC0-1.0 (project-generated) | 2026-12-22 | none |
| Build mode plants (23 species, 92 meshes, 11 materials, three shaders, variation mask) | `assets/build-mode/vegetation/` | Trees, shrubs, ferns, broad grass and the two tall flowers derive from the Quaternius Stylized Nature MegaKit already listed above (https://quaternius.com/packs/stylizednaturemegakit.html); lawn, meadow and ornamental plants are original, made by `assets/build_mode/bm4_2_a/generate_vegetation.gd`. Nothing downloaded | CC0-1.0 | 2026-12-23 | fewer triangles, three levels of detail, baked tints and wind weights |
| Build mode plant generator and viewer scripts | `assets/build_mode/bm4_2_a/` | Authored in this project (BM4.2) | CC0-1.0 (project-generated) | 2026-12-23 | none |
| Build mode path finishes (seven surfaces: 11 tileable albedo/normal/edge maps, 9 materials, one shader, manifest and metre-scale geometry builder) | `assets/build-mode/paths/` | Original, made in this project by `assets/build_mode/bm5_3_a/generate_paths.gd`; brick paving reuses the road brick maps listed above. Nothing downloaded | CC0-1.0 (project-generated) | 2026-12-23 | procedural 512 px maps |
| Build mode path generator, viewer and shimmer probe | `assets/build_mode/bm5_3_a/` | Authored in this project (BM5.3) | CC0-1.0 (project-generated) | 2026-12-23 | none |

Columns:

- **Asset / pack** — the name a human would search for.
- **Path** — the folder or file this row covers (a folder covers everything below it).
- **Source** — the exact URL, not the site name.
- **Licence** — `CC0-1.0`, `MIT`, `OFL-1.1`.
- **Date** — when it entered the project.
- **Modified** — anything done to it (re-export, atlas, retopo). `none` is a valid value.

---

## Music (`res://music/`, outside `assets/`)

| Asset / pack | Path | Source | Licence | Date | Modified |
|---|---|---|---|---|---|
| Kevin MacLeod — 28 tracks (Americana … Wholesome) | `music/` | https://incompetech.com/music/royalty-free/ | CC-BY-4.0 | 2026-12-08 | none; sorted into Calm/Steady/Upbeat in `ui/settings/music_library.gd` |

**CC BY 4.0 is not on the allowed list above.** It is permissive but requires attribution, so the
credit line in `MusicLibrary.ATTRIBUTION` is shown at the foot of every Settings > music tab and
must also appear in the shipped credits screen (P5.3). Keep it if the music stays.

---

## Build mode BM7.2: exterior finishes (ours, no download)

| Item | Path | Source | Licence | Date | Changes |
|---|---|---|---|---|---|
| Exterior finishes and kit: manifest, shader, 19 materials, board, composite, concrete, canvas and lattice maps | `assets/build-mode/exteriors/` | Original, made in this project by `assets/build_mode/bm7_2_a/generate_exteriors.gd`; paver, brick, shingle, tile and seam maps reused from BM2.3 and the Building Creator sets. Nothing downloaded | CC0-1.0 (project-generated) | 2026-12-23 | procedural maps |
| Exterior generator and sheet renderer | `assets/build_mode/bm7_2_a/` | Authored in this project (BM7.2) | CC0-1.0 (project-generated) | 2026-12-23 | none |

## Build mode BM8.3: climbing plants and lattice finishes (ours, no download)

| Item | Path | Source | Licence | Date | Changes |
|---|---|---|---|---|---|
| Six climbing species (stem, leaf, flower and hanging meshes built in code, one shader) and ten lattice finishes with a timber grain map | `assets/build-mode/climbers/` | Original, made in this project by `climber_shapes.gd` and `assets/build_mode/bm8_3_a/generate_lattice.gd`. Nothing downloaded | CC0-1.0 (project-generated) | 2026-12-24 | procedural |
| Climber viewer and grain generator | `assets/build_mode/bm8_3_a/` | Authored in this project (BM8.3) | CC0-1.0 (project-generated) | 2026-12-24 | none |

## Build mode BM9.2: decoration items (ours, no download)

| Item | Path | Source | Licence | Date | Changes |
|---|---|---|---|---|---|
| 40 decoration items in six collections (pots, planters, shutters, lights, mailboxes, numbers, seating, tables, menus, shop displays, signs, canopies, vents, service details): meshes built in code, one shader, no textures. Flower-head and trailing leaf shapes are reused from the BM8.3 climbers | `assets/build-mode/decoration/` | Original, made in this project by `decor_shapes.gd`. Nothing downloaded | CC0-1.0 (project-generated) | 2026-12-24 | procedural |
| Decoration viewer and district check | `assets/build_mode/bm9_2_a/` | Authored in this project (BM9.2) | CC0-1.0 (project-generated) | 2026-12-24 | none |

## Build mode BM10.3: building sounds and ambience (ours, no download)

| Item | Path | Source | Licence | Date | Changes |
|---|---|---|---|---|---|
| 14 cues (timber, stone, brick, metal, concrete, glass, tile, soil, gravel, vegetation, paint, snap, undo, cancel; 3 or 4 variants each, 16-bit 32 kHz mono WAV), three ambience loops (wind, birds, neighbourhood; Ogg Vorbis) and the cue table | `assets/audio/build-mode/` | Original synthesis, made in this project by `assets/build_mode/bm10_3_a/generate_audio.gd`; no samples, nothing downloaded | CC0-1.0 (project-generated) | 2026-12-24 | loops encoded with ffmpeg libvorbis |
| Sound generator and cue gate | `assets/build_mode/bm10_3_a/` | Authored in this project (BM10.3) | CC0-1.0 (project-generated) | 2026-12-24 | none |

## Pending imports (not yet in the tree)

The plan does not require any of these before Wave 5 (`docs/00-STRATEGY.md` §10 Q2).

| Expected pack | Where it will live | Licence to verify |
|---|---|---|
| Quaternius Downtown City MegaKit | `assets/models/quaternius/` | CC0 |
| Quaternius Universal Base Characters | `assets/models/characters/` | CC0 |
| Kenney City Kit (Suburban/Commercial/Roads) | `assets/models/kenney/` | CC0 |
| Poly Haven textures + HDRIs | `assets/textures/`, `assets/hdri/` | CC0 |
| ambientCG PBR material sets | `assets/materials/` | CC0 |
