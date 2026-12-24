## RB0.2 — Standalone art proof

Accepted cae99c19f2152836b1b00a293e9f11604f80d8bd, contracts v12. Local Bionic first, maximum review effort. No reduced-effort exceptions.

- Created `assets/road_building/proof/` with inventory.gd, board.gd, their UIDs, inventory.tsv, samples.tsv, and swatches/ with .gdignore and 13 PNGs. Added tests/test_rb0_2_a.gd and UID, RB0.2.interface.md, this report and RB0.2.evidence/{comparison.tsv,baked.png,direct.png}.
- Edited assets/CREDITS.md. No contract requests or production changes.
- The 540 root documents include two support files. All 538 paired bodies matched after normalizing the shared paint links and removing inline definitions. Nine pieces reference patterns absent from shared definitions. The standalone versions resolve every paint reference. Counts for zero through four ports are 139, 2, 349, 16 and 32. Leave absent ports empty.
- The test runner discovered package parsing, catalogue uniqueness, joins, connector and pixel tests. Git Bash gate logs from C show exit 0 for scripts/check.sh (693 scripts), scripts/test.sh rb0_2_a (6,209 assertions), assets_credits (27), architecture (1,082) and contract (709). Independent scratch assets_credits rerun also exited 0 with 27 assertions.
- C owns the integrated saved-district exercise and full-suite result in the wave gate. No production surface was replaced in this proof.

### Windowed observations

Compare [direct](RB0.2.evidence/direct.png) and [baked](RB0.2.evidence/baked.png). All 26 direct loads returned OK. The direct board loses the double yellow, path centerline, taper outlines and much of the accessible and charging symbols. The bake retains these details, the zebra gaps and painted green island. Teal is visible outside the curved tapers and junction corners. Oblique miniatures retain the painted boundaries, though small symbols are harder to distinguish.

[Per-piece comparisons](RB0.2.evidence/comparison.tsv) measure mean absolute channel errors in byte units against native librsvg renders and Lanczos half-size references. The curbside strip has the largest RGB difference (31.0058 at half size). Mean alpha error stays below 1.6. The half-size interior crops of both asphalt and paving drop from seven colors to two with direct loading. Use the offline bake for reliable paint and grain.

### Reproduce the offline route

Use the supplied SVG directory as SVG_ROOT. Render each Standalone source with librsvg at its intrinsic dimensions on transparent black, retaining RGBA. The equivalent Git Bash recipe with the librsvg CLI is below. The checked-in samples allow tests and the baked board to run without the package or converter.

```bash
export APPDATA="$(cygpath -w "$PWD/build/art-app")"
proof=assets/road_building/proof
tail -n +2 "$proof/samples.tsv" | while IFS=$'\t' read -r id source rest; do
  rsvg-convert -f png -o "$proof/swatches/$id.png" "$SVG_ROOT/Standalone/$source" || exit 1
done
engine="$(bash scripts/godot.sh)"
"$engine" --headless --path . -s "$proof/inventory.gd" -- "$SVG_ROOT"
"$engine" --path . -s "$proof/board.gd" -- "$SVG_ROOT"
bash scripts/test.sh rb0_2_a
```

The original windowed capture and conversion exit codes were unavailable after interruption. Both boards, the comparison table and all 13 resulting images were verified. The board fixes alpha edges before generating mipmaps. Omit the final board arguments beginning with -- for baked-only inspection.

The supplied notes leave authorship and redistribution rights unresolved. Keep these test specimens and screenshots out of distributed builds. No licence inferred.

Integrated checks passed. See [combined gate](WAVE-GATE.md).
