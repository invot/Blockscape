# Road texture sources

Generated locally on 2026-12-08 with ComfyUI 0.47.4, `flux-2-klein-base-4b`, `qwen_3_4b` text
encoder, `flux2-vae`; euler, CFG 5.0, 14 steps, 1024 x 1024, empty negative prompt. The ComfyUI
graph is the Flux 2 recipe in `AGENTS.md` §2.

Style reference only (looked at, nothing copied or shipped): the MGB Texture Pack preview
sheet and the Sketchfab "Large modular pack of Russian roads" textures. Their licences do not
allow them in this project.

| File | Seed | Prompt |
|---|---|---|
| `asphalt_raw.png` | 41027 | Seamless tileable texture, straight top-down orthographic photograph of an old city asphalt road surface, mid-to-dark grey, fine stone aggregate, faint hairline cracks, a few subtle darker repair patches, no paint, no lines, no markings, no objects, flat overcast even lighting, no shadows, high detail, PBR albedo |
| `concrete_raw.png` | 52811 | Seamless tileable texture, straight top-down orthographic photograph of a weathered light grey concrete sidewalk surface, broom-finished, subtle staining and speckles, no joints, no seams, no lines, no objects, flat overcast even lighting, no shadows, high detail, PBR albedo |

Everything else is code: `scripts/bake_road_textures.gd` flattens the lighting, makes each image
tile, draws the 1.5 m slab joints and the running-bond 0.2 x 0.1 m bricks (whose grain is the
concrete image recoloured to clay), and derives the normal maps. Re-bake with:

    "$(bash scripts/godot.sh)" --headless --path . -s res://scripts/bake_road_textures.gd
