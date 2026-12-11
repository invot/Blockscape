# Building Creator Wave 4 integration

Wave 4 integrates the Studio exterior tools, construction estimates, template persistence, parcel editing, and the live catalog. The implementation, independent Freebuff reviews, and repairs ran in the Building Creator worktree. Repairs were submitted at Ultra.

## Verification

- Project parse passed with 317 scripts and zero failures.
- The final combined run passed 34,611 assertions. The standalone architecture run passed 576 assertions.
- The normal Main → Studio entry passed the catalog, focus, paint, and 20-story layout checks at 1280 × 720 and 1920 × 1080. The pointer acceptance passed 41 checks.
- A furnished 20-story shell with a roof, opening, paint, exterior detail, and site work saved and reopened through Studio. The reopened blueprint value and estimate matched, and Godot logged no script errors. See BC4.tower-gate.png. The test used synthetic input.
- The Lots repair exercised a protected parcel Move with windowed pointer events and verified one undo restored the outline. The boundary suite also exercises Reshape, plan rollback, refusal without side effects, stale fit, and winding normalization. See BC4.4.fix.report.md.
- Template variants and colorways survived fresh-process Resource reload. The follow-up preserved loose props and their priced value through variant resolution and Studio edits.

## Wave 5 handoff

- BC5.1 owns the exact district charge and the outer command. Use the Wave 4 boundary handoff in CR-056, with current fit and target-specific acknowledgements. Preserve authored site amounts and new site fees without counting any charge twice.
- BC5.2 owns the reversible RoadService adapter approved in CR-057. Keep all existing road calls and topology stable.
- BC5.3 consumes templates and the strict lot policy. Protect manual placements.
- BC5.4 consumes resolved assembly groups. Godot can change dictionary insertion order during Resource reload. The old string-based blueprint hash differed for an equal reloaded value in the tower probe. Use a canonical value key for the runtime cache and verify equivalent values share it.
- BC5.5 owns the first stock creator templates and finish assets. Templates UI mounting is in Wave 6.
