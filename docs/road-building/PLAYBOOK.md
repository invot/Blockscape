# Road building playbook

[Plan and assignments](README.md) · [Visual references](FIELD-NOTES.md) · [Surface recipes](SURFACES.md)

These are proposed behaviors and starting values. Keep the observable results when adapting them to the accepted checkout. Any new public data or action below goes through the contract process first.

## 1. The first minute

Open Roads in a live district or start **Road workshop** from the scenario catalogue. Workshop supplies a ready district, traffic sources, destinations, free funds and optional rush hours. A player can draw, test and save indefinitely without zoning a lot or growing a city. Existing districts retain their own money and progression rules. Offer the same tools from both entrances.

1. The camera settles directly overhead around the current focus. Water, elevation bands, contours, buildable space, protected parcels, street footprints and connected ends survive the transition. A short hint says **Click to start · Drag the bend to curve**. One ordinary street is ready.
2. Click the bank of a pond and click farther up the shore. A straight draft appears with a large bend grip. Pull that grip around the water. The centerline, final markings, curb, cost and steepest grade move together. Continue from the end without selecting a tool again.
3. Select a road near a busy T. Two small plus signs sit just outside the pavement at the selected node. Drag the near one toward the T. A short lane grows beside the original and ends at the stop line. Yellow hatching marks two parking spaces that would be lost. Pull back until both remain or choose **Use 2 parking spaces**.
4. Choose **Test traffic**. Watch a fixed rush hour on the draft, pause where vehicles queue, select a movement, and change it. Compare the same rush hour. **Apply** spends the displayed amount once. **Discard** restores the starting map. The scenario can be retried immediately.

## 2. What happens under the pointer

| Player action | Response | Recovery and edge cases |
|---|---|---|
| Enter Roads | Save projection, transform, limits, focus, zoom, time/speed, active overlays, visibility and input ownership. Pause the district for the draft. Use a true orthographic view looking down −Y with a stable screen-up direction. | Pan, zoom about cursor, inspect in 3D and return. On exit restore the original state, including a previously paused clock. Honor reduced motion and modal focus. |
| Inspect ground | Broad muted terrain bands under charcoal streets. Fine elevation lines with labelled major contours, water edge and parcel outlines. Fade trees, roof occlusion and traffic clutter. Add a scale, north arrow and optional grade shading. | Use the visible terrain triangles. Label peak grade as rise / horizontal run in percent and show where it occurs. Sample the actual proposed deck separately. Hatch failures with text. Switch decks at bridges. A crossing with clearance has no connection dot. |
| Click–click or drag–release | Set a straight span in two clicks or one drag. Show a distinct midpoint grip and an endpoint continuation ring. Drag the grip to bend the span, or use Start → Through → End in Curve. | The third point is on the visible result. Preserve endpoint tangents when continuing, unless the player asks for a corner. Support chained arcs, S curves and moving an existing bend. Straighten restores the chord. |
| Aim at a target | Default to Free with road magnets. Use node → compatible segment → tangent/parallel → angle → grid → raw pointer. Offer separate switches for Road, Guides, Angle and Grid. Label the winning target. | Use screen distance and stable IDs as tie breakers. Retain the target until a wider release radius. A bypass modifier and visible Free action work during a curve. Grid constrains requested anchors only. Turning it on mid-draft never moves an earlier point. |
| Pick a road or hover a node | An edge plus appears on each available side of each nearby editable node. Pointing midway offers a hollow candidate node. Selecting the road also exposes **Add lane** in its inspector. | Keep hit areas at least 32 logical pixels with a visible focus ring. At wide zoom display only nearby or selected targets. Offer a chooser where they overlap. A keyboard or click-only user can select the same side, start, end and action. |
| Pull along the edge | Highlight the affected interval, with travel arrows, fixed opposite curb, entry and exit tapers and a local **Follow** label. Release stages a single edit. Click the plus then a second station for the same result. | Resolve left and right relative to the highlighted travel arrow. Reverse direction explicitly. Drag the end again to shorten, end at a stop bar or continue past a compatible section. Choose **Merge into lane** to return traffic to an existing lane. Remove lane reverses the same interval. |
| Pull away | Preview **Branch** from the same starting handle. Mark the split, hold the lane parallel up to it and start the curve exactly there. At a compatible edge preview **Continue beside**. Offer **Merge into lane** as a separate choice for this connection. | Switching an explicit Follow / Branch lock prevents accidental changes. While unlocked, try switching at 24 logical pixels beyond the predicted outer edge and switching back inside 12, following the *curved* host. Tune at multiple zooms. Reject an opposing merge or inadequate weaving space and suggest the next valid station. |
| Select an intersection | Highlight all legal movements for one arm. Offer priority, signal, turn pocket, roundabout and move/reshape. Preview priority arrows, turn bans, crossings, protected parcels and changed pavement. | Begin with a working automatic choice. Let the player flip priority, reset just this arm or undo the whole conversion. Keep unrelated manual settings. Flag ambiguous remaps before Apply. |
| Cancel or correct | Escape unwinds the current drag, then the pending span. Backspace removes the last draft step when the canvas owns focus. Undo/redo stays inside a dirty draft. | No click-through, charge or placement on focus loss. Leaving a dirty plan offers Apply, Discard or Keep editing. After Apply, one district undo restores the entire pre-edit state and exact cents. |

