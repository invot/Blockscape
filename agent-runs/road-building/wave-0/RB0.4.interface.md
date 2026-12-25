# RB0.4 · Traffic baseline fixture

Starting revision cae99c19f2152836b1b00a293e9f11604f80d8bd, contracts v12. Test-only records under tests/acceptance/road_building/rb0_mobility/. No changes to production signatures.

West (−80, 0) → T (0, 0) → north (0, −80) turns left from a two-lane approach to a one-lane exit, all at 36 km/h in the XZ plane. The straight arm ends at east (80, 0). A shorter diagonal walkway on a private lot connects west and north. Replay 0, 450 and 2700 vehicles/hour separately on the same network.

Each sample reports settled approach and exit speeds (m/s), T delay (s), exit saturation, commute index and the exit pixel from TrafficOverlayProvider.build_image(). A separate rebuild disconnects the east arm with a second trip pending. Only the local TrafficSim receives demand. No registration, events, district loads, simulation ticks on the live clock or writes to the road network.
