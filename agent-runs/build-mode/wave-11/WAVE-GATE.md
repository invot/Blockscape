# Wave 11 gate (release check of build mode)

**PASS, no blocking fault.** Made on 2026-12-24 on the commit version (copy of the manager's `mgr/tree`), from GATE-PLAN.md. Two small faults were found and repaired after the freeze (below), so the commit version must be taken again.

| Row | Result |
|---|---|
| Suites, by the manager before my two repairs | Shared tree and commit version: 241 of 241 files, 139,046 and 139,039 assertions, 0 failures, 0 SCRIPT ERROR; check 0 |
| Suites after the repairs, shared tree, by me | check 0; bm11_ 3536, hud 3716, rb 10487, road 1370, ux 11432, perf 410, architecture 1304, contract 763, scene 99 assertions, 0 failures, 0 SCRIPT ERROR. The full suite was NOT run again after them |
| Contracts | CR-208 to CR-211 written, skills/01 is v21, CONTROLS.md and skills/11 brought up to date. contract with contract_requests 763, architecture 1304 assertions, 0 failures |
| The user's six bugs, by mouse and key events sent into the running window | PASS. Access point selected and deleted, also in a built community; no dashed lines at rest; bulldozer marks and kinds, marquee, community by second click, night (7 probes). Start marker, live move, 45/90/Free, no numbers: `plan.gd` 23 of 23, `streets.gd` 7, `roadplan.gd` 48. BM11.6's older `roads.gd` misses 6 of 10: it was written for the road tool before the merge and asks that tool directly; `plan.gd` makes the same six checks in the road plan and passes |
| Which streets may go | PASS, 3 clicks, reasons as written |
| Building path | PASS: first house from the title, night look (scenario_a 14), six storeys with balconies (scenario_c 21), garage and drive in a planted garden (5), deck over fence and path (9), 100 steps back and forward (8), closing with unsaved work (2), people under way through save and load (6), shops wall to wall (4), rail without and with steps |
| Road look, 0, 3, 8 %, day and night | PASS by picture: straight, T, crossing, skew, bend, dead end, avenue; also curve, ring, junction of five, one-way, bridge. Bend clean now that the probe joins the road. 2 ground samples of 1308 up to 5 mm above the ring. At 8 % the white parking line waves in very short pieces between junctions (cosmetic) |
| Two unconnected road ends on one spot, by mouse | **Was possible** with Shift or Free held at the first click. Repaired, 14 of 14 |
| Overlap at 1280x720, 100 and 150 % | Road plan and its question PASS. **Tool row lay under the scenario card**: Select hidden at 100 %, also Sample and Bulldoze at 150 %. Repaired. Left at 150 %: the open road plan covers the row from Undo on (it has its own Undo) |
| Old saves | PASS: 11 saves of Waves 1 to 10 and from before the merge open, save and open again with equal lots, houses, streets, money, fences, plants (22 checks). Houses look the same (3 saves). The user's refused autosave (copy) is still refused with the same reason; the copy is unchanged |

## Quiet measurements against Wave 10 (alone, under the lock; medians or p50 / p95)
| | Wave 10 | Now | Rounds |
|---|---|---|---|
| Load 300 houses / all details drawn | 10.6 / 16.0 s | **5.3 / 11.9 s** | 3 |
| House built, undone among 300: call | 245, 225 ms | **37, 16 ms** | 2 |
| Frame after it | 52, 50 ms | 68, 67 ms, slower; call and frame together 297 to 105 and 275 to 83 | 2 |
| Decorated house: input to picture in a drag | 35.5 / 48 ms | **27.6 / 43 ms** | 2 |
| Close by, frame | 3.1 / 5.7 ms | 2.9 / 3.3 ms | 2 |
| Finished storey step, until seen | 79 ms | **27.5 ms** (target 50) | 1 |
| Drag side, storey, porch, wrap porch | 10, 12, 17, 26 ms | 8, 10, 13, 20 ms | 1 |
| Repaint step; undo, redo in the builder, until seen | 48.5; 55, 55 ms | **25; 33, 34 ms** | 1 |
| District, 300 gardens and fences: frame, draws | 16.0 / 19.1 ms, 13,023 | **11.0 / 14.3 ms, 7,267** | 1 |
| Peak memory, decorated house | 1580 MB | 1600 MB | 2 |

**Memory:** Wave 0's plain lot needed 1042 MB; Wave 10 already needed 1580 for the decorated one, so nearly all of the growth is older than this wave and the road merge; I did not trace it to a cause.
**Raise beside a road:** letting go takes 329 ms, 162 before the road merge (BM11.8, one run, not repeated here). Cause not profiled. Medium, open.

## Changed after the freeze
| File | Why |
|---|---|
| `systems/roads/RoadTool.gd` (`_start_spot`) | A road started within 0.6 m of an end with Shift or Free takes that end |
| `ui/HUDRoot.gd` (`layout_for_size`) | On narrow windows the tool row stands beside the scenario card |
| `tests/test_bm11_6_r.gd`, `tests/test_bm11_1_c.gd` | One test each; both fail without the repair |
| `docs/CONTRACT-REQUESTS.md`, `skills/01-architecture-contracts.md`, `skills/11-tools-and-input.md`, `CONTROLS.md` | Contracts and controls |

## NOT RUN
- Wave 0's seven scenes against Wave 0 itself, except the decorated house; wave-8 `gate.gd`, wave-9 `personal.gd`; BM11.8's `fall.gd` and `hill.gd`; Raise strokes.
- Bulldozer on a driveway; an apartment block larger than its lot; the long walk with a crossing fence; planner and builder panels at 150 % in this round.
- Terrain and looks of old saves were not compared.
- Hands on mouse and keyboard, a real Alt+Tab, listening to sounds, an exported build.

## Open, none blocking
| Severity | What |
|---|---|
| Medium | Raise beside a road, see above |
| Medium | Lane handles, junction upgrades and traffic trials have no button, yet three scenario texts promise them (`market_street_turn`, `two_schools_one_hill`, `road_workshop`) |
| Low | White text on white when a button is reached by Tab: road plan toggles, planner tips, storey list (by reading; not seen) |
| Low | While a road is held, the panel says "No change yet" and the junction is drawn square |
| Low | Steep short street between two close junctions; wavy parking line at 8 % |

Pictures: `BM11.1.evidence/gate_bugs.jpg`, `gate_path.jpg`, `gate_look_flat.jpg`, `gate_look_8_percent.jpg`, `gate_road_shapes.jpg`, `tool_row_before_after.jpg`. Commands: GATE-PLAN.md and `probe/rows.sh`.
