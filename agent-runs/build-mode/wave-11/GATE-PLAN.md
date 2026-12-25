# Wave 11 gate plan (BM11.1)

Start only when BM11.6 part 2 and BM11.8 have `.done` and the manager has fixed the state to test.

**State under test:** one export of the commit version, `S/gate` (LF, imported once), S = `C:/Users/invot/AppData/Local/Temp/claude/s/913905753321/scratchpad/bm11-1`. All probes run there, never in the shared tree, so nobody's edit changes a run. Compared with `S/w0` and `S/w10`.
**Runner:** `TREE=S/gate bash BM11.1.evidence/probe/run.sh S <probe> [args]` (own APPDATA per run). `[N]` = probe still to be written, the rest exists; "smoke" = ran on the merged version 5aaded5 today.
**After every group:** `grep -a "SCRIPT ERROR\|SHADER ERROR\|Parse Error"` over ALL its logs; only "Static variable does not exist anymore" at exit is allowed. A log without `RESULT finished` is a FAIL, even with exit 0. Result per row: PASS, FAIL or NOT RUN.
**Pictures:** I look at every one. Evidence under 3 MB, at most 1280 px.

## Order and time
| Step | What | At the same time | Clock |
|---|---|---|---|
| 0 | Export, import, `check.sh`, contract additions, documents | 1 | 10 min |
| 1 | Suite in one piece + groups A, B | 1 + 3 | 25 min |
| 2 | Groups C, D, E | 4 | 35 min |
| 3 | Group Q, quiet: nothing else runs, `TIMING.lock` with owner, in slices of 5 min or the manager gives the machine | 1 | 45 min |
| 4 | Faults to their owners, repeat of the rows concerned, report, handoff, `.done` | 4 | open |

Times are estimates from today's runs, without time for repairs.

## Step 0
| ID | Check | Command, evidence |
|---|---|---|
| 0.1 | Parse | `scripts/check.sh` |
| 0.2 | Contract v21 | One entry under the next free CR number: `MobilityService.get_walk_route()` (11.5); optional `without` of `RoadClearance.removal_problem()`, `CommunityPlannerSession.is_drag_live()`, `GhostPreview.show_removal()/get_removal()` (11.7); `RoadPreview.view()`, `RoadAngles`, `RoadNodeMove`, `MoveNodeCommand` (11.6); what 11.6 part 2 and 11.8 add; `BlockPlan.compile_preview()`, the optional book of `BlockMeshBuilder.build_on_ground()` (11.2). Then `architecture`, `contract` |
| 0.3 | Documents | `CONTROLS.md`, `skills/11`: Move (drag, or click, move, click; Angle; Shift frees), access point card and Del, bulldozer kinds, F12 refused in a drag. From the interface files, checked against the window in group B |

## Group A: suites (headless)
| ID | Check | Command | Min |
|---|---|---|---|
| A1 | Whole suite, one process (open from 11.3) | `scripts/test.sh` | 12 to 20 |
| A2 | My filter really runs, and before the files it once broke | `test.sh bm11_1_c`; in A1's log all `test_bm*`, `test_rb*` with more than 0 assertions, 0 failures | 1 |

## Group B: the user's six bugs, real mouse and keys through the menus, 100 and 150 %, with a picture each
| ID | Bug | How | Pass |
|---|---|---|---|
| B1 | Delete an access point | `BM11.7.evidence/probe/access.gd`; `reopen.gd now` (built community by "Edit" on its card in the menu). Smoke: passed | card with Delete, Del key, undo; also in a built community |
| B2 | Odd dotted lines on hover | `hover.gd` (11.7), road, lot, house, empty ground | none while nothing is dragged; guides return in a drag |
| B3 | Start spot of a road before the first click | `roads.gd` (11.6) | marker follows the pointer; no red refusal before a click |
| B4 | Moving a road: selection, live preview, 45/90 | `roads.gd`, `streets.gd`, `plan.gd` (11.6 part 2) | taken node marked, road follows, angle lands exactly, Esc drops, one undo |
| B5 | Giant round things with numbers | same runs | none, roads only |
| B6 | Bulldozer marks its target; choice of kinds | `bulldoze.gd`, `bulldoze2.gd` (11.7) | what is marked is what goes; every kind alone; refund and undo to the cent |
| B7 | Is a street that houses face really removable? | `faced.gd` on `S/gate` AND `S/w10`. Smoke: the same 16 RESULT lines in both, clicks do what the rule says, undone to the cent. Design remark, no repair (decided): a back avenue within 6 m counts as the lots' street. NOT covered yet: a driveway (add by hand or say so) | same RESULT lines in both; no FAIL |

