**26 copy-ready prompts in seven waves.** Every prompt contains the Freebuff brief, dependencies, file ownership, acceptance checks, and reporting instructions. The first playable wave establishes direct manipulation. The first complete creator release includes tall and complex buildings and all seven catalog tabs.

## Run the waves

1. Read [DESIGN.md](DESIGN.md) once. It records the player decisions, implementation seams, and four release scenarios. It applies the attached *Exterior Building Creator & Architectural System Specification* as design input alongside the current repository and your answers.
2. Start from the accepted Wave 6 baseline in a clean checkout, as required by the repo wave protocol. If Wave 6 changes are still in progress, integrate them through their own gate before launching this pack. Keep unrelated local work in its existing checkout.
3. Before a wave, review the path grants below and the previous wave reports. The integrator applies the repository's one-owner-per-path rule to the Building sublanes. The grants include each prompt's named tests and report. Resolve any grant or frozen-contract conflicts before launching a dependent prompt. In particular, consider the HUD ServiceLocator key after Wave 1, the lot-policy/parcel transaction seam after Wave 4, and curb and growth facade requests before integration.
4. From the repo checkout, paste one complete `.prompt.txt` into each Freebuff task. Start the tasks in the wave together. Each uses the local-first routing in `AGENTS.md`. Prompts with independent or already published interfaces can run together. Leave unused slots free in smaller waves.
5. The integration owner reads each report and completion marker. Apply proposed contract changes serially via `docs/CONTRACT-REQUESTS.md` using the next free CR IDs. Keep that file single-writer. If an approved shared interface is needed earlier, perform the serial handoff and re-run the gates before continuing.
6. Before launching the next wave, run `bash scripts/check.sh`, `bash scripts/test.sh`, and `bash scripts/test.sh architecture`, plus the wave's windowed check below. Launch Godot through `scripts/godot.sh`. Fix failures in their owning task, review the combined diff, and let the integrator commit and tag. Follow `skills/10-agent-lanes-and-handoffs.md` using distinct tag names such as `creator-wave-1-start` and `creator-wave-1-end`.

## Player decisions and defaults

- Players can combine resizable blocks and freestanding walls, half walls, and fences on a story. All categories remain available from the same Studio. The first creator release supports up to 20 stories and complex shells.
- A live lot is a draft until Apply. It shows a running total, then applies one change to the treasury and one city undo entry. Players can move buildings and parcel lines after placing them, and explicitly override rule warnings when the placement is physically valid.
- Facade variants share massing. Shared openings and custom openings are selectable for each variant. Colorways recolor named slots.
- The pack chooses a default of Shared openings, a 1 m visible / 0.5 m fine grid on the existing structural representation, and positive construction price differences plus new site work for revisions. Automatic growth runs from the district pool during simulation and preserves the player's treasury.

## Wave map

