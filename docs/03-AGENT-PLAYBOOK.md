# 03 — Agent Playbook (for the human running the waves)

The agents get `skills/10-agent-lanes-and-handoffs.md`; this file is for you.

---

## 0. One-time setup

```bash
cd /d/projects/Blockscape

# confirm the engine before anything else
bash scripts/godot.sh
# expected: /c/Program Files/Godot/Godot_v4.8-beta3_win64_console.exe

# if the repo has no commits yet, make the baseline so a bad wave is one command to undo
git add -A
git commit -m "plan: strategy, 23-prompt pack, 12 skills, scaffolding"
git tag wave-0-start
```

Nothing in this plan needs an internet connection, an asset download, or a package install. If an
agent says it needs one, the answer is "use a primitive and note it".

---

## 1. Running a wave

### Wave 0 — one agent, four messages

Send the **preamble** (`docs/02-PROMPT-PACK.md` §2) followed by **P0.1** only. Wait. Then P0.2. Then
P0.3. Then P0.4. After each: run the gate, look at the window, commit.

```bash
scripts/check.sh && scripts/test.sh
git add -A && git commit -m "wave 0.1: core services, command stack, facades, harness"
```

Do not batch Wave 0. It is the only wave where a single mistake multiplies by five.

### Wave 1 — five agents, one message

Paste the preamble once, then say:

> Run the following five prompts as five parallel agents, one lane each. Each agent owns only the
> files listed in its prompt. Do not let any agent edit `project.godot`, `core/`, or another lane's
> directory. Report each lane separately.

Then the five bodies: P1.1, P1.2, P1.3, P1.4, P1.5. If your client cannot fan out from one message,
send them one at a time and accept the serial time — do **not** interleave them by hand.

### Waves 2–6 — three agents, except Wave 4

Same pattern: preamble + the wave's three prompts, "run as three parallel agents, one lane each".
Wave 4 is the exception: run **P4.1 alone first** (it defines `AgentTable` and `SimService`), then
P4.2 and P4.3 together. It is three prompts, but two phases.

### Wave 6 is two agents

QA sweep and release hygiene do not overlap: tests only vs docs only.

---

## 2. The gate (every wave, without exception)

```bash
scripts/check.sh          # parse: must be 0
scripts/test.sh           # logic: must print "0 failures" and exit 0
scripts/test.sh architecture
```

Then, for 60 seconds, **look at it**:

```bash
"$(bash scripts/godot.sh)" --path .
```

Three questions only: is the new thing visible, does it survive a camera orbit, and does `Ctrl+Z`
reverse it exactly once. That is the whole visual review.

Then commit and tag:

```bash
git add -A
git commit -m "wave 1: terrain, roads, zoning, buildings, HUD binding"
git tag wave-1-end
```

If the gate fails: **stop**. Do not start the next wave, do not "fix it later in the next prompt".
The failure is cheaper to fix now than after three more lanes build on it.

---

## 3. Reading an agent report

A good report has five things: files created, files edited (all inside its lane), tests added with
their names, **the real command output**, and an honest list of gaps.

Red flags, in order of severity:

| Red flag | What it usually means | Response |
|---|---|---|
| "All tests pass" with no command output | it did not run them | ask for the output; do not accept prose |
| Files edited outside the lane | lane violation; another agent may be clobbered | `git checkout -- <path>` and re-run with the violation named |
| "I also improved the contract / added an autoload" | it edited the frozen API | revert, demand a `CONTRACT-REQUESTS.md` entry instead |
| "NOT RUN (visual)" | honest, fine | you run the 60-second look |
| A wall of new abstractions | it solved a problem you did not ask for | reject; the prompt's file list is the spec |
| It "fixed" a test by weakening an assertion | the feature does not work | revert the test, re-run the prompt |

---

## 4. Recovering from a bad wave

```bash
git status                       # see what actually changed
git diff --stat                  # size of the damage
git checkout -- <path>           # one file
git checkout -- .                # everything uncommitted
git tag -d wave-1-end && git reset --hard wave-1-start   # a committed wave you reject
```

Because each wave is tagged, rejecting a wave is always one `reset --hard` away. That is the reason
the tag discipline is not optional.

---

## 5. Commits, branches, concurrency

- **Trunk only.** Five agents share one working tree; branches would mean five trees and a merge
  party. Tags + the ability to reset is enough at this scale.
- **Agents never run git.** They write files and report. You commit. This avoids two agents staging
  each other's work and makes "what did this wave change" a single diff.
- **One commit per prompt in Wave 0, one per wave from Wave 1 on.** A wave commit that mixes five
  lanes is fine because the lanes are disjoint by design; `git show --stat` should show exactly five
  directory groups.
- **Never `git commit -a` inside an agent prompt.** If an agent says it committed, check
  `git log --oneline -3`; if it did, `git reset --soft HEAD~1` and take over.

---

## 6. Cost and model routing

The project's `AGENTS.md` is explicit: local first, frontier only on demonstrated failure. The prompt
pack is designed to honour that:

- Every prompt is a complete, self-contained spec. A local agent with the skills should finish it.
- The skills contain the algorithms (junction union, arc-length sampling, acute-angle test, grading
  volume, sentiment curves). Nothing requires frontier reasoning to *derive*.
- Escalate to Tier 3 (`claude -p`) only when a lane has failed **twice on the same error**, and put
  the error text plus the relevant 40 lines in the prompt.
- Tier 4 (`codex exec`) is for a whole wave that must land in one shot with no local agents
  available. It is not a speed button.

Rough shape: Wave 0 is 4 locally-runnable prompts; Wave 1 is the one place where five local agents in
parallel genuinely beat one expensive agent sequentially.

---

## 7. Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `check.sh` says "project.godot not found" | run from the project root, or the file was never created | `cd /d/projects/Blockscape`; if missing, re-run P0.1 |
| every command prints "Godot not found" | `GODOT_BIN` unset and the binary moved | `export GODOT_BIN="/c/Program Files/Godot/Godot_v4.8-beta3_win64_console.exe"` |
| the window opens then closes instantly | a `quit()` in a `_ready` left over from a test script | remove it; tests belong in `-s` scripts, not scenes |
| `RID allocations were leaked` at exit | a `-s` script created nodes and did not free them | free the container before `quit()` |
| tests pass but the game is empty | the test used a fake service under the real key | the gate's visual step exists precisely for this |
| two lanes report editing `ui/HUDRoot.tscn` | a system lane needed a button | H owns that file; the system exposes a `ToolOption` |
| `--headless` screenshots are blank | headless has no renderer | run windowed with `--write-movie` |
| save round-trip turns money into `12345.0` | something used JSON for a save | use `.res` (ADR-009); JSON is content-only |

---

## 8. Cadence

| When | What |
|---|---|
| Start of session | `git status` clean, gate green |
| Start of wave | paste prompts, tag `wave-<n>-start` |
| End of wave | gate, 60-second look, commit, tag `wave-<n>-end` |
| Every 3 waves | re-read `docs/00-STRATEGY.md` §2 — are we still shipping V0.1, or has a lane drifted? |
| Before Wave 5 | decide the six open questions in `docs/00-STRATEGY.md` §10; they stop being cheap after 0.4 |