## Group C: roads after the merge (window)
| ID | Check | How | Pass |
|---|---|---|---|
| C1 | Move a junction, a road end and a curve end in the road plan | `roadplan.gd now`. Smoke: all passed (whole saved world and money compared); BM11.6 `plan.gd` for the rest | Discard leaves world and money as before, one Apply = one step, undo and redo equal, live preview |
| C2 | Lane (plus) handles | OFF by decision (`RoadTool.lanes_are_drawn`): `roadpanel.gd` checks that none is there; BM11.6 `lanes.gd` covers the switched-on case | none drawn, none answers |
| C3 | Road plan panel and its question | `SIZE=1280x720` and `1920x1080`, `roadpanel.gd <tag> 100` and `150`. Smoke: no button cut or off the screen; blank "Keep editing" found and repaired. In the 1280x720/150 % run no road was drawn, so the question was NOT seen there: move the clicks away from the cards. Junction upgrade and traffic trial have no player path: open point (scenario texts promise them) | on screen, legible, not over the drawer |
| C4 | The earlier road look, as the user chose | `LOOK=now roadlook.gd 0`, `3`, `8` (views by name as second argument), beside `versions/old` by disk path; BM11.8 `views.gd` for roundabout, ring, one-way, bridge and ground above road. Smoke: two faults with BM11.8 (sidewalk crescents across a two-street bend, view `joint`; orange lines at 8 %, views `t`, `slant`) | tiled grey sidewalks, joined corners, short parking marks, no yellow pair; no grass gap, no torn corner; both faults gone or listed |
| C5 | The pack's own boards | `tests/acceptance/road_building/rb4, rb6, rb9/board.tscn` | their failure lists empty |
| C6 | Turning circle on a slope (11.4) | `BM11.4.evidence/circle.gd` on S/gate | level with the asphalt, no gap |

## Group D: scenarios and life (window)
| ID | Check | How | Pass |
|---|---|---|---|
| D-A | A box from the title screen | `scenario_a.gd <tag>` with a FRESH user folder (a kept draft moves the parts). Smoke: passed | box, storey, roof, colour, undo, redo, saved, title, scenario starts. "30 seconds" for a new player stays unverified |
| D-B | Garden cottage | `wave-8/BM8.5 gate.gd`, `hosts.gd`; `garage.gd` (garage by button, gravel drive by command). Smoke: passed | openings clear, planting and money back after undo |
| D-C | Apartment, six storeys | `scenario_c.gd`. Smoke: passed. Lot limits are not tried in it | balconies and finishes kept through a resize |
| D-D | Shopping street, clock running | `scenario_d.gd` (shops as wide as the rule lets them, 11 of 12 m at the refused ones); `life.gd <tag> 30` saves and loads through the menu with people under way. Smoke: both passed | entrances and ids equal, nothing in the way, people go on |
| D-E | 100 steps, district | `history.gd 11 6`, `12 6`, new seed `13 6`. Smoke: 11 passed on 5aaded5 | 0 faults, `RESULT finished` |
| D-E2 | 100 steps, builder | `test_bm11_1_c`; `builder100.gd 11`. Smoke: 100 steps back and forward equal. Its last plan does not fit the lot, so it goes 78 steps back before Apply | equal plan at every step; Apply, save, load, edit |
| D-F | Deck over a fence, saved and loaded; walkers | `deckfence.gd`. Smoke: with the fence across the deck save and pictures equal; the 1800-look walk (0 through, 16 of 16 arrived) ran with the fence beside it, repeat it | same picture after loading; nobody through the rail |
| D-G | Porch without a way down | `rail.gd` (11.5) | 0 through the rail |
| D-H | Night look, drawer after an edit | `scenario_a.gd` (night over a scenario, few lots), `roadlook.gd` (night on roads); drawer: `drawer.gd` | I look at the pictures |

