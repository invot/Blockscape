# RB9.4 I report - input and accessible action paths

- Default branch begins in Continue beside; Merge into lane selects only through an explicit action; cancel leaves no active draft and a fresh branch returns to Continue beside with no leaked merge choice.
- Branch commit charges exact cents once and one undo restores the full graph and refunds exact cents.
- Ring upgrade through the accessible action path selects roundabout, commits one reversible transaction, stores the preset and one undo restores the full graph and treasury.
- Test: `bash scripts/test.sh rb9_4_i` 26/0.
- Gaps at this gate (partly closed after the gate, see Release closure on main): real pointer/keyboard event playback across window sizes, HUD scale, focus loss and alternate bindings was NOT RUN; these tests use the public ToolService action path.

## Release closure on main

- Real pointer and keyboard replay at 1280x720 and 1920x1080 (`release/evidence/input/input720_input720.log`, `input_input1080.log`, clean HEAD `5ce406a`): mode keys 2/1 and Tab; Roads opened by pointer; road type chosen; straight street drawn by two real clicks; plan layout checked (14 buttons at each size); Apply paid the quoted 239,040 cents; Ctrl+Z restored the district and balance exactly; Ctrl+Y redid the same street and charge; the road end moved by drag with a live plan step and no build; Undo by pointer emptied the plan; click-move-click moved the end; Apply charged the quoted 35,856 cents; one Ctrl+Z restored the built state and balance. All checks passed at both sizes.
- 150 % text and reduced motion at both sizes (`release/evidence/access/`): road plan, leave prompt (Discard / Keep editing / Apply plan readable and fully on screen), Road Workshop brief with hint, and Settings > Graphics Reduce motion switch by real pointer; clock untouched; settings.cfg saved; presentation motion 0.0 s; second click restored full motion.
- Still open: a second physical display, focus loss and alternate bindings were not run; a 150 % goal-complete toast overlaps a corner of the Start button on the Road Workshop brief at 1280x720 (Start remains clickable at its centre).
