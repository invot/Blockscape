# Road building · Wave 0 handoff

Accepted start is cae99c19f2152836b1b00a293e9f11604f80d8bd (build-mode-wave-5-end), contracts v12, on codex/road-building in D:/projects/Blockscape-roads. Do not write to the main checkout. Its personal road changes and in-progress build-mode Wave 6 have separate owners. No production changes this wave.

| Assignment | Exclusive files in addition to own report, interface, evidence, marker and associated import/UID files |
|---|---|
| RB0.1 C | tests/acceptance/road_building/rb0/, tests/test_rb0_1_c.gd, agent-runs/road-building/BASELINE.md, handoff and gate, initial copy of docs/road-building/ |
| RB0.2 A | assets/road_building/proof/, assets/CREDITS.md, tests/test_rb0_2_a.gd |
| RB0.3 R | tests/acceptance/road_building/rb0_roads/, tests/test_rb0_3_r.gd |
| RB0.4 V | tests/acceptance/road_building/rb0_mobility/, tests/test_rb0_4_v.gd |

C runs the clean gates before release. A, R and V then work concurrently. A publishes manifest keys and a windowed swatch board. R shares the vehicle source and contact-height findings with V. Each lane reports the focused filter and its regression filter. C coordinates the windowed smoke and shared parse, architecture, contract and full-suite runs against one combined revision for all lanes. Use scratch APPDATA under build/ per process. Only C stages, commits or tags.

The district fixture uses west → junction → east, a skew uphill arm, a bridge, a pedestrian path and an occupied frontage. Keep all IDs and costs stable. V supplies its own constrained turn case. A uses the supplied standalone package for local preparation only. Flag unsupported patterns and unresolved redistribution terms separately. No changes to contracts in this wave.

Preflight parse passed for 686 scripts. Full suite passed with 84,972 assertions and no failures. PreviewPipeline shutdown and engine cleanup messages already occur here.
