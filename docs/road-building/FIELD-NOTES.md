# What the road videos teach

[Plan and prompts](README.md) · [SVG inspection](SURFACES.md) · [Interaction and traffic tests](PLAYBOOK.md)

These are notes from selected playback windows and available YouTube captions. The timestamps open the moments to study. The design column is a Blockscape proposal. Use the demonstrated actions, visual hierarchy and feedback with Blockscape's own interface and the supplied road artwork. No video frames or third-party game assets are needed in the project.

## Planning a whole district

| Watch | What to notice | What to build |
|---|---|---|
| [James Simo · planning phase, 10:17](https://www.youtube.com/watch?v=cZ2LSrYO-Xw&t=617s) and [switching views, 23:21](https://www.youtube.com/watch?v=cZ2LSrYO-Xw&t=1401s) | The discussion introduces a draft. The demonstration separates the state of the plan from the look of the map. Parcels remain legible against water, grid and terrain. | Stay in the district. Enter the road tool directly overhead. A temporary street-level check must keep the draft, undo history and quote. |
| [Contours, 23:30](https://www.youtube.com/watch?v=cZ2LSrYO-Xw&t=1410s) and [grades and forecast, 23:51](https://www.youtube.com/watch?v=cZ2LSrYO-Xw&t=1431s) | Thin elevation lines crowd together over steep terrain. A second overlay and a running cost forecast answer different questions. | Offer independent grid snapping and a grade display. Mark the steepest stretch on the proposed line. Keep the total and remaining cash visible. |
| [Review, 28:31](https://www.youtube.com/watch?v=cZ2LSrYO-Xw&t=1711s) | The review returns the player to another draft. The presenter describes the review itself as unfinished. | Give the review a job. Select the worst queue to jump back to the movement that caused it, retaining the last run for comparison. |

## The map and the first five minutes

| Watch | What to notice | What to build |
|---|---|---|
| [Trafficity first look, 3:10–3:43](https://www.youtube.com/watch?v=ShQuV0Qn26I&t=190s) and [4:06](https://www.youtube.com/watch?v=ShQuV0Qn26I&t=246s) | A curve setting changes corner behavior. Long thin guides line up opposite sides of a loop. The presenter calls attention to how easy it is to recover the money. Water, broad pale terrain bands and stacked dark hills read well from above. | Start free, show tangent and alignment guides, expose the snap state and price beside the pointer. Make exploration free until Apply. Use real elevation for contours. The bands alone do not establish a measurable slope. |
| [12:13–12:26](https://www.youtube.com/watch?v=ShQuV0Qn26I&t=733s), [34:16–34:58](https://www.youtube.com/watch?v=ShQuV0Qn26I&t=2056s) and [37:10](https://www.youtube.com/watch?v=ShQuV0Qn26I&t=2230s) | The player initially reports being unable to upgrade. Later they work on joins, choose the wrong main road, then tackle capacity. The sequence shows how hard the upgrade path can be to discover. | Show Add lane on selection, preview which arm keeps priority, and allow a direct reversal before accepting. Never infer an irreversible priority decision from click order. |
| [24:35](https://www.youtube.com/watch?v=ShQuV0Qn26I&t=1475s) | One truck holds a line of vehicles near the industrial driveways. | Let a queue lead back to its blocked exit. Distinguish an unreachable turn from a busy turn. A wider approach can leave the obstruction untouched. |

## One lane at a time

| Watch | What to notice | What to build |
|---|---|---|
| [GrimTacos · T-junction, 1:51](https://www.youtube.com/watch?v=uiaJ2kyLzR0&t=111s) through [2:02](https://www.youtube.com/watch?v=uiaJ2kyLzR0&t=122s) | Small square targets sit inside and outside a looping road. The demonstration highlights a parallel section, previews a green strip with lengths and local accept/cancel buttons, then continues the exit separately. | Use larger, labelled outside handles. Drag along the road for an added lane and pull away for an exit. Our exit bends from the split marker and continues beside the receiving lane by default. Merging takes an explicit choice. The exact drag thresholds and single-gesture switch are our design. The guide shows the affordance and a multi-step construction. |
| [Trafficity review, 2:09–2:33](https://www.youtube.com/watch?v=G_OKUYfgafo&t=129s) | The reviewer describes a few free-angle clicks. A narrow highlighted strip and a price track a lane addition alongside an existing road. | Keep the host road visible and the new strip distinct. Quote only changed work. Let the player finish a short turn pocket without rebuilding the block. |
| [2:33–2:59](https://www.youtube.com/watch?v=G_OKUYfgafo&t=153s) | Phase cards show arrows for permitted movements. The narration links routing and merging to lane choice. | Start with a working automatic layout. Offer a movement diagram, phase durations and a cycling preview when the player asks for detail. Use the same turn data in routing. |
| [5:22–5:50](https://www.youtube.com/watch?v=G_OKUYfgafo&t=322s), [6:52](https://www.youtube.com/watch?v=G_OKUYfgafo&t=412s) and [8:58–9:40](https://www.youtube.com/watch?v=G_OKUYfgafo&t=538s) | The reviewer questions whether another lane always helps, discusses weaving and summarizes player complaints about merges and undo. They also mention a later undo fix and positive tutorial feedback. | Compare identical demand before and after. Reward clearing the downstream bottleneck. Teach one action at a time and let the player reverse each experiment. Calibrate traffic using measured fixtures. |

## More from the requested channels

| Channel and sample | Observed evidence | Blockscape application |
|---|---|---|
| [CyberStorm Games](https://www.youtube.com/@CyberStormGamesOfficial/videos) · [Junxions Move-It, 1:04](https://www.youtube.com/watch?v=YyiDYc-eypA&t=64s) and [2:16](https://www.youtube.com/watch?v=YyiDYc-eypA&t=136s) | Revealing every anchor exposes how the junction fits together. The presenter then reconnects a missing walkway, with distance and angle shown in place. | Reveal handles for the selected approach first. Preserve sidewalk continuity automatically, with a repair target if impossible. Keep advanced anchors behind Edit details. |
| Same channel · [Surface Lift, 2:55](https://www.youtube.com/watch?v=ZatAqIvIL-U&t=175s) and [5:06](https://www.youtube.com/watch?v=ZatAqIvIL-U&t=306s) | A walkway continues across a minor access. Later an angled surface bridges a small height change. | Give the sidewalk a small curb and lower it through crossings. Use a short ramp at the driveway. Check the result at walking height. |
| [GrimTacos – EN](https://www.youtube.com/@grimtacos_en/videos) · [Traffic jams, 0:50](https://www.youtube.com/watch?v=D6qNTlrsFMo&t=50s), [1:36–1:56](https://www.youtube.com/watch?v=D6qNTlrsFMo&t=96s) | Directional demand markers, dashed turning paths and linked stop lines make the active phase visible. The on-screen guide gives timing advice for that setup. | Show the origin and destination of a blocked turn and the state of its signal. Test phase changes against actual demand. Avoid a universal best timing. |
| [Highways & Co.](https://www.youtube.com/@highwaysandco/videos) · [Demo, 0:12](https://www.youtube.com/watch?v=06Od21LVdhU&t=12s), [0:27](https://www.youtube.com/watch?v=06Od21LVdhU&t=27s) and [0:47](https://www.youtube.com/watch?v=06Od21LVdhU&t=47s) | Budget and missing connections are visible above a complex road layout. Later shots show different interchange footprints across farms and water. | Keep budget and unserved routes visible together. Give players an open design problem and a fixed test set. |
| Same channel · [One month of work, 0:29](https://www.youtube.com/watch?v=3PmGh06HBXA&t=29s) | Paint, arrows, a striped triangular separation and shadows make diverging lanes and different elevations readable. | Draw a clear split nose and faded context below bridges. Make crossing and connecting visually distinct before committing. |

The GrimTacos notes use visible controls and on-screen text. The two Highways & Co. clips are primarily visual with music. The remaining notes combine frames with auto-generated captions. The channel review covers the selected examples listed above.
