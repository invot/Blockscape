# Model Routing Skill

How to decide *which* model does a piece of work in this project.

**Hard rule: local first, always.** Every task starts on a local model. Claude and Codex/ChatGPT
are escalation-only, reserved for work that demonstrably exceeds what the local models can do.
Cost, latency and quota are real: do not spend frontier tokens on work a local model can finish.

---

## 1. The tiers

| Tier | Who | Cost | Default for |
|------|-----|------|-------------|
| **1 — Local text** | Bionic / `qwen4-35b-a3b` @ `127.0.0.1:1235` | free, private | everything routine (see §3) |
| **1 — Local image** | ComfyUI / `flux-2-klein-base-4b` @ `127.0.0.1:8188` | free, private | image generation, variations, drafts |
| **2 — Local embeddings** | Bionic / `text-embedding-nomic-embed-text-v1.5` | free, private | search, clustering, dedupe, RAG |
| **3 — Frontier reasoning** | Claude Code (`claude -p`) | paid | genuinely hard reasoning only (§4) |
| **4 — Frontier agentic/asset** | Codex (`codex exec`) | paid | heavy multi-file agent work, assets local gen can't produce (§5) |

Tier 3 and 4 are **rare exceptions**, not the starting point. If you escalate more than
once or twice in a session, something is wrong with how the work was decomposed.

---

## 2. Local invocation recipes (verified working)

### Text — Bionic (OpenAI-compatible)

```bash
curl -s http://127.0.0.1:1235/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{"model":"qwen4-35b-a3b","messages":[{"role":"user","content":"<task>"}],"max_tokens":512,"temperature":0}'
```

- Also supports `/v1/completions` and `/v1/embeddings`.
- It is a **reasoning** model: responses carry `reasoning_content` alongside `content`. Read
  `choices[0].message.content` for the answer; ignore reasoning for output. Budget for the
  thinking tokens in `max_tokens`.
- No auth header needed. Loopback only.

### Images — ComfyUI

`POST /prompt` with a class_type graph, then poll `/history/<prompt_id>` and fetch the result
from `/view?filename=…&subfolder=…&type=output`.

This install has **no classic checkpoints** (`CheckpointLoaderSimple` is empty). It is a Flux 2
stack, so always build the graph from these loaders:

| Node | Inputs |
|---|---|
| `UNETLoader` | `unet_name: "flux-2-klein-base-4b.safetensors"`, `weight_dtype: "default"` |
| `CLIPLoader` | `clip_name: "qwen_3_4b.safetensors"`, `type: "flux2"`, `device: "default"` |
| `VAELoader` | `vae_name: "flux2-vae.safetensors"` |
| `CLIPTextEncode` ×2 | positive prompt + empty negative, both fed from `CLIPLoader` |
| `CFGGuider` | `model`, `positive`, `negative`, `cfg: 5.0` |
| `KSamplerSelect` | `sampler_name: "euler"` |
| `Flux2Scheduler` | `steps`, `width`, `height` |
| `EmptyFlux2LatentImage` | `width`, `height`, `batch_size: 1` |
| `RandomNoise` | `noise_seed` |
| `SamplerCustomAdvanced` | `noise`, `guider`, `sampler`, `sigmas`, `latent_image` |
| `VAEDecode` | `samples`, `vae` |
| `SaveImage` | `images`, `filename_prefix` |

**Cost of a run (measured, RX 9060 XT / ROCm):** 1024×1024 @ 20 steps ≈ **5 minutes**, including
~20 s model init. Roughly 13 s/step. Therefore:

- Drafts and iteration: **768×768, 8–12 steps**. Mockups the user will actually look at: 1024 × 20.
- Never batch-generate 1024×20 images to "explore options" — that is 5 minutes per idea.
- Ask before a long run if the user is waiting on something else.

---

## 3. What goes local (Tier 1) — the overwhelming majority of work

Route here without discussion:

- Boilerplate, scaffolding, CRUD endpoints, config, CSS/layout tweaks
- Renames, formatting, lint fixes, dependency bumps, small refactors
- Reading unfamiliar code and summarising it; "what does this do?"
- Commit messages, changelogs, PR descriptions, inline comments
- Documentation, README sections, docstrings
- Regex, shell one-liners, SQL selects, small scripts
- Test scaffolds and fixtures
- Classification, extraction, tagging, dedupe, bulk text transforms
- Embeddings for search/clustering (`text-embedding-nomic-embed-text-v1.5`)
- Image generation, style variations, placeholder art, backgrounds, icons-as-raster
- First-draft answers to user questions, then refine locally if the first pass was close

If the local model returns something 80% right, **fix it yourself or re-prompt locally**. Do not
escalate over a rough edge.

