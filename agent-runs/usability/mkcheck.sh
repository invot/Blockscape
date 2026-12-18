#!/bin/bash
# usage: bash agent-runs/usability/mkcheck.sh WAVE ID
#   -> writes agent-runs/usability/wave-WAVE/ID.check.prompt.txt
# Send the generated file to a fresh Freebuff chat at Ultra effort.
W=$1; ID=$2; D=agent-runs/usability/wave-$W; mkdir -p "$D"
cat > "$D/$ID.check.prompt.txt" <<P
Effort: Ultra.
You are a REVIEWER for Blockscape (Godot 4.8-beta3, strongly-typed GDScript), working directory D:\projects\Blockscape.
Another agent just implemented usability prompt $ID. Its task is docs/usability/prompts/$ID.prompt.txt
and its report is $D/$ID.report.md. The contract is docs/usability/PLAN.md (§3 is frozen; §2 lists the player-facing rules).

Do NOT edit any project file. Your only output files are the two below. Do not run git commands that change files.
Start every shell command with cd /d/projects/Blockscape. Stay on main; never create a branch or worktree.
Uncommitted edits outside $ID's write grant belong to other wave-$W tasks or to the user, not to $ID.

1. Read the task file, the report, docs/usability/PLAN.md, skills/07-hud-pearl-glass.md, skills/11-tools-and-input.md,
   skills/10-agent-lanes-and-handoffs.md and skills/01-architecture-contracts.md.
2. Check every deliverable and acceptance check in the task against the actual code. For each: DONE / PARTIAL /
   MISSING, with file:line evidence.
3. Check lane discipline: list any file changed outside the task's write grant (git status / git diff, read-only).
   Other wave-$W tasks work in parallel; attribute files to them where their grants say so.
4. Run bash scripts/check.sh, bash scripts/test.sh and bash scripts/test.sh architecture and paste the real summary
   lines and exit codes. Note failures that belong to another task.
5. Look for real bugs, giving file:line and a one-line failure scenario for each:
   - Work lost without a prompt.
   - A prompt that cannot be cancelled, or that fires when nothing is dirty.
   - The clock left paused after a modal closes.
   - Input consumed over empty HUD space, or the world stealing input from a modal.
   - Esc or right click cascades that skip a rung.
   - Undo offered when CommandStack cannot undo.
   - Notices that never expire or that pile up.
   - Settings that do not round-trip or do not emit setting_changed.
   - Player-visible strings that break PLAN §2: codes, ids, "not ready", "registry", "coming in",
     "Terraform", "Landscape", or cents in the HUD.
   - Colour used as the only signal.
   - A HUD level with a single child, or a label that repeats its parent's (the user's
     no-redundant-layers rule).
   - Overlapping HUD regions at 1280x720, 1920x1080 or 2560x1440.
   - ui/ importing systems/, frozen-signature changes, float money, unseeded RNG.
   - Tests that assert nothing or only re-assert the implementation.
6. Check that the seams this task uses or produces match PLAN.md §3 exactly (names, signatures, keys, value sets,
   action ids); list mismatches.
7. Read every player-facing string the task added or changed, and list any that do not say what to do next.
8. Verdict: do the report's claims match reality? List any false claims.

Write everything to $D/$ID.check.md, then as your very last action create $D/$ID.check.done containing one line:
OK or ISSUES.
P
echo "$D/$ID.check.prompt.txt"