### One handle, two arrival choices

The plus sits outside the road. Pull along the edge to widen it. Pull away to place a split marker. Moving the destination reshapes only the part after that marker. Select the marker itself to move the split.

| At the receiving road | What the player sees | What traffic does |
|---|---|---|
| **Continue beside** (default) | The branch straightens alongside the outer lane. Two arrows point ahead across a broken divider. | Two vehicles can run side by side. Each lane has its own downstream route. |
| **Merge into lane** (explicit) | After a parallel stretch, an inward arrow and a closing outer edge show where the new lane ends. | The arriving driver yields until a gap opens. One lane continues past the taper. |

Keep the same choice when switching between Branch and Test traffic. A new connection starts with Continue beside. If space runs out, highlight the obstacle and offer to move the split or choose a legal merge. Never change the choice automatically. Overlay length, cost delta and movement direction alongside the new lane. Include a named explanation such as **Needs 9 m more before the driveway** generated from the real failure interval.

## 3. How one edit reaches the map

**One proposal.** R owns a plain-data road draft with source revisions, stable references, intended curves, lane intervals, junction controls, affected footprints, validation issues and itemized costs. Give draft-only objects local identities without advancing live IDs. Include the original host and distance along it for each handle. C coordinates draft history and the district transaction. I passes viewport input. H renders public snapshots and sends intents. T, Z, B, P and V return read-only derived results via approved seams. Copy for worker jobs and drop results for obsolete revisions.

**Curve fit.** Use a continuous tangent through ordinary chain points. A drag or through-point fixes the curve, with optional advanced tangent grips. Split at an inflection or a new through-point. Increase tessellation only where the outer edge needs it. Start with max 5 cm plan deviation and a matching collision envelope. Sample by metres for elevation, curb offsets, paint, frontage and split distances. Reject cusps, backwards tangents, self-overlap, inside-edge reversal and zero spans. Keep the last editable grip on failure.

**Station example.** On a 120 m one-way street with room, add one lane from 20 to 96 m. A 17 m entry, 42 m full lane and 17 m end fill exactly 76 m. Preserve the original outside edge on the untouched side. Keep the host continuous and split only at necessary stations. Choose Branch at 62 m. Keep the entry from 20–37 m and the full parallel strip from 37–62 m. Replace only the portion after 62 m. Start the outgoing curve at the exact offset point and tangent there. On a bend, follow the host at a fixed lateral offset through 62 m. Reject a radius that would pull the curve upstream. Transfer frontage references and retain unrelated turns. Test both arrivals on a road with one same-direction outer lane. Use the example dimensions as a fixture. Actual taper length follows road width, speed, curvature and clear space.

**Arrival geometry.** Measure across the receiving road, perpendicular to travel. For Continue beside, place the branch center outward from the existing lane center by half the sum of their widths. Two 3.4 m lanes have centers 3.4 m apart. Preserve the existing lane ID and center, give the branch its own ID and continue both downstream. Check the full swept area and available frontage. For Merge into lane, first align beside the target, then narrow the added width to zero over a validated length. Only the merge movement crosses into the receiving lane, within the taper on a legal gap. Preserve the target ID past the tip. Store split station, side, arrival choice, target and taper limits with the edit for replay, undo and reload.

**Two kinds of join.** Keep the ordinary 45° minimum join and existing minimum lengths, protections and bridge checks. A shallow fork is a dedicated diverge/merge movement through a shared throat to separated directed ports. The two ribbons share exactly one painted surface until they separate. Validate gap, radius, tangent and speed before creating the ports. No coincident ordinary edges, zero-length nodes or global angle relaxation. A one-way exit needs an explicit directed representation. Existing street profiles clamp forward and backward counts to at least one. Preserve old types and saves. Never accidentally add a reverse edge.

