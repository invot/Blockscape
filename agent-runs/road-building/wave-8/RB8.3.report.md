# RB8.3 V report - two winning strategies and balances

Audited traces use `TrafficTrial.simulate` and live `TrafficSim` on the exact challenge layout and route pairs, ticks 24, seed 11, content version 1.

| Challenge | Baseline delay s | Roundabout s | Widened street s | Live baseline / roundabout / widened (s) | Cap (s) |
|---|---|---|---|---|---|
| Market Street Turn | 3.78 | 2.08 | 1.61 | 8.22 / 6.52 / 3.39 | 7.0 |
| Mill Gate | 3.50 | 1.92 | 1.51 | 7.69 / 6.11 / 3.20 | 6.5 |
| Two Schools, One Hill | 9.44 | 5.19 | 6.74 | 10.83 / 8.71 / 5.73 | 9.0 |

- Two distinct strategies per challenge: junction roundabout record and widened two-lane street profile. Both keep all trips (trips_added == trips_total) and cut measured trip delay by more than 25%. Both pass the live delay cap; the seeded baseline fails every cap.
- Anti-cheat: no-op repeats baseline exactly; an empty network adds zero trips; an isolated origin leaves trips incomplete while the demand id stays identical; missing plan_accepted/measured/demand/version rejects publishing in RB8.1 tests.
- Commands: `bash scripts/test.sh rb8_3_v` 46/0.
- GAP: parking-only removal, cosmetic edit beyond empty-network/extra-node checks, and resident-queue fairness cap are not each measured as separate traces; still-widening costs are not charged against a per-edit budget transaction in this fixture (explicit budgets exist in content and budget objective starts incomplete).
