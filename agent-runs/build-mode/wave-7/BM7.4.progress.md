# BM7.4 progress
Part 1 is finished: interface, AttachmentRules, BuildingCosts line, tests (79, green), CR-102, draft handoff and report.
Next, only after BM7.1, BM7.2, BM7.3 and BM6.2b have `.done`: the list "For the gate" in BM7.4.report.md, then `BM7.4.done`.
Scratch: <scratchpad>/bm7-4/, APPDATA <scratchpad>/appdata-bm7-4*

## Part 2: final gate (started 20:43)
Order: check + full suite (background) -> Wave 6 probes with new seeds -> own probes in BM7.4.evidence/probe/ -> prices against wave 6 export -> speed on a quiet machine -> report, CR-102, v14, handoff, .done
- Suite 173/173 files, 104808 assertions, 0 failures; check 733 scripts OK; Wave 6 links/life/recheck 0 faults.
- exercise.gd and opening.gd (own, mouse/keys) pass: wraparound porch, deck, balcony, finishes, resize, opening moved, undo, Apply, city undo/redo, reload.
- **D1 blocking (BM7.1)**: lawn covers porch/deck floors on the uphill side from 2 % fall (burial.gd); no warning until about 5 %.
- D2 (gardens): mailbox and bush stand inside a front porch.
- Next: cases.gd (refusals, hosts, corner, relocate, template, paths, fences, people), prices, looks, speed, then paperwork.
- cases.gd passes: past the lot, no support, over a door, lost host, inside corner, own deck, move on a slope with undo to the cent, copy on another slope.
- world.gd: path to steps, automatic/changed/locked door, gate beside a deck, undo all pass. **D3 (walking + gardens)**: with the steps at the side everyone leaves through the rail, below the floor; the garden walk ends at the rail. D4: fences and paths can be drawn straight through a deck.
- Prices: 427 designs equal in both builds; Wave 6 city loads twice, same balance, free to re-apply. 15 presets x 10 styles looked at (flat ground): fine; rooftop deck fences in the hatch box.
- Speed measured (speed.gd); Wave 0 scenes against Wave 6 and the crowd are running (scratch scenes.txt, crowd.txt).
- CR-102 resolved, contract v14 written. Left: report, WAVE-HANDOFF, .done (FAIL because of D1 and D3), check + bm7_4_c + architecture + contract_requests.
- Gate finished: FAIL (D1, D3). Report, handoff, CR-102 and v14 written; check, bm7_4_c, architecture, contract_requests exit 0 on the final files. To continue: "To pass the gate" in WAVE-HANDOFF.md.

## Second gate
- Finished: PASS. New probes swap.gd, lotline.gd, linkmove.gd, looks.gd; exercise, cases and world corrected. Report, handoff, CR-102, v14 and interface updated. Left for the manager: full suite, D8 fix, D7 decision.
