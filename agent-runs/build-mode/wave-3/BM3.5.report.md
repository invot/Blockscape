## BM3.5: Property ownership and transaction integration (report, final gate)

Result: **PASS after repair round 1.** The first run failed on three defects; they are repaired by BM3.1 and BM3.3 and pass here.
Revision: `007957d` plus the uncommitted Wave 3 files. No commit made.

**Files created:** `core/build_mode/bm3_5_c/PropertyTransaction.gd`, `tests/test_bm3_5_c.gd` (with `.uid` files), `wave-3/BM3.5.interface.md`, `wave-3/WAVE-HANDOFF.md`, `wave-3/BM3.5.evidence/`, this report.
**Files edited:** `core/CommandStack.gd`, `docs/CONTRACT-REQUESTS.md` (CR-094 resolved, CR-097 new), `skills/01` (v10, additive), `skills/11` section 8 (mode order). `core/SaveService.gd` needed no change.

### What was done
- `PropertyTransaction`: several buildings are one Apply, one charge and one undo entry. A failure in any part restores funds, buildings, lots, ground, ids, counters and history.
- `CommandStack`: a group whose undo stops halfway is put back together.
- Gate test with the real parts: build, change, move and demolish house, garage and shed; every later part fails once first.

### Commands
| Command | Exit |
|---|---|
| `bash scripts/check.sh` | 0 |
| `bash scripts/test.sh` | 0 (75,727 assertions, 0 failures; no source file changed during the run) |
| `bash scripts/test.sh architecture` | 0 (1022 assertions) |
| `bash scripts/test.sh bm3_5_c` | 0 (122 assertions) |
| `SCRIPT ERROR` in the logs | only the known "Static variable" line at exit |

The first full run of the gate (75,620 assertions, 0 failures) does not count: the user's own road work was saved while it ran. The table shows the run after that. Those files (listed in WAVE-HANDOFF.md) are not wave work and are untouched. All windowed checks after 00:03 ran with them in the tree.

### Rerun after repair round 1
| Command | Exit |
|---|---|
| `bash scripts/check.sh` | 0 |
| `bm3_5_c` / `bm3_1_b` / `bm3_3_h` / `architecture` | 0 / 0 / 0 / 0 (122 / 819 / 106 / 1022 assertions, 0 failures) |
| `bash scripts/test.sh` (full) | NOT RUN by me after the repair; the manager runs it |

| Windowed check | Result |
|---|---|
| Defects 1 to 3 as first reported | pass |
| 960 drags on house, four wings (two grouped) and a tower: plain, Shift, Ctrl, both; short and long; five earlier selections; two views. The expected parts were worked out before each drag | 659 moved or copied exactly those, readout right, undo and redo exact; 166 refused without a change; 135 made no drag (too short, or no free spot to grab); 0 wrong |
| 24 drags on a cut-out, 16 from one building of the lot onto the other | 0 wrong |
| Twins and copies of a wing on every wall, flush, centred and over the corner | 164 right, 28 refused because the space is taken, 0 wrong; the four sides also by the panel's buttons |
| Group moves, 7 groups by 10 distances | 43 moved, 24 slid back to the wall, 3 refused with a reason, 0 wrong |
| Resize by side, corner and storey dots with neighbours in the way, 5 looks | 185 right, 0 wrong; built, saved, same content in a new process |
| All ten looks and the property life cycle again; 2,800 random edits | pass |
| UI scale 125 and 150 % at 1600 x 900, 100 and 150 % at 2400 x 1300 | pass: 31 checks each. BM3.3's scenario at 125 % and at 2400 x 1300: 77 each |
| 6-floor drag, p95 until visible | 20 to 21 ms (31 to 36 ms before; that run shared the PC) |

### Windowed checks, first run
Scripted mouse and keys in the real window, 1600 x 900, throwaway user folders. All output: `BM3.5.evidence/results.txt`; scripts: `BM3.5.evidence/probe/`.

| Check | Result |
|---|---|
| House, garage and shed: build, change, move, copy, bulldoze, on flat and sloping ground. One entry and one exact charge each, undo and redo exact twice, whole history back and forth | pass |
| One cent too little, lot redrawn meanwhile, failure in every later part: nothing changes | pass |
| Save, reload in a new process, edit, save again | pass |
| Save made by the `build-mode-wave-3-start` code (4 buildings) opens unchanged; an old house takes a shed | pass |
| Five damaged properties, one of them a garage whose house is missing: refused, file and city untouched, a later save keeps the file | pass |
| Copies in a row, groups, group move and copy, ungroup, twin of a front wing | pass |
| Twin of a side wing | failed; pass after the repair |
| Handles behind the building: 152 hidden ones never taken through a wall, 424 visible ones all reachable, 48 views | pass |
| Builder: Shift resize, Shift-click, Ctrl copy, Esc and focus loss | pass |
| Builder: Shift drag of an unselected part | failed; pass after the repair |
| District: held copy, bulldoze drag and turned placement called off by Esc, right click or focus loss; BM3.2's own probe again, 0 failures | pass |
| Wall, corner, storey, roof, overhang, cut over the door and setback on all ten looks: door reachable, hand-set and locked choices stay, undo exact | pass |
| Prompt's check: house, wing, garage, recessed entry, rooftop setback, lot fit, apply, undo, reload | pass |
| Random edits (BM3.1's scripts): 3,640 on shapes, 3,000 on properties | no problem |

### Speed with 300 different buildings
| Step | Time until on screen |
|---|---|
| Change one building | 90 to 168 ms (3.4 s before the wave) |
| Undo, redo, demolish | 59 to 145 ms |
| Open Build | 217 to 228 ms |
| Drag, p95 | 68 to 69 ms (frame 64 to 67 ms) |
| New building | 1.1 s, then one more frame of 0.9 s. Same stall in the code before the wave |

### Known gaps
- NOT RUN: a mouse held by a person.
- District gestures (held copy, bulldoze, turned placement) and the 300-building timings were not repeated after the repair; it touched the builder only.
- The late failure of a copy was not forced. A copy is built from the same parts as a new property.
- In the registry's list a building put back after a failed demolition stands last. Nothing reads that order.
