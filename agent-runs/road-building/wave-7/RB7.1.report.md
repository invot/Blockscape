# RB7.1 C — Isolated traffic trial lifecycle

- `TrafficTrial` runs fixed-step simulations on copied graphs. ToolService owns the trial session with stale checks against graph and draft identity (including changed draft requests), replay, fast toggle, restore best, guarded apply and exit. Live graph, treasury and live traffic stay untouched.
- Checks: `tests/test_rb7_1_c.gd` 31/0; RB7 board exit 0 with 3 PNGs and windowed.txt.
- NOT RUN: worker thread offloading (runs are synchronous, small and bounded); manual browser visual check.