| Wave | Parallel tasks | Playable gate |
| --- | --- | --- |
| [1. Editor foundations](#wave-1) | 5 | Verify module contracts and smoke the existing Studio, including camera orbit and opening a stock shell. |
| [2. Playable structure](#wave-2) | 1 | At the real Studio entry, build with two blocks and a standalone wall, then resize, undo, save, reopen, and try a 20-story draft. |
| [3. Exterior tools](#wave-3) | 5 | Review representative tool fixtures for all five categories. Each module stays independent and ready for Studio integration. |
| [4. Unified Studio and templates](#wave-4) | 5 | Build the tower and its site in Studio. Switch catalog tabs throughout, save and reopen, and move or reshape an existing parcel through Lots. |
| [5. District systems and runtime](#wave-5) | 5 | Verify district command rollback, templates and rendering on the same sloped/complex fixtures. Check warning overrides separately from strict growth. |
| [6. Complete player workflows](#wave-6) | 4 | Run the Studio, lot and template journeys from the normal game UI. Check cancellation, quote changes, exact undo and strict pool requests. |
| [7. Release integration](#wave-7) | 1 | Run all four release scenarios in DESIGN.md after growth and runtime mounting. Save/reload the district and verify the exact look, quote, lot state and protected building. |

<a id="wave-1"></a>

## Wave 1 — Editor foundations

| Prompt | Owner | Requires |
| --- | --- | --- |
| [BC1.1 Exterior footprint compiler](prompts/BC1.1.prompt.txt) | B · shell geometry | — |
| [BC1.2 Draft state and undo/redo](prompts/BC1.2.prompt.txt) | B · draft history | — |
| [BC1.3 Camera and gesture routing](prompts/BC1.3.prompt.txt) | B · Studio camera | — |
| [BC1.4 Building Creator HUD shell](prompts/BC1.4.prompt.txt) | H | — |
| [BC1.5 Shared warning and fit evaluation](prompts/BC1.5.prompt.txt) | Z · lot policy | — |

<a id="wave-2"></a>

## Wave 2 — Playable structure

| Prompt | Owner | Requires |
| --- | --- | --- |
| [BC2.1 Drag, resize and build exterior stories](prompts/BC2.1.prompt.txt) | B · Studio integration | BC1.1–BC1.5 |

<a id="wave-3"></a>

## Wave 3 — Exterior tools

| Prompt | Owner | Requires |
| --- | --- | --- |
| [BC3.1 Roof pieces, handles and trim](prompts/BC3.1.prompt.txt) | B · roofs | BC2.1 |
| [BC3.2 Doors, windows and finish tools](prompts/BC3.2.prompt.txt) | B · facade | BC2.1 |
| [BC3.3 Porches, balconies and connections](prompts/BC3.3.prompt.txt) | B · exterior details | BC2.1 |
| [BC3.4 Garages, access and parking tools](prompts/BC3.4.prompt.txt) | B · hardscape | BC2.1 |
| [BC3.5 Curves, split levels and linked towers](prompts/BC3.5.prompt.txt) | B · complex massing | BC2.1 |

<a id="wave-4"></a>

## Wave 4 — Unified Studio and templates

| Prompt | Owner | Requires |
| --- | --- | --- |
| [BC4.1 Wire every exterior tool into Studio](prompts/BC4.1.prompt.txt) | B · Studio tools | BC2.1, BC3.1–BC3.5 |
| [BC4.2 Resolve feature meshes and quote construction](prompts/BC4.2.prompt.txt) | B · assembly | BC2.1, BC3.1–BC3.5 |
| [BC4.3 Variant, colorway and template persistence](prompts/BC4.3.prompt.txt) | B · templates | BC2.1, BC3.1–BC3.5 |
| [BC4.4 Move and reshape drawn parcel lines](prompts/BC4.4.prompt.txt) | Z · boundaries | BC1.5, BC2.1 |
| [BC4.5 Catalog tabs, swatches and inspector controls](prompts/BC4.5.prompt.txt) | H | BC1.4, BC2.1, BC3.1–BC3.5 |

<a id="wave-5"></a>

## Wave 5 — District systems and runtime

| Prompt | Owner | Requires |
| --- | --- | --- |
| [BC5.1 Atomic district apply and exact quote](prompts/BC5.1.prompt.txt) | B · live lot transaction | BC4.1–BC4.5 |
| [BC5.2 Curb cut and driveway connection planning](prompts/BC5.2.prompt.txt) | R · road access | BC3.4, BC4.4 |
| [BC5.3 District pool and deterministic candidate ranking](prompts/BC5.3.prompt.txt) | Z · growth policy | BC4.3, BC4.4 |
| [BC5.4 Compile buildings for district rendering](prompts/BC5.4.prompt.txt) | B · runtime bake | BC4.2 |
| [BC5.5 Original starter templates and materials](prompts/BC5.5.prompt.txt) | A | BC4.2, BC4.3 |

<a id="wave-6"></a>

## Wave 6 — Complete player workflows

| Prompt | Owner | Requires |
| --- | --- | --- |
| [BC6.1 Connect district editing and templates to Studio](prompts/BC6.1.prompt.txt) | B · creator workflows | BC4.1–BC4.5, BC5.1–BC5.5 |
| [BC6.2 Stage eligible automatic building placements](prompts/BC6.2.prompt.txt) | Z · growth execution | BC5.1, BC5.3, BC5.5 |
| [BC6.3 Lot editing, templates and district pool controls](prompts/BC6.3.prompt.txt) | H | BC4.5, BC5.1, BC5.3 |
| [BC6.4 Protect old saves and transaction invariants](prompts/BC6.4.prompt.txt) | QA · cross-system tests | BC4.2–BC4.4, BC5.1–BC5.5 |

<a id="wave-7"></a>

## Wave 7 — Release integration

| Prompt | Owner | Requires |
| --- | --- | --- |
| [BC7.1 Ship the complete creator through normal entry points](prompts/BC7.1.prompt.txt) | Integrator · serial | BC6.1–BC6.4 |

## Reports

Agents write their own report and one-line PASS/FAIL marker under `agent-runs/building-creator/`. The Wave 7 windowed gate is `bash tests/acceptance/creator_release_acceptance.sh [WIDTHxHEIGHT]`: it starts at the title screen's Sandbox button and plays all four release scenarios with a throwaway `APPDATA`. A headless PASS requires the parse gate, scoped checks, and the full suite. Record whether windowed smoke passed or was unavailable. When a test must be reviewed with integrated output or a desktop session, the integrator runs it at the wave gate. Approve the wave only when its windowed acceptance passes.

## Verification baseline

The working tree passed the parse gate, full test suite (27,180 assertions), and architecture gate (455 assertions) during the initial design review. After concurrent HUD edits appeared in the checkout, a fresh run passed parse and architecture and reported six layout assertions in `test_hud_chrome.gd` and `test_perf.gd`. Run fresh gates against the actual launch checkout. The launch baseline needs a passing full suite under the repository's wave protocol.
