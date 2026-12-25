# RB8.2 C/S report - Road Workshop and three traffic challenges

- Content: `data/scenarios/road_workshop.json`, `market_street_turn.json`, `mill_gate.json`, `two_schools_one_hill.json`. Original six scenario files keep ids, types and checks.
- Each challenge has prebuilt roads/lots/buildings, named route pairs, explicit budget, content version, opening hint, delay cap and readiness objective. Multi-road layouts share a node within 0.5 m at junctions.
- Menu entry: `ScenarioHud` Road Workshop button; picker labels workshop and traffic challenges. Retry / Edit again / Keep in free build on completion; optional hint is dismissible and replayable.
- Tests: scenarios 314/0, ux33_scenario_brief 93/0, playability_fixes 132/0, rb8_2_cs 64/0. Windowed board passed.
- GAP: no separate user-authored accepted-plan editor beyond the existing road tools; challenge starts set up the seeded traffic fixture when mobility exists, and headless balance covers the schedule directly.
