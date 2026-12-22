# Blockscape Build mode implementation plan

**12 waves · 55 copy-ready prompts · 4–5 agent instances per wave**

Start with [BM0.1, the baseline integrator](prompts/BM0.1.prompt.txt). Each assignment below opens a complete plain-text prompt. Paste the whole file into one agent session in the Blockscape checkout. These are implementation instructions for future waves. No task is recorded as completed here.

**Build stays inside Blockscape.** A player can spend an evening shaping a garden cottage, then resume the district and see residents use it. The district owns lots, time, costs, routing and saves. Keep the existing design library and title shortcut compatible with that workflow. Do not create a separate game, project format, world or progression system.

**First gesture.** Drag one box on an eligible lot. Before release, the player sees an attractive building with a foundation, entrance, windows, roof, trim and coordinated materials. Pull a wall to extend it, change one finish and lock a favourite window. The rest of the building adapts around those choices.

## Launch order

| Wave | Agents | Open first and resume for integration | Milestone |
|---|---:|---|---|
| [0 · Architecture and baseline](#wave-0-architecture) | 4 | [BM0.1](prompts/BM0.1.prompt.txt) | Baseline |
| [1 · Controls, camera and safe edits](#wave-1-controls) | 4 | [BM1.1](prompts/BM1.1.prompt.txt) | M1 |
| [2 · Beautiful buildings from one cube](#wave-2-styling) | 4 | [BM2.1](prompts/BM2.1.prompt.txt) | M1 |
| [3 · Direct manipulation and modular construction](#wave-3-manipulation) | 5 | [BM3.5](prompts/BM3.5.prompt.txt) | M1 |
| [4 · Living ground and vegetation](#wave-4-vegetation) | 5 | [BM4.5](prompts/BM4.5.prompt.txt) | M2 |
| [5 · Paths and terrain profiles](#wave-5-paths) | 5 | [BM5.5](prompts/BM5.5.prompt.txt) | M2 |
| [6 · Intelligent architectural relationships](#wave-6-relationships) | 5 | [BM6.5](prompts/BM6.5.prompt.txt) | M3 |
| [7 · Decks, porches and balconies](#wave-7-platforms) | 4 | [BM7.4](prompts/BM7.4.prompt.txt) | M3 |
| [8 · Gardens, trellises and climbing plants](#wave-8-climbers) | 5 | [BM8.5](prompts/BM8.5.prompt.txt) | M3 |
| [9 · Materials and personal details](#wave-9-decoration) | 4 | [BM9.4](prompts/BM9.4.prompt.txt) | M4 |
| [10 · Animation, sound and presentation](#wave-10-presentation) | 5 | [BM10.5](prompts/BM10.5.prompt.txt) | M4 |
| [11 · Performance and integrated release](#wave-11-release) | 5 | [BM11.1](prompts/BM11.1.prompt.txt) | M5 |

**M1** delivers styled, editable architecture. **M2** adds living landscapes and physical paths. **M3** connects buildings, gardens and outdoor structures. **M4** adds personal details and presentation. **M5** verifies the combined district.

### How to run a wave

1. Start the linked **C** prompt in the launch table. Its task number may be last in the wave. C checks the accepted baseline, verifies the prior gate and publishes the file grants and agreed interfaces. Use a clean implementation checkout. Preserve other work in its existing checkout.
2. Start each remaining row once, using its linked prompt. Respect the producer order in the wave notes. Independent work can overlap. Test against fixtures while a provider is in progress, then retest with the actual provider.
3. Keep the same **C** instance for the final review. It is included in the count. Resume it after sibling reports arrive. Return failed checks to the same owner. Never start a sixth worker or run consecutive waves together.
4. Keep each task's report, evidence and final PASS or FAIL marker under `agent-runs/build-mode/wave-N/`, using the exact names in its prompt. A lane PASS covers its assigned implementation and headless checks. C signs off on the combined behavior in the windowed game. Wave 0 records the baseline and risks without feature edits.
5. Follow [the wave protocol](../../skills/10-agent-lanes-and-handoffs.md). The integrator handles the authorized commit and tags, using distinct names such as `build-mode-wave-0-start` and `build-mode-wave-0-end`. Never include unrelated changes.

### Shared acceptance rules

- Use [AGENTS.md](../../AGENTS.md) for local-first routing. Read the [frozen architecture](../../skills/01-architecture-contracts.md), [engine conventions](../../skills/00-engine-and-cli.md) and [verification requirements](../../skills/08-testing-and-verification.md). Keep one writer per path. A requested feature does not grant ownership of another lane's files.
- Treat proposed interfaces as proposals until accepted. The integrator records requests serially in [CONTRACT-REQUESTS.md](../CONTRACT-REQUESTS.md) using the next free ID. Include consumers, fallback and compatibility tests. Only the owning lane implements its facade. For uncovered files, including scene-level wiring, resolve ownership before scheduling the change.
- Use one local undo step per gesture, one district transaction per Apply or committed world stroke, and an exact refund on undo. Unapplied edits must leave funds, buildings, paths, clock and occupancy unchanged. Refused actions leave no partial results.
- Keep automatic details stable by seed and source ID. Preserve custom values when the surroundings change. Explain an impossible attachment before applying an edit. Store authored state in existing Resource-backed saves with compatible defaults. Regenerate meshes, foliage batches and wind from that state.
- Follow the [Building Creator](../building-creator/README.md) and [Community Planner](../community-planner/README.md) handoffs where applicable. The live Block Builder, detailed Studio and library must agree on saved designs.

## Player experience

**Toolbar** — Select · Structure · Roof · Exterior · Paths · Garden · Finish. Keep Templates, Save, Undo and Redo accessible. Reveal measurements, handles and material slots for the current selection. Show cost and refusal reasons where the player is working.

| Interaction | Expected result |
|---|---|
| Drag a wall, corner, roof or ridge | Resize depth, footprint, storeys or pitch, with a live model and measurements |
| Drag a move handle or Ctrl-drag a section | Move or duplicate without changing unrelated sections |
| Hover near an alignment, hold Shift | Show a subtle guide, then temporarily release snapping |
| Middle drag, right drag, wheel | Orbit, pan and zoom around the chosen pivot |
| WASD, Q/E, F, Home | Move, rotate, frame selection and frame working area |
| Esc, Ctrl+Z, Ctrl+Shift+Z | Cancel the current gesture, undo or redo in the active editor |
| Click a generated detail | Expose customization, locking, detaching or suppression where valid |

These are intended defaults. Resolve conflicts against [the input contract](../../skills/11-tools-and-input.md) before rebinding. Preserve text fields, planner shortcuts and accessible mouse alternatives.

### Surface targets

Measure these proposed starting offsets relative to the original local ground, including slopes. Tune them using the windowed evidence from Wave 5.

| Surface | Offset | Edge and interaction |
|---|---:|---|
| Dirt | −3 to −6 cm | Real shallow dip, worn centre, feathered grass and exposed soil |
| Gravel | 0 to +2 cm | Dense centre, increasingly scattered loose stones, no solid outline |
| Brick | +3 to +5 cm | Distinct pavers, joints and raised edge |
| Concrete | +4 to +8 cm | Visible slab thickness and gentle transitions at crossings |
| Flagstone | +2 to +5 cm | Individually shaped stones with irregular joints |
| Timber boardwalk | +10 to +35 cm | Boards, visible supports and connected landings |
| Stepping stones | +2 to +4 cm | Separate stones with vegetation in the gaps |

Grass blades, tufts, clover, weeds, wildflowers and tree canopies should read at different distances. Anchor roots and trunks, vary the response of branches and tips and let gusts travel across the site while the simulation is paused. Keep the vegetation pattern stable during undo and reload.

## Reference interactions

[Miniopolis developer overview](https://www.radiangames.com/pkrg/miniopolis/index.html) informs rapid extrusion, subtraction and moving between a single facade and a whole street. The links below locate relevant demonstrations in [Trashie's Tiny Glade guide](https://www.youtube.com/watch?v=3XM4XyzTAf8). Each row describes a proposed Blockscape adaptation.

| Guide moments | Adopt in Blockscape | Waves |
|---|---|---|
| [History](https://www.youtube.com/watch?v=3XM4XyzTAf8&t=99s) · [pivot](https://www.youtube.com/watch?v=3XM4XyzTAf8&t=186s) | Held undo/redo and configurable camera pivots | 1 |
| [Height](https://www.youtube.com/watch?v=3XM4XyzTAf8&t=643s) · [roof](https://www.youtube.com/watch?v=3XM4XyzTAf8&t=709s) · [snapping](https://www.youtube.com/watch?v=3XM4XyzTAf8&t=776s) · [joining](https://www.youtube.com/watch?v=3XM4XyzTAf8&t=850s) | Visible handles, temporary snap release and clean volume joins | 2–3 |
| [Paths](https://www.youtube.com/watch?v=3XM4XyzTAf8&t=292s) · [trees](https://www.youtube.com/watch?v=3XM4XyzTAf8&t=325s) · [planting](https://www.youtube.com/watch?v=3XM4XyzTAf8&t=386s) · [path edges](https://www.youtube.com/watch?v=3XM4XyzTAf8&t=411s) | Variable-width strokes, natural variation and layered planting that respects paths | 4–5, 8 |
| [Entrances](https://www.youtube.com/watch?v=3XM4XyzTAf8&t=1023s) · [gates](https://www.youtube.com/watch?v=3XM4XyzTAf8&t=1161s) · [erasers](https://www.youtube.com/watch?v=3XM4XyzTAf8&t=1280s) | Connect paths to doors and fences. Erase only the chosen category | 6 |
| [Joining windows](https://www.youtube.com/watch?v=3XM4XyzTAf8&t=1347s) · [doors](https://www.youtube.com/watch?v=3XM4XyzTAf8&t=1461s) | Combine openings and convert an accessible ground-level window into a door | 6 |
| [Supports](https://www.youtube.com/watch?v=3XM4XyzTAf8&t=658s) · [balconies](https://www.youtube.com/watch?v=3XM4XyzTAf8&t=1063s) · [finishes](https://www.youtube.com/watch?v=3XM4XyzTAf8&t=930s) | Dedicated platform tools, adaptive supports and independent colours | 7 |
| [Generated props](https://www.youtube.com/watch?v=3XM4XyzTAf8&t=1656s) · [detaching](https://www.youtube.com/watch?v=3XM4XyzTAf8&t=1696s) | Move and duplicate generated details or choose them directly | 9 |
| [Time of day](https://www.youtube.com/watch?v=3XM4XyzTAf8&t=246s) · [photography](https://www.youtube.com/watch?v=3XM4XyzTAf8&t=1949s) | Preview light and capture a clean image without changing city time | 10 |

## Wave 0 architecture

**Architecture and baseline** · 4 agents

Establish a reproducible starting point for district editing and resolve ownership before writing new features.

C publishes the accepted baseline. B, T and I return independent findings. C resolves the required interfaces before Wave 1.

| Assignment | Lane | What to verify |
|---|---|---|
| [BM0.1 · Baseline, contracts and integration](prompts/BM0.1.prompt.txt) | C · Core and integration | Record the initial parse, suite, architecture and contract exits, old-save round trip, district undo/refund and screenshot locations. |
| [BM0.2 · Editable building model audit](prompts/BM0.2.prompt.txt) | B · Building | Trace a cottage, a tower with a hand-edited window and an imported design through resize, undo and serialization. |
| [BM0.3 · Ground, cover and surface audit](prompts/BM0.3.prompt.txt) | T · Terrain | Give C a downhill cross-section with dirt, gravel and paving, a removal scenario and a vegetation cost baseline. |
| [BM0.4 · Gesture and camera ownership audit](prompts/BM0.4.prompt.txt) | I · Interaction | Trace one drag released over the HUD and one cancelled on focus loss. |

**Windowed gate.** Open an existing district, edit a template and a standing house, cancel, apply, undo and reload. Record the district, treasury, frame times and any existing defects.

## Wave 1 controls

**Controls, camera and safe edits** · 4 agents

Make navigation predictable and unfinished work recoverable.

C confirms input and recovery decisions. I and B agree on the gesture table before binding input. H consumes the published state.

| Assignment | Lane | What to verify |
|---|---|---|
| [BM1.1 · Draft lifecycle and command boundaries](prompts/BM1.1.prompt.txt) | C · Core and integration | Exercise failed save, stale lot, two districts with similarly named drafts, unknown optional fields and rejected Apply. |
| [BM1.2 · Builder history and recoverable drafts](prompts/BM1.2.prompt.txt) | B · Building | Edit a standing building and a new design. |
| [BM1.3 · District camera and pointer capture](prompts/BM1.3.prompt.txt) | I · Interaction | Check pointer anchoring at three zoom levels, UI scaling, click versus drag and a release above a toolbar. |
| [BM1.4 · Contextual toolbar and feedback](prompts/BM1.4.prompt.txt) | H · HUD | Test an empty selection, an invalid drag, a recovered draft and a focused name field. |

**Windowed gate.** Edit a lot, drag across the HUD, orbit, undo, redo, cancel a second gesture, leave Build and return. Restore the draft after restarting. Verify one Apply, one charge and one undo.

## Wave 2 styling

**Beautiful buildings from one cube** · 4 agents

Make the first footprint attractive and keep every generated choice editable.

C settles seed and version rules. A publishes style and material IDs. B publishes the style snapshot and actions to H.

| Assignment | Lane | What to verify |
|---|---|---|
| [BM2.1 · Stable generation and old saves](prompts/BM2.1.prompt.txt) | C · Core and integration | Compare identical seeded fixtures across fresh sessions, repeated saves and reordered queries. |
| [BM2.2 · Automatic styling and architectural defaults](prompts/BM2.2.prompt.txt) | B · Building | Test each family on a minimum footprint, normal house and tall volume. |
| [BM2.3 · Ten architectural material families](prompts/BM2.3.prompt.txt) | A · Assets | Check all resources load, every referenced ID resolves and each family remains distinct on a neutral cube in sun and shade. |
| [BM2.4 · Style selection and customization](prompts/BM2.4.prompt.txt) | H · HUD | Use a fixture with mixed automatic and locked details. |

**Windowed gate.** Draw small, medium and tall boxes in every available style. Inspect roofs, windows, entrances and foundations, then customize, resize, save, reload and compare.

## Wave 3 manipulation

**Direct manipulation and modular construction** · 5 agents

Shape architecture in place and compose several structures on an eligible lot.

C and Z publish ownership and fit rules. B and I split builder and district input. H binds the accepted manipulation state.

| Assignment | Lane | What to verify |
|---|---|---|
| [BM3.1 · Wall, roof and volume manipulation](prompts/BM3.1.prompt.txt) | B · Building | Cut a recess and a courtyard, stack a tower, join a wing and place a detached garage. |
| [BM3.2 · Targeting, snapping and repeat placement](prompts/BM3.2.prompt.txt) | I · Interaction | Test zoomed-out and close targets, overlapping surfaces, a hidden rear handle, two adjacent alignments and a deliberate gap. |
| [BM3.3 · Manipulation controls and measurements](prompts/BM3.3.prompt.txt) | H · HUD | Verify signed dimensions and projected costs reflect the preview. |
| [BM3.4 · Primary and accessory lot policy](prompts/BM3.4.prompt.txt) | Z · Zoning | Test detached garage, overlapping shed, valid courtyard, lot crossing, independently occupied unit and removal of the primary. |
| [BM3.5 · Property ownership and transaction integration](prompts/BM3.5.prompt.txt) | C · Core and integration | Force a failure after a valid component in a grouped operation. |

**Windowed gate.** Build a house, wing, detached garage, recessed entry and rooftop setback. Adjust each, inspect lot fit, apply, undo and reload.

## Wave 4 vegetation

**Living ground and vegetation** · 5 agents

Make lawns, meadows and trees feel alive from eye level to district scale.

C and A agree on wind parameters and mesh weights. T owns ground cover and masks. B consumes them in the builder. H exposes quality settings.

| Assignment | Lane | What to verify |
|---|---|---|
| [BM4.1 · Ground cover and vegetation batches](prompts/BM4.1.prompt.txt) | T · Terrain | Compare two seeds, identical regenerated tiles, a cross-tile brush and a slope beside water. |
| [BM4.2 · Botanical meshes and wind response](prompts/BM4.2.prompt.txt) | A · Assets | Load each mesh, verify origin, bounds and wind weights. |
| [BM4.3 · Ground cover around buildings](prompts/BM4.3.prompt.txt) | B · Building | Compare the same cottage before editing, during an extension drag, after cancel and after Apply. |
| [BM4.4 · Nature controls and reduced motion](prompts/BM4.4.prompt.txt) | H · HUD | Verify quality changes preserve saved placement and density, reduced motion damps foliage without pausing the game, and switching tools preserves appropriate brush values. |
| [BM4.5 · Shared wind and environmental settings](prompts/BM4.5.prompt.txt) | C · Core and integration | Pause simulation, observe the gust travelling across tile boundaries, switch views and resume. |

**Windowed gate.** Orbit a cottage at grass height, pull back to district view, pause the clock and watch a gust cross grass and trees. Place and undo an extension, checking the precise planting pattern returns.

## Wave 5 paths

**Paths and terrain profiles** · 5 agents

Give dirt, gravel and paving distinct geometry, edges and walking surfaces.

C coordinates the surface data. R publishes sampled ribbons and footprint revisions to T. A provides materials and H binds the R tool options.

| Assignment | Lane | What to verify |
|---|---|---|
| [BM5.1 · Editable pedestrian paths](prompts/BM5.1.prompt.txt) | R · Roads | Check acute turns, variable width, intersections, sloping ground, stairs and driveway crossings. |
| [BM5.2 · Reversible ground shaping and soft edges](prompts/BM5.2.prompt.txt) | T · Terrain | Measure elevations at centre, edge and outside, on flat and sloped sites. |
| [BM5.3 · Path materials and scatter](prompts/BM5.3.prompt.txt) | A · Assets | Inspect a straight stretch and bend in direct and grazing light. |
| [BM5.4 · Path palette and brush controls](prompts/BM5.4.prompt.txt) | H · HUD | Switch modes and verify consistent materials and units. |
| [BM5.5 · Path ownership and command integration](prompts/BM5.5.prompt.txt) | C · Core and integration | Replay a crossing, material replacement, refusal and deletion. |

**Windowed gate.** Draw all seven profiles on a lawn and slope. Cross them, widen them, switch materials, erase, undo and reload. Inspect cross-sections, connections to stairs and original ground restoration.

## Wave 6 relationships

**Intelligent architectural relationships** · 5 agents

Let paths, openings, walls and fences react to each other without overwriting authored details.

C defines source IDs and rollback. R and I publish path and boundary geometry. B resolves attachments and H presents the resulting actions.

| Assignment | Lane | What to verify |
|---|---|---|
| [BM6.1 · Adaptive openings and structural details](prompts/BM6.1.prompt.txt) | B · Building | Test threshold widths in both directions, a moved path, source removal, repeated evaluation, mismatched windows and an upper floor without access. |
| [BM6.2 · Path contacts and access data](prompts/BM6.2.prompt.txt) | R · Roads | Check a near miss, tangent, crossing, path ending at a door, two paths approaching one fence and a disconnected public route. |
| [BM6.3 · Fences, walls and selective erasing](prompts/BM6.3.prompt.txt) | I · Interaction | Cross a curved fence twice, move one path and erase a single fence span. |
| [BM6.4 · Preview automatic changes and overrides](prompts/BM6.4.prompt.txt) | H · HUD | Simulate auto, custom, locked and missing-source selections. |
| [BM6.5 · Atomic relationship edits](prompts/BM6.5.prompt.txt) | C · Core and integration | Force a late gate failure after the path and door have staged changes. |

**Windowed gate.** Run a path through a fence to a house. Widen it, lock the entrance, move the path and undo. Combine three windows and lower them to an accessible floor.

## Wave 7 platforms

**Decks, porches and balconies** · 4 agents

Construct finished outdoor structures directly on buildings or ground.

A publishes material slots. B extends the existing details catalog and exposes editable properties to H. C verifies ownership and access.

| Assignment | Lane | What to verify |
|---|---|---|
| [BM7.1 · Editable exterior platforms](prompts/BM7.1.prompt.txt) | B · Building | Check freestanding and wall-hosted examples, an uneven slope, an inside corner, missing support, blocked access and host deletion. |
| [BM7.2 · Outdoor finishes and component kits](prompts/BM7.2.prompt.txt) | A · Assets | Load each finish on an appropriate component. |
| [BM7.3 · Exterior tools and component colours](prompts/BM7.3.prompt.txt) | H · HUD | Build a timber porch with painted posts and metal rails, then a concrete balcony with glass infill. |
| [BM7.4 · Attachment identity, pricing and access](prompts/BM7.4.prompt.txt) | C · Core and integration | Compare before/after charges and undo for moving a porch on a slope. |

**Windowed gate.** Create a wraparound porch, elevated deck, stairs and upper balcony on a slope. Change their materials separately. Resize the house, move an opening, undo and reload.

## Wave 8 climbers

**Gardens, trellises and climbing plants** · 5 agents

Grow editable plants from a root along supports, with natural movement and openings kept clear.

C and B publish host geometry and exclusions. A supplies species assets and T resolves growth. H binds controls through published actions.

| Assignment | Lane | What to verify |
|---|---|---|
| [BM8.1 · Trellises and attachment surfaces](prompts/BM8.1.prompt.txt) | B · Building | Attach to a porch and to open ground. |
| [BM8.2 · Climbing growth and garden brushes](prompts/BM8.2.prompt.txt) | T · Terrain | Check growth remains attached after an anchor transform, avoids an opening, retains pruned areas and reproduces from the same seed. |
| [BM8.3 · Climbing species and lattice materials](prompts/BM8.3.prompt.txt) | A · Assets | Inspect sparse and mature examples of every species on both lattice and masonry. |
| [BM8.4 · Gardening, growth and pruning controls](prompts/BM8.4.prompt.txt) | H · HUD | Place a rose, preview maximum growth, change bloom colour, prune and restore. |
| [BM8.5 · Host references and plant persistence](prompts/BM8.5.prompt.txt) | C · Core and integration | Load plant and host providers in both orders, then move a host and undo its deletion. |

**Windowed gate.** Add a flowering vine to a porch trellis and ivy to a wall. Extend the porch, move a window, prune growth, resize the lattice and undo. Inspect the result after reload.

## Wave 9 decoration

**Materials and personal details** · 4 agents

Let players keep, change or detach the small details generated for them.

C confirms override semantics. A supplies compatible item families. B exposes placement and finish actions for H.

| Assignment | Lane | What to verify |
|---|---|---|
| [BM9.1 · Generated, locked and detached details](prompts/BM9.1.prompt.txt) | B · Building | Shuffle twice after detaching a planter, duplicating a chair, suppressing an automatic light and locking a window box. |
| [BM9.2 · Contextual decoration collections](prompts/BM9.2.prompt.txt) | A · Assets | Verify each collection has a valid small and large facade arrangement. |
| [BM9.3 · Finish picker and decoration browser](prompts/BM9.3.prompt.txt) | H · HUD | Sample a finish, save a palette, apply to matching surfaces and undo. |
| [BM9.4 · Variation and override round trips](prompts/BM9.4.prompt.txt) | C · Core and integration | Compare canonical state across repeated loads, a different provider order, a saved variant and a missing optional asset. |

**Windowed gate.** Generate a furnished cottage, detach a planter, duplicate a chair, repaint siding and shuffle. Resize and reload. Verify the personal touches remain.

## Wave 10 presentation

**Animation, sound and presentation** · 5 agents

Give every gesture a distinct response while keeping pointer input immediate and simulation state untouched.

C publishes preview restoration rules. A provides audio IDs. B and T implement feedback in their domains. H exposes view and accessibility actions.

| Assignment | Lane | What to verify |
|---|---|---|
| [BM10.1 · Construction motion and responsive previews](prompts/BM10.1.prompt.txt) | B · Building | Perform rapid alternating raise, paint, undo, redo and close actions. |
| [BM10.2 · Ambient landscape and environmental feedback](prompts/BM10.2.prompt.txt) | T · Terrain | Watch the same breeze cross tile boundaries and a wall vine while paused. |
| [BM10.3 · Material sound library](prompts/BM10.3.prompt.txt) | A · Assets | Audition slow clicks, long drags and rapid alternation with music off. |
| [BM10.4 · View panel and photography](prompts/BM10.4.prompt.txt) | H · HUD | Use the smallest screen to hide and restore the interface, take a screenshot and return to the same selected part. |
| [BM10.5 · Presentation isolation and restoration](prompts/BM10.5.prompt.txt) | C · Core and integration | Compare clock ticks, schedules, funds and authored save state across repeated previews while paused. |

**Windowed gate.** Build, paint, plant and draw a path. Preview sunset and night, frame the property, hide the HUD and capture an image. Exit and check time, lighting, camera and economy.

## Wave 11 release

**Performance and integrated release** · 5 agents

Prove that the finished tools work in running districts at realistic scale.

C fixes the comparison setup. B, T, Z and V profile or verify their own lanes. C retests combined changes and routes regressions back to owners.

| Assignment | Lane | What to verify |
|---|---|---|
| [BM11.1 · Release verification and regression review](prompts/BM11.1.prompt.txt) | C · Core and integration | Review the 54 preceding reports against the accepted revisions and produce the 55th report. |
| [BM11.2 · Profile and optimize large-building edits](prompts/BM11.2.prompt.txt) | B · Building | Compare a cottage, repeated balconies, tall mixed roofs and a dense editing session against Wave 0. |
| [BM11.3 · Vegetation and surface performance](prompts/BM11.3.prompt.txt) | T · Terrain | Measure a meadow, a landscaped neighbourhood and a distant district. |
| [BM11.4 · Growth, ownership and district compatibility](prompts/BM11.4.prompt.txt) | Z · Zoning | Build, relocate and remove a primary with accessories. |
| [BM11.5 · Pedestrian routes and usable entrances](prompts/BM11.5.prompt.txt) | V · Mobility | Compare reachable and blocked destinations before and after moving a gate, deleting a path and restoring it. |

**Windowed gate.** Execute scenarios A–E and the performance matrix in the index on the same setup as Wave 0. Review visual evidence and compare results, including regressions, before release.

## Verification and release

Every wave uses Git Bash from the repository root. Run the exact lane filter printed in each prompt in addition to the following combined gate.

```bash
bash scripts/check.sh
bash scripts/test.sh
bash scripts/test.sh architecture
"$(bash scripts/godot.sh)" --path . -- --dev
```

Require zero exit codes for automated gates. Confirm the lane filter actually ran its test. In the windowed game inspect the starting view, live preview, result, undo, redo and reload where applicable. Capture close-up and district views. Review HUD at 1280×720, 1920×1080 and a higher-resolution desktop size. Record missing observations as unverified.

### Release scenarios

| ID | Exercise | Pass condition |
|---|---|---|
| A · Single cube | Give a new player an eligible lot. Ask them to enter Build, draw a house, add a storey, change roof and colour and undo. | Aim for 30 seconds. The first box looks finished. Record any hints needed and accidental edits. |
| B · Garden cottage | Add a garage or shed, covered porch, dirt path, gravel drive, paving, automatic gate, flowering trellis, wall ivy and a windy lawn. | The ground profile reads in side view. Openings stay clear, supports meet grade and planting returns after removal and undo. |
| C · Apartment | Build six storeys with a recessed entry, repeating balconies, glass rails, roof terrace and paved access. | Resizing retains attachments and finishes. Access and property limits remain valid. |
| D · Shopping street | Join several storefronts with awnings, café furniture, trees and pedestrian connections. Resume the simulation. | Independent designs, lot identities and functioning pedestrian entrances survive reload. |
| E · History and recovery | Perform 100 reversible operations within one history, undo to baseline, redo, apply, save, reload and edit again. Repeat mode switches. | Compare canonical authored state, IDs, costs, vegetation and occupancy. Test the district stack separately at its 100-entry limit. Do not expect undo history to persist after load. |

### Performance matrix

Use the same hardware, build configuration, quality preset, resolution, camera paths and warm-up in Waves 0 and 11. For each scene report frame time and input-to-visible-preview latency at p50 and p95, peak memory and a visual observation. Record unavailable baseline fixtures honestly.

1. Detailed cottage in dense grass.
2. Suburban lot with garage, porch, deck, paths and planting.
3. Street of 20 customized buildings.
4. Heavily landscaped neighbourhood.
5. Apartment building with repeated balconies.
6. Hundreds of buildings at district scale.
7. Continuous resize, undo and redo on a complex property.

Target 60 FPS during ordinary construction, pointer feedback in one or two rendered frames, ordinary preview updates under 50 ms and interruptible finishing motion of 100–200 ms. Separate measurements from goals. Reject lost edits, erroneous charges, unrecoverable drafts, broken legacy templates and unintended simulation changes.

[Return to launch order](#launch-order)
