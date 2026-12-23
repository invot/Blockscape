# BM2.3 interface: style and material ids (A -> B, H, C)

Ids below are final. Files appear under `assets/build-mode/styles/` while I implement.

## Access (no class_name; preload)
```gdscript
const Styles := preload("res://assets/build-mode/styles/style_manifest.gd")
Styles.style_ids() -> Array[StringName]          # the ten, in display order
Styles.style(id) -> Dictionary                   # {} if unknown (deep copy)
Styles.resolve_style(id) -> StringName           # maps old plan styles; unknown -> &"cottage"
Styles.label(id) -> String
Styles.slot_choices(id, slot) -> Array[StringName]
Styles.default_id(id, slot) -> StringName        # first choice
Styles.fallback_id(id, slot) -> StringName       # an existing BuildingMaterials id
Styles.material(material_id) -> Material         # null if unknown or unloadable: draw the fallback
Styles.material_fallback(material_id) -> StringName  # BuildingMaterials id
Styles.material_info(material_id) -> Dictionary  # label, path, colour, texture_scale, roughness, mask, fallback
Styles.materials() -> Dictionary                 # id -> Material, mergeable into BuildingMaterials.all()
Styles.preview(id) -> Texture2D                  # square swatch for H (null if missing)
```
`style()` entry: `{id, label, preview: String path, slots: {wall|roof|foundation|trim|frame|accent: {choices: Array[StringName], fallback: StringName}}}`.
Materials are `Material` (walls StandardMaterial3D, pitched roofs ShaderMaterial): never cast to StandardMaterial3D. No UVs needed (triplanar / object-space).

## Style ids
`cottage suburban craftsman victorian brick contemporary urban commercial industrial civic`
Old `BlockPlan.style` values: `modern` -> contemporary, `townhouse` -> brick, `shop` -> commercial, `cottage`, `industrial` unchanged.

## Material ids (choices per slot, first = default; fallback in brackets)
| style | wall | roof | foundation | trim | frame | accent |
|---|---|---|---|---|---|---|
| cottage | bm_stucco_cream bm_stucco_butter bm_stucco_white [paint_cream] | bm_roof_clay bm_roof_shake_brown [roof_red] | bm_found_fieldstone bm_found_brick [stone] | bm_trim_white bm_trim_cream [paint_white] | bm_frame_walnut bm_frame_white [trim] | bm_accent_teal bm_accent_red [paint_teal] |
| suburban | bm_lap_sky bm_lap_mist bm_lap_butter [paint_siding] | bm_roof_asphalt bm_roof_shake_brown [roof_slate] | bm_found_block bm_found_brick [stone] | bm_trim_white bm_trim_cream [paint_white] | bm_frame_white bm_frame_black [paint_white] | bm_accent_red bm_accent_navy [paint_red] |
| craftsman | bm_shake_sage bm_shake_moss bm_shake_tan [paint_sage] | bm_roof_shake_brown bm_roof_asphalt [roof_brown] | bm_found_riverstone bm_found_brick [stone] | bm_trim_tan bm_trim_cream [limestone] | bm_frame_walnut bm_frame_white [trim] | bm_accent_ochre bm_accent_cedar [paint_orange] |
| victorian | bm_fishscale_plum bm_fishscale_rose bm_fishscale_blue [paint_plum] | bm_roof_slate_violet bm_roof_slate_dark [roof_slate] | bm_found_brick bm_found_limestone [paint_brick] | bm_trim_cream bm_trim_white [cream] | bm_frame_white bm_frame_walnut [paint_white] | bm_accent_teal bm_accent_ochre [paint_teal] |
| brick | bm_brick_red bm_brick_brown bm_brick_buff [paint_brick] | bm_roof_slate_dark bm_roof_clay [roof_slate] | bm_found_limestone bm_found_granite [limestone] | bm_trim_white bm_trim_stone [paint_white] | bm_frame_white bm_frame_black [paint_white] | bm_accent_navy bm_accent_red [paint_blue] |
| contemporary | bm_render_white bm_render_greige [porcelain] | bm_roof_membrane_dark bm_roof_zinc [roof_slate] | bm_found_concrete_dark bm_found_block [concrete] | bm_trim_charcoal bm_trim_white [trim] | bm_frame_black bm_frame_bronze [trim] | bm_accent_cedar bm_accent_orange [timber] |
| urban | bm_panel_charcoal bm_panel_graphite_blue [paint_charcoal] | bm_roof_zinc bm_roof_membrane_dark [zinc] | bm_found_granite bm_found_concrete_dark [concrete] | bm_trim_stone bm_trim_charcoal [limestone] | bm_frame_black bm_frame_bronze [trim] | bm_accent_orange bm_accent_yellow [paint_orange] |
| commercial | bm_tile_teal bm_tile_sand bm_tile_coral [paint_teal] | bm_roof_gravel bm_roof_membrane_dark [concrete] | bm_found_granite bm_found_limestone [stone] | bm_trim_cream bm_trim_white [cream] | bm_frame_bronze bm_frame_black [bronze] | bm_accent_coral bm_accent_yellow [awning] |
| industrial | bm_corrugated_rust bm_corrugated_grey bm_corrugated_ochre [terracotta] | bm_roof_seam_galv bm_roof_zinc [concrete] | bm_found_concrete_dark bm_found_block [concrete] | bm_trim_charcoal bm_trim_stone [trim] | bm_frame_black bm_frame_bronze [trim] | bm_accent_yellow bm_accent_orange [paint_yellow] |
| civic | bm_ashlar_limestone bm_ashlar_sandstone [limestone] | bm_roof_copper bm_roof_lead [roof_teal] | bm_found_granite bm_found_limestone [stone] | bm_trim_stone bm_trim_white [limestone] | bm_frame_bronze bm_frame_white [bronze] | bm_accent_navy bm_accent_red [paint_blue] |

Contract requests: none.
