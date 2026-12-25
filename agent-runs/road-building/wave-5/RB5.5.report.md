# RB5.5 P — Community-owned streets and safe round trips

- `community_owned: true` blocks direct lane edits with a revision-route reason; public sections stay editable and undo cleanly.
- Externally owned pieces survive state round trips and unrelated segment removal.
- Checks: `tests/test_rb5_5_p.gd` 12/0. GAP: automatic community ownership lookup from `CommunityRoot`/planner metadata is NOT RUN; the flag is explicit in plan params.