**All affected owners.** Recheck widths across the full interval against public sidewalk space, parking, vehicle envelope, trees, utility access, driveways, buildings, crossings, map bounds, bridge clearance, protected/community edges and entry roads. Split and merge produce an old-to-new interval mapping. Carry forward lane identity and rebind each eligible consumer once. If any required access would fail, show the affected object, explain why and offer a shorter or opposite-side alternative. Keep an occupied or protected asset intact until a supported decision is made.

**Apply and load.** Validate fresh revisions and funds, stage all changes on copies, then use one owning EditorCommand and the current linked-edit mechanism. Require all-or-nothing apply/undo/redo including dependent edits, IDs, balance, parking and stored priority. Suppress intermediate network events. Publish one coherent change per successful direction. Discarded or stale plans leave no live trace. Save authored data in the existing Resource providers. Rebuild caches, geometry and decorative traffic. Use explicit compatible defaults and migration fixtures for old roads. Preserve unrelated saved keys. On load clear stale previews. Never save a test run over the district.

## 4. Make congestion a game

**Test traffic** runs against a read-only candidate network with a fixed seed and an explicit origin/destination schedule. Workshop and challenges supply demand. An existing district can use its current trips or a clearly labelled sample peak if no reliable demand exists. Never silently substitute fabricated district results. The live clock, funds, service loads, achievements and saved city stay untouched. A completed challenge result becomes official only for the matching applied revision.

Keep the existing aggregate mobility model for ordinary district speeds. Extend it with a deterministic, finite-storage movement model for the test. Track ordered arrivals, per-movement service opportunities, link travel time, downstream space, turn restrictions, merges, signal phases and blocked exits. Use the existing traffic cadence and fixed step order. Conservatively carry unserved demand, including vehicles waiting to enter. Prevent a short exit from accepting a vehicle with no free space. Charge an explicit time or capacity cost for weaving. A blocked lane must be diagnosable. Cancellation or rerouting cannot erase demand.

In test mode, visible vehicles or queue tokens come from the measured state. Hide the independent cosmetic circuits there. A selected queue shows the upstream approach, destination, governing movement, elapsed delay and limiting downstream segment. Mark forbidden turns, saturation and spillback with different symbols and words. A visible truck must clear only when its movement can clear. A given demand seed, graph and timing plan must yield the same results across draw rates, playback speeds and repeat tests.

**Branch regression.** Replay identical demand against both arrivals. Compare the edit and test views at the split, end of the bend, parallel run and downstream cross-section. In Continue beside, show two vehicles abreast with independent queues and no forced yield. In Merge into lane, block the receiving lane, observe the branch queue, then open a gap. Follow one vehicle through the taper and verify one successor, no overlaps, lost trips or duplicate counts. Preserve the same approach in both runs.

### Measurement contract

- Start empty. For the initial fixtures inject traffic for 300 simulated seconds and allow 120 more to drain. Every released trip belongs to a named route pair. Use identical release ticks, vehicle classes, tie breaking, endpoints and measurement horizon for the starting network and each attempt.
- Report completed trips / total scheduled, disconnected pairs, peak queue by movement, and **mean excess seconds per scheduled trip**. For each trip subtract its fixed original free-flow reference from elapsed time and floor at zero. For an unfinished trip use elapsed time through the horizon plus a fixed 120 s penalty. Include origin queues. Missing or disconnected trips block success regardless of score. Keep raw totals and per-route results for audit.
- Validate conservation at each tick. Scheduled through now equals waiting to enter + queued + traveling + completed + explicitly unreachable. Categories are exclusive. Invalid demand, missing simulator, zero required routes, zero reference delay or an obsolete draft yield **No valid comparison**. Rerun after every scoring edit. Editing during playback cancels the job.
- Show **Before / Draft / Best** using measured values and cost in cents. Pick a result row to frame the cause. Offer Retry, Edit again, Apply and Restore best. Compare only identical challenge versions and demand. Preserve a resumable draft and best plan as isolated, versioned data if the player chooses to save. Never write a second city format.

### Three playable briefs

These figures are starting balance targets. Use the actual cost functions and audited fixtures to tune them. Set the budget in integer cents at approximately 115% of the more expensive of two demonstrated winning strategies. Commit the actual budget, demand schedule, seed, objective rows and winning traces with each challenge. Ensure the starting state loses and an unrelated cheap edit loses. Do not require a particular prescribed construction to win.

