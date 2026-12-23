## BM6.5 - Core and integration: final gate of Wave 6

**Verdict: PASS** (gate round 2, 2026-12-23, 17:00 to 17:30). Defects 1 to 8 of round 1 are repaired. I found one new small fault, in a save that the game itself never writes. No code changed in round 2.

## Round 2
Probes are in `BM6.5.evidence/probe/`, times in `BM6.5.evidence/round2_speed.txt`.

| Asked | Result |
|---|---|
| Fences checked only beside a change (`recheck.gd`, new, seeds 102 to 104, 70 random steps) | After every step, undo, redo and load, each drawn fence was compared with one built from scratch over a fresh map: 8,065 comparisons, 0 differences. Streets and houses cut a fence, or freed it again, 30 times. With the field's hearing cut on purpose the probe reports 6 faults, so it does notice |
| Time of that check, 223 fences | 0.0 ms with nothing changed; the frames after a release are equal with fences on and off |
| Moved house (`saves.gd relocate`, `moved.gd`, new, 2 seeds): automatic, custom, locked and disabled door | The automatic and the disabled one go, the custom and the locked one stay and say that no path leads there. Moved twice, old paths erased, all back and forward twice, saved and loaded: equal |
| Fast eraser (`ui.gd 100`, `fast.gd`, new) | 28 m go completely in 1, 2, 4, 8 or 30 moves. Round a corner, over gates, crossing fences, over a path, on a 5 % slope: 1 move a leg does the same as 60, one undo step, the fence beside stays. If the view moves during the pull, the middle stays |
| Whole life by mouse at 100 %, 20 steps | 0 faults, twice back and forward |
| Random linked edits, new seeds 91 to 96, 40 and 100 steps | 0 faults |
| Damaged saves: link lists (seeds 4 and 5, 50 saves), whole fence rows (seeds 5 and 6, 400 states) | Link lists: 0 faults. Fence rows: defect 9 below |
| Kept preview meshes (`preview.gd`, new): drag, release, undo, redo, style cards, style chosen, Escape, close and reopen | 385 shown buildings equal a fresh one. The kept meshes are never shown again, only held. 8 at most, 0 after closing. Over 1,200 moves memory stays at 303 MB and the meshes at 52.5 MB |
| Builder drag, p95 from input to picture, three alternating quiet runs, now / Wave 5 | cottage 14.9, 15.3, 17.2 / 15.5, 14.4, 16.1; suburban 17.9, 19.3, 18.6 / (32.8), 18.5, 18.1; 6 floors 36.7, 36.2, 36.0 / 34.6, 35.0, 37.3. Repaired |
| The release frame of 174 ms | **Real, but not from this wave.** Only the first path after a full district is made takes 119 to 159 ms; every later one 56 to 69. Three runs of `crowded.gd` and two of `first.gd` show it each time, and Wave 5 does the same (121, 122 ms). I did not look for the cause; it goes to BM11.2 |
| Swatch error, Civic pilasters | No such line in the log; pictures good (`ten_civic_joined_repaired.jpg`) |
| The user's lines | All there: 198, 104, 124. No file but the tracker changed while I tested |
| Suites | My `scripts/check.sh`: exit 0. The full suite was the manager's, on the tree and on the commit alone: I read both sets of logs, every part ends "OK", no failure, no `SCRIPT ERROR` |

| # | New | Severity | Owner, file |
|---|---|---|---|
| 9 | A fence row whose `line` is a plain list with text in it stops `load_state()` with a script error, and the fences after it are missing. The game writes a packed number list, which cannot hold text, so only a file changed by hand can do this | low | next I task, `FenceField.gd:773` |

NOT RUN in round 2: `life.gd` and `ui.gd` at 150 % (held in round 1), a click on the variant list, and what is listed under NOT RUN below, except the last line, which is done.

# Round 1 (verdict then: FAIL)

Revision: working tree on `build-mode-wave-6-start`, 2026-12-23, 15:19 to 16:30.

