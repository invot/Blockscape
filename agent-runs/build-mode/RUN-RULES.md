# Build-mode run rules (every BM session reads this first)

Your task prompt in `docs/build-mode/prompts/` is authoritative. These rules cover running it alongside others.

1. Work in `D:/projects/Blockscape` on `main`. Never create a branch or worktree, commit, stash, reset, checkout files or tag. The manager handles snapshots.
2. "Clean baseline" means the tag `build-mode-wave-N-start` (the previous wave's commit) plus your siblings' in-flight files, not an empty `git status`. Never revert or tidy a change you did not make.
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
9. Local-first (AGENTS.md): use Bionic at 127.0.0.1:1235 (`qwen4-35b-a3b`) for boilerplate, summaries and bulk text where it helps. Do not call `claude -p` or `codex`. Downloads: see rule 13.
10. Be economical: search before reading, read ranges rather than whole large files, no long prose. Report what was NOT RUN plainly. Never mark PASS for something you did not observe.

## User decisions, 2026-12-22 (given to the manager in chat; the user is away)

11. Nobody is at the computer. Never end on a question or start anything that waits for a click. Do not use desktop control (computer-use); it needs an approval nobody can give. Drive windowed checks with scripted runs that push synthetic input and save screenshots, with APPDATA pointed at your scratchpad. If something cannot be checked that way, report it NOT RUN with the reason.
12. Commits: the manager alone makes one local commit per passed wave, with start/end tags and no push. Everyone else still commits nothing.
13. Downloads: the user allows asset tasks (lane A) to download CC0-licensed files only, from Kenney, Quaternius, Poly Haven and ambientCG only, up to 200 MB in total across the whole pack.
    - Confirm the CC0 licence on the source page. No sign-in, payment, email form or terms to accept. Assets only (models, textures, audio), never scripts, plugins or executables.
    - Before downloading, add a line to `agent-runs/build-mode/DOWNLOADS.md` (task, URL, licence, MB, running total). Stop at 200 MB.
    - Unpack into a new empty scratch directory, then copy only what is needed into your Write scope. List each in `assets/CREDITS.md`.
    - Otherwise make assets in Godot, by script, with local ComfyUI, or from packs already in the repo.
14. A wave gets two repair rounds. After that the manager decides whether later waves can safely go on.
15. Evidence: keep each task's evidence folder under about 3 MB. Scale screenshots to 1280 px wide or less, keep only the ones that show something, and save failures and summaries, not full suite logs. Put a `.gdignore` in it.
16. Never let a test, gate or probe touch the player's saves. In each shell, first `mkdir -p <scratchpad>/appdata-<name>` and `export APPDATA="$(cygpath -w <scratchpad>/appdata-<name>)"`. Use a different folder for each run that overlaps another. `scripts/*.sh` honour it.
17. Keep commands short. Run `check.sh` first (it refreshes the class cache), then the focused filter, `architecture` and the full suite at the same time as separate runs with separate APPDATA folders. At most two full suites per session. Aim probes at about a minute. Never skip a gate to save time.
18. The Wave 0 handoff (`wave-0/WAVE-HANDOFF.md`) holds decisions, extra path grants and finding owners for later waves. Search it for your task id before you start; its grants extend your prompt's Write scope.
19. From Wave 1 tasks run as background agents of the managing session, not as separate app sessions. "Session" in these rules means your agent. You share one scratchpad with your siblings, so work in a subfolder named after your task id (e.g. `<scratchpad>/bm1-2/`) and name APPDATA folders after it too. To wait for a file, use one Bash call with an `until [ -f ... ]; do sleep 10; done` loop and a timeout of up to 10 minutes, repeated if needed; do useful work first.

## Standard brief (from Wave 2; the manager's launch message only adds the task id)

20. You are one task of the pack in `docs/build-mode/README.md`; siblings of the same wave run beside you in the same `main` checkout. The user is away: nothing may wait for a click or an answer.
    - Read this file, the previous wave's `WAVE-HANDOFF.md` ("For Wave N" part), `wave-N/MANAGER-NOTES.md`, then your prompt. Search the Wave 0 handoff for your task id.
    - Start at once. The previous handoff and the notes cover your decisions and grants. Publish `<id>.interface.md` first if anyone consumes your work. Integrate siblings' interfaces when they appear, and test against the real provider before you finish.
    - The manager already ran the opening gates at tag `build-mode-wave-N-start`; do not repeat them.
    - Done = implementation, focused test file, green gates, `<id>.report.md`, then `<id>.done`. An integrator (C) stops before `.done` and is resumed for the final gate.
    - UI: no redundant layers. Never repeat a label across menu levels; collapse a level with a single child. Look at your own screenshots.
    - Final message: at most 10 lines.
21. A task may edit its own lane's helper folders from earlier waves (`.../build_mode/bmX_Y_<lane>/`, same lane letter) when no sibling of the current wave holds them. List the files in your report, keep stored data and defaults unchanged, and keep the earlier task's tests green without loosening them.
22. A test run can exit 0 although a script error aborted one of its tests. Always search the log for `SCRIPT ERROR` too. The only known harmless one is "Static variable does not exist anymore" at exit.
23. The user also works in this folder with other tools. If a file changes that no task of the wave owns, do not edit, stage or revert it; name it in your report. Known now: the road and vehicle files listed at the end of TRACKER.md.
24. Keep commands short without skipping any check. Split slow test runs into independent filters and run at most 4 at once in one call, each with its own scratch `APPDATA`; a probe you write should finish in about a minute unless a reliable answer needs longer. No parallel runs while measuring speed. Before deleting something you did not create, look at what it holds.
