# RB0.2 · Art proof for roads and building sites

Read `res://assets/road_building/proof/samples.tsv` by id. Each source is relative to Standalone/. The matching `swatches/<id>.png` is native-size sRGB with a straight alpha mask. For example `add_left` grows from [44,44] to [0,88] with the lower edge fixed. `mixed_90` has no ports. Orient the entire piece by rotation, never by mirroring the glyphs. Positive x runs forward and y grows toward the right. Repeat only at a nonzero repeat_x in SVG units. Split and direction describe the drawing, never graph routing.

`inventory.tsv` joins by source filename. Port tuples give the transverse offset and span measured from the top or left. Empty means no declared connector. Shared and standalone hashes cover the original bytes. Specimens are local test data under .gdignore and must stay out of shipped assets while redistribution terms remain unknown. No production API or contract changes.