- **Files created:** `core/build_mode/bm6_5_c/LinkRules.gd`, `LinkedEdit.gd` (with `.uid`), `tests/test_bm6_5_c.gd`, `wave-6/BM6.5.interface.md`, `wave-6/WAVE-HANDOFF.md`, `wave-6/BM6.5.evidence/`.
- **Files edited:** `core/CommandStack.gd`, `docs/CONTRACT-REQUESTS.md` (CR-100 and CR-101 now under Resolved), `skills/01-architecture-contracts.md` (v13, three keys).
- **Changed at the gate:** `LinkRules.is_usable()` refuses damaged numbers and sources, and `resolve()` returns only rows. Before that a damaged save gave script errors in `FenceField` and `BuildingLinks`. Two new tests: damaged rows; real path, house and fence through a late failure, undo, redo, lock, save data and erasing the path.
- **Interface corrected:** section 0 row 1 named calls on `RoadService` that never existed.

### Defects
| # | What, and how to see it | Severity | Owner, file |
|---|---|---|---|
| 1 | **Each command, undo or redo checks all fences of the district again**, whatever was changed. 300 houses: 0.1 s with 13 fences, 0.23 s with 43, 1.2 to 2.1 s with 223. With the fences' `_process` off, the same release takes 73 to 123 ms. `crowded.gd 300 why`, `fence_recheck.txt`. `_surroundings_changed()` marks everything, `_find_cuts()` asks `query_at()` for every section of every fence. Look only at fences near the change, or only when roads or buildings changed | **high** | BM6.3, `FenceField.gd` |
| 2 | Dragging a house in the builder: p95 from input to picture 4 to 7 ms longer than Wave 5 (table below), median unchanged | medium | BM6.1, `BlockSession.gd`, `LinkWorld.gd` |
| 3 | Lay a path to a house, then Relocate the house to another lot: the automatic door goes along and stays, also after the old path is erased. Undo is exact. `saves.gd relocate` | medium | BM6.1 |
| 4 | Drag the fence eraser quickly along a fence of 28 m: in 8 mouse moves 15.8 m go, in 30 moves all. One undo step either way. `ui.gd 100` | medium | BM6.3, `DemolishTool.gd` |
| 5 | Opening Build, Fences writes "Rect2i size is negative" to the log; the pictures look right | low | BM6.4, `fence_swatch.gd:87` |
| 6 | Civic: pilasters run across the glass of joined windows (`ten_civic_joined.jpg`) | low | lane B, `StyledMesher.gd` |
| 7 | A fence with an empty `links` list saves it, loading drops it: no effect in the game | low | BM6.3, `FenceField.gd` |
| 8 | A "not a number" in a damaged fence row: that fence can no longer be changed and a path through it cannot be erased | low | BM6.3, `FenceCommand.gd` |

