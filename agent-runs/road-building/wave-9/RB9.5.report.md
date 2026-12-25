# RB9.5 H report - first use and visual clarity

- Entry: Road Workshop button reads in words and starts the workshop through the scenario owner. Picker shows catalog-shaped road entries and the ordinary scenario.
- Brief: hint control reads Show hint / Hide hint, hint starts hidden, opens on request, dismisses and replays, and names a concrete idea. Start button reads Start and resumes play.
- Win card: Retry, Edit again and Keep in free build read in words and go through the scenario owner; Keep in free build lands in Sandbox with no challenge brief.
- Windowed captures reviewed: 01-release-picker, 02-challenge-hint, 03-win-actions, 04-free-build in RB9.1.evidence.
- Test: `bash scripts/test.sh rb9_5_h` 32/0.
- Gaps: both target resolutions, larger text, reduced motion, real user testing, and mouse-only/keyboard-only end-to-end routes were NOT RUN. The RB9 board uses a flat backdrop rather than the full game world, so modal title contrast on the real HUD theme was not rechecked here.
