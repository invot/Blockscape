# Build-mode run rules (every BM session reads this first)

Your task prompt in `docs/build-mode/prompts/` is authoritative. These rules cover running it alongside others.

1. Work in `D:/projects/Blockscape` on `main`. Never create a branch or worktree, commit, stash, reset, checkout files or tag. The manager handles snapshots.
2. The tree carries the user's uncommitted work. "Clean baseline" means the snapshot tag `build-mode-wave-N-start`, not an empty `git status`. Never revert or tidy a change you did not make.
3. Write only the paths in your prompt's Write scope. Siblings are writing theirs at the same time. If check.sh fails in a sibling's file, wait a few minutes and rerun, then report it to the owner through your report. Do not patch it.
4. Do not spawn agents or sessions. Do one task and stop.
5. Handoffs are files in `agent-runs/build-mode/wave-N/`:
   - The integrator (C) writes `WAVE-HANDOFF.md` (grants, interfaces, decisions) early. Others wait for it, then follow it.
   - A provider writes `<id>.interface.md` as soon as its interface is settled, before finishing the implementation.
   - Contract requests go in your report and interface file. Only C edits `docs/CONTRACT-REQUESTS.md`.
   - Wait for a file with a background `until [ -f ... ]` loop, not repeated turns. If it has not appeared after 45 minutes, work against fixtures and say so.
6. Integrator: publish the handoff, do your own implementation, write `<id>.report.md`, then end your turn with the final gate pending and NO `.done` file. The manager resumes you once the siblings have finished.
7. Run your focused test filter while iterating. Run the full suite once near the end; it is shared CPU. Send long output to a file and read only the failures.
8. Windowed checks: only the integrator, at the final gate, drives the real window, so windows do not fight for focus. Others may capture screenshots from scripted windowed runs, closing their own window afterwards. Stop only processes you started. Never touch the user's own saves: back up or use separate slot names.
9. Local-first (AGENTS.md): use Bionic at 127.0.0.1:1235 (`qwen4-35b-a3b`) for boilerplate, summaries and bulk text where it helps. Do not call `claude -p` or `codex`. Do not download assets from the internet without the user's approval.
10. Be economical: search before reading, read ranges rather than whole large files, no long prose. Report what was NOT RUN plainly. Never mark PASS for something you did not observe.