### What I checked (real mouse and keys unless it says otherwise)
| Item | Result |
|---|---|
| 1. Path through a fence to a house, 20 gestures: draw, widen at both ends, lock, move the end, accept, unlock, disable, restore, gate variant and lock, replace, erase a section, the path, the fence, the house | At 100 % and 150 %: each one undo step, paid what was shown, told once. Twice through all steps back and forward with Ctrl+Z and Ctrl+Shift+Z: equal every time. The gate's variant was picked from the open list by signal, not by click |
| Forced failures (commands): first door, first gate, after all parts, wrong price, one cent short | Seeds 61 to 64 and 71 to 73, 40 to 80 random steps: nothing left behind, ids, money and stack as before |
| 2. Checks of the plan | Double doors from 2.0 m, arch from 3.0 m, same both ways. Ends 1.0 m before the wall: door; 1.6 m: none. Path along a wall or fence: nothing. Two paths share one gate, and it shrinks when one goes. Bow crossed twice: two gates that keep their ids when the path moves. One span erased, line unchanged. Upper floor without access and unlike windows: refused with a reason. Locked door without its path stays and says so |
| 3. Listeners of the stack | 13 files listen. I read each handler: they set a flag, refresh a display, or play a sound. None commits, undoes or redoes, directly or through a signal it sends. No refusal appeared in any window run; the message comes only from the test that provokes it |
| 4. Saves | A save made by an export of Wave 5: money, roads, curbs and ground equal, no fences, no links until the player accepts one. Copies of the user's 15 small saves (empty districts) load and save. After random edits, twice loaded: equal. 75 saves with 332 damaged link lists: all load, the rest of the district is intact |
| 5. Neighbours | Fence on a lot line replaces the automatic one there; corner lot; street over path and fence; fences and path on a 9 % slope; round street ends at 3 and 7 %; community over paths (18 lots, by command): sound. High sidewalk: refused while drawing, with the height |
| 6. Looks | All ten styles from the front, at eye level and from behind; district from above. Good, but for defect 6 |
| 7. UI | **Community lit while Build is open: the probe**, which opened the drawer without changing the mode; with real clicks Build is lit. Ctrl+Z 60 of 60 at 100 and 150 %, window focused. Lock in the builder and Apply: the lock is on the standing house. Fence over the automatic entrance, "Add dormer" and "Show": as reported, see the handoff |
| 10. The user's files | All added lines of the three patches are there (198, 104, 124); seven whole files equal the copy. Not edited by me |

### Speed (1600x900, p95 in ms, Wave 5 is an export of its commit with the user's lines)
| Scene | Wave 5 | Now |
|---|---|---|
| cottage, close | 5.8 | 5.7 |
| suburban, close | 5.7 | 5.4 |
| street, close | 6.4 | 6.2 |
| landscaped, close | 9.2 | 8.3 |
| apartment, close | 6.2 | 6.0 |
| 300 houses, close / from high up | 26 / 30 | 20 / 18 |
| builder drag, cottage, three quiet runs | 15.0, 18.8, 15.0 | 20.7, 23.4, 19.5 |
| builder drag, suburban, three quiet runs | 18.0, 18.7, 20.2 | 24.3, 25.9, 24.2 |
| 6-floor drag, one quiet run | 36 | 41 |

- 223 fences in the district of 300: 22.6 instead of 25.4 close, 23.3 instead of 18.7 from high up. Drawing a path there: 1.9 ms a move at the median, 8.9 at p95. Load 13 to 14 s.
- **Another full test run, not mine, was going from 16:00.** The 300-house rows with fences and two further drag rounds fell into it, so they are left out above or only rough. The fence figures of defect 1 were partly taken then too; the 13- and 43-fence runs came later.

### Commands
| Command | Result |
|---|---|
| `scripts/test.sh`, first run at 15:19 | exit 0, 168 of 168 files, 99,130 assertions, 0 failures |
| `scripts/test.sh bm6_5_c`, `bm6_1_b`, `bm6_3_i` after my change | exit 0: 172, 208, 146 assertions |
| `scripts/check.sh`, then `scripts/test.sh`, after all my changes | exit 0; exit 0, 168 of 168 files (architecture and contract included), 99,167 assertions, 0 failures |

The only `SCRIPT ERROR` is the harmless one at exit. The two runs that stopped silently earlier this wave: neither of mine did, so the cause stays **unknown**. A run counts only if its log ends with "tests:" and names all 168 files.

### NOT RUN
- Ctrl+Z in a window without focus: the scripted window always had it. The one miss reported by BM6.3 was not seen again.
- Community drawn over paths by mouse (done by command); lots drawn singly over a path.
- A visual check of a moved door's paving in the builder before Apply.
- The user's own `autosave.res`, as a copy, is refused by this tree and by Wave 5 alike (known since Wave 0), so no large save of the user's was tested.
- A 300-house comparison with fences on a quiet machine: to be done after the repair.

Contract requests: CR-100, CR-101 resolved. No commit, no push.
