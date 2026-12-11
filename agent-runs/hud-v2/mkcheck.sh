#!/bin/bash
# usage: bash agent-runs/hud-v2/mkcheck.sh WAVE ID
#   -> writes agent-runs/hud-v2/wave-WAVE/ID.check.prompt.txt
W=$1; ID=$2; D=agent-runs/hud-v2/wave-$W; mkdir -p "$D"
cat > "$D/$ID.check.prompt.txt" <<P
You are a REVIEWER for Blockscape (Godot 4.8-beta3, strongly-typed GDScript), working directory D:\projects\Blockscape.
Another agent just implemented HUD v2 prompt $ID. Its task is docs/hud-v2/prompts/$ID.prompt.txt
and its report is $D/$ID.report.md. The product contract is docs/hud-v2/PROPOSAL.md (§8 is frozen); the planner contract is docs/community-planner/DESIGN.md.

Do NOT edit any project file. Your only output files are the two below. Do not run git commands that change files.
Uncommitted edits outside $ID's write grant belong to other wave-$W tasks or to the user, not to $ID.

1. Read the task file, the report, docs/hud-v2/PROPOSAL.md, skills/07-hud-pearl-glass.md, skills/12-community-planner.md, skills/10-agent-lanes-and-handoffs.md
   and skills/01-architecture-contracts.md.
   Start every shell command with cd /d/projects/Blockscape.
2. Check every deliverable and acceptance check in the task against the actual code. For each: DONE / PARTIAL /
   MISSING, with file:line evidence.
3. Check lane discipline: list any file changed outside the task's write grant (git status / git diff, read-only).
   Other wave-$W tasks work in parallel; attribute files to them where their grants say so.
4. Run bash scripts/check.sh, bash scripts/test.sh and bash scripts/test.sh architecture and paste the real summary
   lines and exit codes. Note failures that belong to another task.
5. Look for real bugs: wrong geometry (winding not CCW via Geom2D, gaps or overlaps between lots, junctions under
   45 degrees, arcs that fold), non-determinism (unseeded RNG, Dictionary order, float keys), float money,
   frozen-signature changes, broken undo/rollback or nested CommandStack commits, ids built inline instead of
   core/ids.gd, worker threads touching the scene tree or services, missing ServiceLocator null tolerance, input
   consumed over empty HUD space, a HUD level with a single child or a label that repeats its parent's label
   (the user's no-redundant-layers rule), cents shown in the HUD, overlapping HUD regions, and tests that assert nothing. Give file:line and a one-line failure scenario
   for each.
6. Check that the PROPOSAL.md §8 seams this task produces (names, signatures, schema keys, snapshot keys, intents,
   record kinds) match PROPOSAL.md §8 exactly; list mismatches.
7. Verdict: do the report's claims match reality? List any false claims.

Write everything to $D/$ID.check.md, then as your very last action create $D/$ID.check.done containing one line:
OK or ISSUES.
P
echo "$D/$ID.check.prompt.txt"
