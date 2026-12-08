# 09 — Assets & Pipeline

Owner lane: **assets** (mostly Wave 0 and Wave 5; every lane may *use* assets, no lane may reorganise
the tree).

## 1. Tree

```
assets/
├─ fonts/            Fredoka-Variable.ttf, Inter-Variable.ttf          (SIL OFL)
├─ icons/tabler/     ti-<name>.svg  (68 official Tabler icons)         (MIT)
├─ materials/        *.tres PBR material sets                          (CC0)
├─ textures/         albedo/, normal/, roughness/, ao/                 (CC0)
├─ models/
│  ├─ quaternius/    downtown kit, characters                          (CC0)
│  ├─ kenney/        city kit, roads                                    (CC0)
│  └─ props/         street furniture, HVAC, signage                    (CC0)
├─ hdri/             exterior skies                                    (CC0)
├─ blueprints/       stock *.tres building blueprints (ours)
├─ audio/            ui/, ambience/                                     (CC0)
└─ CREDITS.md        the licensing ledger — every file's origin + license
```

Naming: `snake_case`, no spaces, `category_variant_size.glb` (`storefront_corner_4x3.glb`),
textures `brick_red_2k_albedo.png`. A file whose origin is not in `CREDITS.md` is not allowed to
ship — the ledger is a build gate, not paperwork.

## 2. Licensing rules

- **Only CC0 / MIT / SIL OFL.** No CC-BY-NC, no "free for personal use", no ripped game assets.
- Every download gets a row in `assets/CREDITS.md`: file or pack, source URL, license, date,
  and any modification made.
- Fonts: Google Fonts OFL permits bundling and redistribution inside an application; keep the
  `OFL.txt` next to the font files.
- Icons: Tabler is MIT; keep `LICENSE` in `assets/icons/tabler/`.
- Generated art goes in `assets/generated/` with the prompt used, in `CREDITS.md`.

## 3. Import settings that matter

| Asset | Setting | Why |
|---|---|---|
| `.glb` models | Import as **Scene**; disable `Generate LODs` (we author `visibility_range` ourselves) | automatic LOD reorders materials unpredictably |
| Base-colour / albedo | **VRAM Compressed** (S3TC/BPTC), mipmaps on | 4×–8× less VRAM than lossless |
| Normal maps | `Compress To Normal` on, mipmaps on | wrong normal compression = plastic look |
| UI textures / icons | **Lossless**, mipmaps **off** | crisp at 1:1, no shimmer |
| SVGs | Import as texture at the size you draw (24 × 24 @ 2× = 48) | Godot rasterises SVG at import |
| HDRI | `.hdr`, `Radiance`; use as `sky` + `ambient` | SDFGI wants an ambient source |
| Audio | OGG Vorbis for ambience, WAV for UI | decode cost vs latency |

- Textures shipped at 2K; 4K only for hero surfaces the camera can reach. 8K is a trap: a 400 m
  district does not justify it, and the glass shader already costs fill rate.
- Set `MeshInstance3D.visibility_range_begin/end` per prop (verified property) instead of relying on
  automatic LOD.

## 4. Icons: official Tabler only (do not draw, do not transcribe)

Every HUD icon is an official [Tabler Icons](https://tabler.io/icons) SVG, fetched by
`scripts/fetch_tabler_icons.sh` from the pinned npm package `@tabler/icons` (currently 3.56.0). The
mock's `ICONS` object names which icons the HUD uses; its path data is **not** a source, and three of
its keys (`aliasing`, `party-hat`, `swing`) are not Tabler icons at all — they map to `grid-dots`,
`confetti` and `horse-toy`.

- Need a new icon? Find it on tabler.io, add its name to `ICONS` in the script, re-run it. Never
  hand-write an SVG; `tests/test_hud.gd` rejects any icon without Tabler's `icon-tabler-<name>` class
  and any `&"ti-*"` reference in `ui/` that is not in the set.
- The script's only edits: `currentColor` → `#000000` (Godot's importer has no `currentColor`; tint
  with `icon_tint.gdshader`) and `width/height` 24 → 48 so 24 px draws stay sharp at 150 % UI scale.
- `-filled` names come from Tabler's `icons/filled/` set.
- `ui/icons.gd` exposes `static func get_icon(name: StringName) -> Texture2D` with a `circle-dot`
  fallback.

## 5. Fonts

- `Fredoka-Variable.ttf` (weights 300–700) and `Inter-Variable.ttf` (100–900).
- Load through `FontVariation` with `variation_opentype = {"wght": 600}` (see skill 07 §2).
- Missing font is a **warning**, never a crash: `ui/theme/theme_builder.gd` checks
  `FileAccess.file_exists()` and falls back to `ThemeDB.fallback_font`.

## 6. 3D content strategy, in priority order

1. **Greybox first.** Wave 1–2 use engine primitives and flat materials. A tool is finished when it
   is usable on grey boxes; art arrives after the systems are stable.
2. **CC0 kits second.** Quaternius Downtown kit for architecture (modular storefronts, trims),
   Kenney City Kit for early layout, Poly Haven for textures/HDRI/foliage, ambientCG for materials.
3. **Authored last.** Only what the kits cannot express, and only after 0.3.

Consequence: **no prompt in this pack may block on an asset download.** Every wave must be
completable with primitives; imports are an enhancement applied in Wave 5.

## 7. Blender batch export (optional, Wave 5)

Headless Blender script per kit: normalise origin to the footprint centre, unit scale 1 m, apply
transforms, export `.glb` with `+Y up`, embed a convex collision hull only for props the player can
select. Do not generate collision for facades — selection is analytic (raycast against the building
AABB), physics meshes for 1 000 buildings is wasted work.

## 8. Budgets

| Category | Budget |
|---|---|
| Installer / export size | < 1.5 GB (0.1 target: < 400 MB) |
| VRAM at default camera | < 2.5 GB on a 17 GB card |
| Draw calls, full district | < 1 200 (multimesh + chunking keep this sane) |
| Textures loaded at once | < 60 |
| Materials | < 40 unique; instance the rest |

## 9. Verify

```bash
# every shipped asset has a credit line (test written in P6.2)
scripts/test.sh assets_credits

# no oversized textures (advisory)
find assets -type f \( -name "*.png" -o -name "*.jpg" \) -size +8M -print
```

Windowed: orbit the district at minimum zoom and confirm no texture pops or shimmer; check the
profiler's `video/mem` line against the VRAM budget.
