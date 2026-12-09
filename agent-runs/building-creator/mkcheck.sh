#!/bin/bash
# usage: mkcheck.sh WAVE ID   -> writes agent-runs/building-creator/wave-WAVE/ID.check.prompt.txt
W=$1; ID=$2; D=agent-runs/building-creator/wave-$W; mkdir -p $D
cat > $D/$ID.check.prompt.txt <<P
You are a REVIEWER for Blockscape (Godot 4.8-beta3, strongly-typed GDScript), working directory D:\projects\Blockscape.
Another agent just implemented Building Creator prompt $ID. Its task is docs/building-creator/prompts/$ID.prompt.txt and its report is $D/$ID.report.md. The product contract is docs/building-creator/DESIGN.md.

Do NOT edit any project file. Your only output files are the two below. Do not run git commands that change files. Uncommitted edits under ui/chrome/**, ui/theme/tokens.gd, ui/vitals/**, ui/minimap/**, ui/flyout/flyout_content.gd and tests/test_hud_chrome.gd are the user's own HUD work, not $ID's.

1. Read the task file, the report, DESIGN.md, skills/10-agent-lanes-and-handoffs.md and skills/01-architecture-contracts.md.
2. Check every deliverable and acceptance check in the task against the actual code. For each: DONE / PARTIAL / MISSING, with file:line evidence.
3. Check lane discipline: list any file changed outside the task's write grant (git status / git diff, read-only). Other wave-$W tasks work in parallel; attribute files to them where their grants say so.
4. Run bash scripts/check.sh, bash scripts/test.sh and bash scripts/test.sh architecture and paste the real summary lines and exit codes. Note failures that belong to another task.
5. Look for real bugs: wrong logic, unhandled nulls, float money, frozen-signature changes, broken undo/rollback, unstable IDs, missing ServiceLocator degradation, tests that assert nothing. Give file:line and a one-line failure scenario for each.
6. Check the DESIGN.md seams this task produces (names, signatures, snapshot fields) match DESIGN.md exactly; list mismatches.
7. Verdict: do the report's claims match reality? List any false claims.

Write everything to $D/$ID.check.md, then as your very last action create $D/$ID.check.done containing one line: OK or ISSUES.
P
echo $D/$ID.check.prompt.txt
