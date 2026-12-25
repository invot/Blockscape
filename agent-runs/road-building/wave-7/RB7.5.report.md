# RB7.5 C/S — Repeatable test trips and session best

- Versioned schedules with fixed seed, stable demand identity, explicit/live/sample-peak source labels, reachability validation, constant trip totals after road removal, zero baseline handling and old saves without trial state. Session best keeps its plan and result; restore best reproduces it without applying to the city.
- Checks: `tests/test_rb7_5_cs.gd` 32/0. NOT RUN: full scenario-catalog challenge wiring (Wave 8 scope).