## Group E: saves and sessions
| ID | Check | How | Pass |
|---|---|---|---|
| E1 | A save of Waves 1 to 6, 8, 9, 10 and one from just before the merge | `oldsaves.gd S/saves` (copies, 11 files). Smoke today: all open; lots, communities, buildings, streets, money, fences, plants equal, also after saving again | same on `S/gate`; NOT compared: terrain, looks. No Wave 7 file is kept |
| E2 | The same in a window | `oldlook.gd now <S/saves> w9,w9_300,w11_premerge` and `w10` in `S/w10`. Smoke: same houses, planting, courts | same houses and planting; roads in the restored look |
| E3 | The user's refused district, as a copy | `refused.gd <copy> lots` | still 14 buildings; original never opened |
| E4 | Title shortcut, scenario start, 30 mode switches | `BM10.5 stage.gd`, `history.gd`, `scenario_a.gd` | builder opens and returns; scenario starts |
| E5 | Closing the window | `history.gd 12 1 close`; `closing.gd now` with unsaved work (must end WITHOUT "RESULT finished", with "leaves, as asked: true", exit 0). Smoke: passed | closes at once when nothing is unsaved; asks when something is |

## Group Q: quiet measurements, one at a time, three rounds in turn, medians
Target: frame p50 and p95 under 16.7 ms, input to picture under 50 ms. A miss is reported as a miss.
| ID | Check | How | Min |
|---|---|---|---|
| Q1 | Wave 0's seven scenes against `S/w0` | `turns.sh S S/w0 .../scenes.gd <cottage, suburban, street, landscaped, apartment, district, continuous>`; tree for "now": `NOW=S/gate` | 25 |
| Q2 | Scene 2b | `release.gd suburban`. Smoke: close 3.0/3.6 ms, input to picture 30/46 ms, **peak 1594 MB against 1042 MB of scene 2 in Wave 0**: find out where the 550 MB lie | 3 |
| Q3 | Loading 300 houses, against `S/w10` | `KEEP=load turns.sh S S/w10 .../load.gd read 1` | 5 |
| Q4 | One edit among 300 | `KEEP=load turns.sh S S/w10 .../step.gd` | 5 |
| Q5 | Held drags (11.2) | `BM11.2.evidence/probe/drags.gd short` | 5 |
| Q6 | District with gardens and fences; Raise beside a street (major, 11.3, then 11.6) | `BM11.3 district.gd 300 views`, `stroke`; `BM11.6 lag.gd` | 6 |

## Cannot be proven here
Hands on mouse and keyboard, a real Alt+Tab, listening to sounds, a new player's 30 seconds, an exported release build.

## Open points gathered while trying (for the report)
- Raise beside a new road is slower since the merge (BM11.6: median 75 to 79 ms, release 330 to 362 ms): Q6.
- Focus colour missing in the theme for PillButton and Button. Repaired only in the road plan's action buttons. By reading, the same white text can appear on: the road plan's toggles (Free, Grid ...; reached by Tab), planner tips (Hide takes the focus), old building creator's storey list, junction panel (plain buttons, no player path). Not looked at in the window.
- While a road is held in the plan, the panel says "No change yet" and the options pill already shows the price; the held junction is drawn square until it is released.
- All smokes ran on a copy of the shared tree from the start of this round, before BM11.8's last edits: they do not replace the gate.
