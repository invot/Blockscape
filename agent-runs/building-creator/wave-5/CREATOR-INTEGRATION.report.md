# Building Creator Wave 5 integration

Wave 5 passed in the isolated `codex/building-creator` checkout. Freebuff implemented all five lanes, then two independent Freebuff agents reviewed the combined result. I replayed the transaction and growth probes, checked Openings in the running game, and sent the fixes to the lane owners. Every Freebuff submission used Ultra.

## Verification

| Check | Result |
| --- | --- |
| `bash scripts/check.sh` | 339 scripts, zero parse failures |
| `bash scripts/test.sh` | 36,586 assertions, zero failures |
| `bash scripts/test.sh architecture` | 608 assertions, zero failures |
| Windowed curbs, Godot 4.8-beta3 Forward+ | Perpendicular and angled cuts each rebuilt one mounted segment. Zero sidewalk triangles remained in either cut. Reload restored the saved curb. The sloped apron had zero measured seam gap. |
| Windowed tower and strict growth | 13 checks passed. All 7,500 body vertices and four site vertices were inside the planned lot. Focused tests use the actual tower on Commercial, Industrial and Park parcels. |
| Windowed Main → Studio | Door Trim, Frame and Glass each built an OptionButton. The Freebuff windowed run confirmed non-default values survived refresh. |
| Targeted curb undo rerun | Reverting one applied curb preserved the second independent curb. |

## Handoff

- BC6.1 owns the game UI and calls the Wave 5 quote and adapter. It also scans the creator stock folder, as specified in its original brief. Register the three real IDs and keep existing stock and user templates reachable.
- BC6.2 uses the strict plan's rendered body and site polygons, selected-variant colorway scope and the existing frontage handoff. Mixed-use eligibility was added to Commercial only.
- BC7.1 owns the runtime registry mount and release scenarios. The independent benchmark found the bake's draw-call advantage depends on instance count. At nine buildings with all details active it used 144 draws versus 61 unbaked, while both reached 60 FPS on the reviewed machine.
- The curb adapter owns a single plan change and can reuse identical existing work at zero incremental charge. This seam uses CR-057 without changing frozen signatures. Parcel batching and snapshot keys are recorded under CR-058.

[Transaction review](BC5.transaction-curb.review.md) · [Growth and runtime review](BC5.pool-runtime-assets.review.md) · [Road fix](BC5.2.fix.report.md) · [Curb undo fix](BC5.1.curb-delta.fix.report.md) · [Commercial zoning](BC5.3.mixed-use.fix.report.md)
