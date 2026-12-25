# RB0.4 · Measured traffic baseline

## District and visible cars

[Mill approach, saved and reopened](../RB0.1.evidence/junction.jpg) shows eight cars along the horizontal road and four on the rising arm. [After adding a street and stalls](../RB0.1.evidence/parking.jpg), there are cars along the new street too. These are visible counts in a still image. The windowed district smoke mounts RoadRoot without MobilityRoot. On the same Mill input, the headless fixture found a two-edge west–east route, zero assigned trips, 0 average saturation, a 1.0 frontage speed ratio and 0 seconds of junction delay after twenty ticks.

* [R's producer trace](../RB0.3.interface.md) identifies RoadRoot → RoadTraffic → StreetCircuit. RoadTraffic places parked cars, runs through traffic and phases local cars on closed circuits. Local slots and curb heights are independent of TrafficSim. The stills cannot establish vehicle movement or class.
* In the accepted tree, a source search outside tests for add_trip, set_load and set_edge_volume found only the definitions and comments in TrafficSim. The first assigns demand to a free-flow route. The other two assign manual volume to both directions or to one. Tier A household demand and citizen movement do not feed these motor trips.
* MobilityRoot rebuilds on the coalesced road change, sets up both graphs, TrafficSim and the overlay, and publishes saturation to metrics on rebuild and every 20 ticks. Two GameClock ticks advance one aggregate step. MobilityService returns the slower directional speed and sums intermediate node delays in the commute index. TrafficOverlayProvider stamps this slower speed ratio on a 4 m grid.

## Isolated west-to-north comparison

Two runs of `bash scripts/test.sh rb0_4_v` returned identical results. Values below are predictions after settle(). The color comes from the uncached overlay image at (0, −40) as RGBA8.

| Input vph | Approach m/s | Exit m/s | T delay s | Exit v/c | Commute index | Exit pixel |
|---:|---:|---:|---:|---:|---:|---|
| 0 | 10.000000 | 10.000000 | 0.000000 | 0.000 | 1.000000 | #38bd5cb8 |
| 450 | 9.999634 | 9.994144 | 0.265625 | 0.250 | 0.983368 | #38bd5cb8 |
| 2700 | 9.546895 | 5.683837 | 2.062500 | 1.500 | 0.652603 | #e03d38b8 |

The 1800 vph exit saturates before the 3600 vph approach. T delay uses incoming saturation only. Even at 1.5 v/c the exit receives all 2700 vph in this model. There is no finite storage or measured spillback. The overlay gives the same green to zero and light flow at ≥97% free speed. Check volume and assigned demand explicitly when deciding whether to score a run.

The private diagonal is a 113.14 m walk. The motor route covers 160 m on approach and exit. The diagonal gets no motor edge, speed or traffic paint.

## One topology rebuild

Disconnecting the east arm reduced the two trip records to the surviving 2700 vph left turn. Its current volume survived and stayed at 2700 after another step, alongside a retained reverse 75 vph manual load. Tick count and an unchanged curb point ID survived. Lane revision advanced once, the T lost junction status, and the east edge volume, speed, end delay and overlay stamp disappeared. A fresh model on the district rows starts empty.

## Isolating comparisons

Copy candidate geometry and stable IDs into an unregistered graph instance, as in the fixture. Use fixed release ticks and a named, versioned schedule separate from live simulation. Count unreachable trips independently because setup() discards them. Run with a private tick counter, no scene registration, metrics writes, events or save provider. In traffic review hide cosmetic circuits and show measured movement records. Reject missing or zero demand and discard results when the source revision changes. These are design constraints for the test mode. This wave only measures existing behavior.
