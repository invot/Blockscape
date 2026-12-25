# RB9.5 H report - first use and visual clarity

- Entry: Road Workshop button reads in words and starts the workshop through the scenario owner. Picker shows catalog-shaped road entries and the ordinary scenario.
- Brief: hint control reads Show hint / Hide hint, hint starts hidden, opens on request, dismisses and replays, and names a concrete idea. Start button reads Start and resumes play.
- Win card: Retry, Edit again and Keep in free build read in words and go through the scenario owner; Keep in free build lands in Sandbox with no challenge brief.
- Windowed captures reviewed: 01-release-picker, 02-challenge-hint, 03-win-actions, 04-free-build in RB9.1.evidence.
- Test: `bash scripts/test.sh rb9_5_h` 32/0.
- Gaps at this gate (partly closed after the gate, see Release closure on main): both target resolutions, larger text, reduced motion, real user testing, and mouse-only/keyboard-only end-to-end routes were NOT RUN. The RB9 board uses a flat backdrop rather than the full game world, so modal title contrast on the real HUD theme was not rechecked here.

## Release closure on main

- Both target resolutions (1280x720 and 1920x1080), 150 % interface scale and reduced motion were run in the release closure (`release/evidence/access/`, `release/evidence/input/`, clean HEAD `5ce406a`), with captures reviewed: 150 % road plan (14 buttons on screen), leave prompt with readable focused Keep editing, Road Workshop brief with hint, and Settings > Graphics Reduce motion switch on and off.
- The fresh windowed RB9 board rerun in the clean copy exited 0 with `RB9 window failures []`; its four captures are byte-identical to the merge-run captures in `wave-9/RB9.1.evidence/` and were reviewed again. Picker lists Road Workshop, the three Traffic challenges and Quiet Residential Haven; the hint card shows Hide hint, hint text and Start; the win card shows Retry, Edit again, Keep in free build, Continue and the goal row; free build shows Sandbox / Road Workshop / Scenarios. Labels are readable; card body text is dark on the flat dark backdrop, so contrast on the real HUD theme remains open.
- Title-screen pointer click-through (`release/evidence/title/`): menu, backdrop, setup frame and scenario frame click-through checked; Scenario toggle fires once; six real wheel steps bring Road Workshop into view and clicking it starts Road Workshop with its brief and 60,000,000 cent budget; Start closes the brief with 3 starting roads and no armed tool or plan.
- Still open: real user testing (only Jared can do it); the title scenario list at 1280x720 needs a scroll to reach Road Workshop; at 150 % on 1280x720 the goal-complete toast overlaps a corner of the Start button on the Road Workshop brief (Start remains clickable at its centre).