---

## 4. When to escalate to Claude (Tier 3)

Escalate only if **at least one** of these is true, and you can state which:

1. The task needs reasoning the local model **actually failed** at — not "might fail". You tried
   locally first, or the task is plainly beyond a 35B-A3B (proof-grade design, subtle concurrency
   bugs, type-system gymnastics, adversarial security review).
2. Cross-cutting architecture: a decision that constrains many files and is expensive to undo.
3. Deep debugging where the local model looped or produced two wrong hypotheses in a row.
4. Long-context synthesis: several large files/documents that must be reasoned about *together*
   and where precision matters.
5. Formal correctness: tricky algorithms, protocol/state-machine correctness, migration safety.

```bash
claude -p "<tightly scoped question, with the relevant excerpt inline>" --model sonnet
```

Rules for the call:
- **One shot.** Feed the minimum context needed as a single, well-formed prompt. No exploratory
  multi-turn loops on frontier tokens.
- Do not send whole repos, secrets, `.env` values, keys, or customer data.
- Take the answer, apply it locally, verify it. Claude advises; the local toolchain executes.

## 5. When to escalate to Codex/ChatGPT (Tier 4)

Reserved for:
- **Heavy agentic implementation** — a large, multi-file build you have already specified
  precisely (the spec is the local work; Codex is the hands).
- **Non-interactive code review** where a second opinion on a risky diff is worth it.
- **Asset creation the local stack can't do** — legible text inside images, exact brand/layout
  fidelity, logos, vector/UI assets, photoreal product shots the 4B base model fluffs.
  Try ComfyUI first; escalate on a concrete miss (garbled text, wrong composition), not on vibes.

```bash
codex exec "<precise, self-contained task>"
```

---

## 6. Never escalate for

Formatting, renames, summaries, "write a commit message", small bug fixes with an obvious cause,
test scaffolding, docstrings, simple regex, CSS adjustments, one-file features, image variations
of an existing prompt, or anything where the user has already told you what to do. These are
Tier 1 regardless of how tedious they are.

**Cost is a feature, not a constraint to route around.** Avoiding frontier models is the point,
not a limitation to be clever about.

---

## 7. Checklist before any Tier 3/4 call

1. Did I try local? (Or is this plainly outside local capability?)
2. Can I name the specific trigger from §4/§5?
3. Is my prompt self-contained, minimal, and secret-free?
4. Will I verify the result locally before reporting it as done?

If any answer is "no", stay local.

---

## 8. Environment facts (re-verify if a call fails)

- Bionic: `127.0.0.1:1235`, models `qwen4-35b-a3b`, `text-embedding-nomic-embed-text-v1.5`.
  Served by the Bionic desktop app; if it's closed the port is dead. `curl -s 127.0.0.1:1235/v1/models`.
- ComfyUI: `127.0.0.1:8188`, v0.47.4, ROCm on AMD RX 9060 XT (17 GB).
  `curl -s 127.0.0.1:8188/system_stats`. Comfy Desktop takes a while to come up after launch —
  poll rather than assuming it's down.
- Both bind loopback only: reachable from code on this machine, **not** from a deployed site.
- Frontier CLIs are installed and logged in: `claude` 2.1.x, `codex` 0.164.x. No raw
  `ANTHROPIC_API_KEY`/`OPENAI_API_KEY` in the environment — they use their own stored auth.

---

## 9. Blockscape: skills, lanes and gates

This repo builds a Godot 4.8 game. Detail lives in `skills/`, never here, so this file stays small.

| Need | Read |
|---|---|
| which model runs this task | §1–§8 above |
| engine pin, CLI, GDScript rules | `skills/00-engine-and-cli.md` |
| **the frozen API — read before any edit** | `skills/01-architecture-contracts.md` |
| lane ownership and wave protocol | `skills/10-agent-lanes-and-handoffs.md` |
| testing and what "done" means | `skills/08-testing-and-verification.md` |
| community planner paths, invariants and seams | `skills/12-community-planner.md` |
| the plan and the prompts | `docs/00-STRATEGY.md`, `docs/02-PROMPT-PACK.md` |

Hard rules in this repo:

1. `scripts/check.sh` and `scripts/test.sh` must exit 0 before anything is called done.
2. Write only inside your lane (`skills/10` §1). `project.godot` and `core/` belong to the integrator.
3. Never change a frozen signature; append to `docs/CONTRACT-REQUESTS.md` instead.
4. GDScript only. No C#, no GDExtension, no CSG, no float money, no JSON saves.
5. The engine path comes from `scripts/godot.sh` — pinned 4.8-beta3 on this machine. Never hardcode it.