| Challenge | Initial layout and pressure | Win test and possible solutions |
|---|---|---|
| **Market Street turn** | A four-way near a market. One direction has a heavy left turn, parallel parking and a protected pedestrian crossing. The queue blocks through traffic. | Cut mean excess time by ≥25%, finish ≥95% of trips and keep the crossing and required accessible bays. Try a short turn pocket or change phasing and lane assignments inside the existing footprint. |
| **Mill gate** | Trucks leave a tight industrial T and block a downstream merge. The main road is busy, with space for a curved bypass on one bank. | Halve the worst peak queue across the scored network, finish ≥95%, maintain every freight and local route, stay within budget and avoid shifting the delay to residents. Cap the residential mean at its baseline +5 s. Try a branch/rejoin or redistribute priority and give trucks a separated turn. |
| **Two schools, one hill** | Staggered junctions on a slope serve two schools. A short link spills back during the morning pulse. The riverbank and school paths are protected. | Cut network mean excess time by ≥20%, finish ≥95%, keep both walking paths and each school pair served, and prevent spillback into the upstream crossing during the last minute of demand. Try a compact roundabout and a curved approach, or coordinate signals and reassign lanes. |

Workshop has no failure screen. Challenges have a clear opening camera position, a playable baseline, an optional one-step hint, a budget, route list, visible success conditions and instant retry. A passing result can be improved. Let the player continue in free build without overwriting the challenge record. The existing district scenarios remain individually addressable.

## 5. Acceptance beyond the unit suite

| Exercise | Pass condition |
|---|---|
| First use | With the keyboard untouched, draw a straight in one drag and a bend with one additional grip drag. Find Add lane from a selected road without opening settings. Return from review in one action. Test a separate keyboard path. |
| Discovery study | When first-time players are available, measure time to find the bend and plus with no coaching. Aim for four of five to widen a lane within 15 seconds of selecting a road. Record actual attempts separately. Automated input is not evidence of human discovery. |
| Geometry | Pin both travel directions and horizontal/vertical world axes. Compare the accepted curve to its ghost within 5 cm. Repeat the 120 m example mirrored, shortened, across a split, near a driveway, over a bridge and beside a protected edge. |
| Transaction | Interrupt every stage by Escape, loss of focus, modal, stale terrain, changing funds or missing service. Inject a failed final participant. Compare graph, dependent state, event count, balance and history before, after, undo, redo and reload. |
| Challenge | Each baseline fails, two distinct strategies pass per challenge. Disconnect the worst origin, hide cars, remove a signal, set zero demand, edit after a winning run and vary playback speed. Reject false wins. Replay the winning plans on a clean load. |
| Presentation | Inspect at 1280 × 720 and 1920 × 1080, at larger UI scale, without relying on color, across map and oblique views. Keep cursor, amount, warning and selected intersection unobscured. Capture short evidence of the lane staying attached, splitting and merging. |
| Scale | Measure a single 60 m segment, one junction and a 400-segment district. Use skills/03 advisory targets of 4 ms, 2 ms and 250 ms respectively. Report median and p95 preview times, worst edit, memory, draw calls and traffic ticks at normal and fast play. Aim for the next rendered frame for a local preview at 60 Hz. Profile regressions and retest on the same hardware. |

### Release closure status on main

Release checks at code commit `5ce406a`; full results and evidence paths are in [RELEASE.md](../../agent-runs/road-building/RELEASE.md).

| Exercise | Status at release closure |
|---|---|
| First use | Automated pointer and keyboard replay done at 1280x720 and 1920x1080; title and Road Workshop entry by pointer done. Discovery study with first-time players NOT RUN (only Jared can do it). |
| Geometry | Curve, lane, junction and transaction tests pass in the full suite. Full surface overlay review remains a visual gap; the RB9 board uses a flat backdrop so modal contrast on the real HUD theme is open. |
| Transaction | Suite tests pass; live windowed full-world save/load while 66 people walk passed, including a street built by pointer before the save. |
| Challenge | Suite and RB9 board tests pass; fresh windowed RB9 board run in a clean tree exited 0 with no failures. |
| Presentation | 1280x720 and 1920x1080, 150 % UI scale and reduced motion checked with captures; the 150 % Road Workshop brief at 1280x720 shows a goal-complete toast over a corner of Start (Start stays clickable). Real user testing NOT RUN. |
| Scale | 400 segments: 3202 draw calls, 1.63M primitives, 339.2 MB static, 2.81 ms p50 frame, LaneGraph rebuild median 4.76 ms, TrafficSim step median 1.727 ms. 24-house town: 1578 draw calls, 2.30M primitives, 329.3 MB static, 3.69 ms p50 at 1x. Full numbers in RELEASE.md. |
