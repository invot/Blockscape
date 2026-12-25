# RB6.3 V — Give turn rules real consequences

- Turn toggles store manual overrides; arm reset clears them from the stored record. Signal phase validation rejects same-approach, same-exit and head-on greens with named conflicts. Crossings without sidewalk access block until disabled.
- Checks: `tests/test_rb6_3_v.gd` 22/0. NOT RUN: live vehicle yielding/queue behavior at controlled junctions.
