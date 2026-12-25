# RB5.2 R — Parking conversion and traffic lane consumption

- Side-specific parallel parking loss (`floor(m/6)`), shortening saves bays, no-parking sides are never charged, approval marks `parking_conversion` and discloses every affected bay.
- Approved conversion applies, saves, reloads, undoes and refunds exact cents; locked parcels reject even with approval.
- `TrafficSim` consumes `LaneGraph` lane links: `add_lane_trip` uses directed lane routes and exposes flow, saturation, delay and trip counts; wrong-way trips are refused.
- Checks: `tests/test_rb5_2_r.gd` 34/0. NOT RUN: driving-at-speed visual lane change (out of Wave 5 scope).
