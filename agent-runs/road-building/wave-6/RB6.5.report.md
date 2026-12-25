# RB6.5 H — Make turns and phases readable

- `JunctionOverlay` shows Auto/Priority/Signal/Roundabout first, local arrow labels per movement with dimmed off-state, main/yield labels, per-movement turn toggles, ordered phase strip, play-through preview with text "[now]" marker, conflict warning, ring footprint/cost and keyboard focus walk. Mounted by `HUDRoot.get_junction_overlay()`; reads snapshots only.
- Checks: `tests/test_rb6_5_h.gd` 25/0; RB6 board 5 screenshots exit 0. NOT RUN: manual visual check skipped; no 3D junction diagram overlay drawn in world space.
