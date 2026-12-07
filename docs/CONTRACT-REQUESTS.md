# Contract Requests

The inbox for changes to frozen signatures in `skills/01-architecture-contracts.md`.

**An agent never edits a frozen file to satisfy its own lane.** It appends an entry here, implements a
local workaround, and continues. The integrator resolves open requests at the end of the wave, in one
serial commit, then bumps the contract version.

Status values: `open` · `accepted` · `rejected` · `superseded`.

---

## Format

```markdown
### CR-000 — <one-line title>
- **Requested by:** lane <key> (<prompt id>)
- **Status:** open
- **Why:** <the concrete problem, not "it would be nicer">
- **Proposed signature:** `func foo(bar: Baz) -> Qux`
- **Fallback used meanwhile:** <what the lane does today>
- **Blocks:** <nothing | prompt id | which feature>
- **Blast radius:** <which lanes must change call sites>
```

Rules for the integrator:

1. Resolve **all** open CRs in one commit; never let two half-applied signature changes coexist.
2. Update the contract skill (signature + version), every call site, and the CR status together.
3. A CR that would change more than two lanes is a design smell — prefer a new method over a changed
   one, and prefer a local workaround over both.
4. Rejected CRs stay in the file with a one-line reason. Deleted rejections get re-proposed.

---

## Open

_None yet._

---

## Resolved

_None yet._
