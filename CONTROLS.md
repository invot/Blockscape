# Controls

The key map is frozen in `skills/11-tools-and-input.md` §8. This page is the player-facing copy.

## Camera

| Input | Action |
|---|---|
| `W` `A` `S` `D` or the arrow keys | Pan across the ground. Pan speed scales with zoom. |
| Mouse at the screen edge | Pan. You can switch this off in settings later. |
| `Q` / `E` | Turn left / right in 45° steps, smoothed |
| Middle mouse drag | Orbit. Pitch stays between 25° and 80°. |
| Right mouse drag | Pan, as an alternative to `WASD` |
| Mouse wheel | Zoom. The camera height stays between 10 m and 350 m. |
| `F` | Frame the current selection |

The camera stays inside the district plus 40 m and never goes below the terrain.

## Modes

| Input | Action |
|---|---|
| `1` | Community mode |
| `2` | Build mode |
| `3` | Data mode |
| `4` | Settings mode (an addition to the `skills/11` §8 map) |
| `Tab` | Cycle to the next mode |
| `B` | Build mode |

## Editing

| Input | Action |
|---|---|
| Left mouse button | Use the active tool |
| Right mouse button | Cancel the stroke, then put the tool away |
| `Esc` | Cancel the stroke, then put the tool away. It also closes an open modal or the grid-increment popover; it does not close the flyout. |
| `Ctrl+Z` | Undo |
| `Ctrl+Shift+Z` or `Ctrl+Y` | Redo |
| `Del` | Demolish the selection. Press it again within 2.5 s to confirm. |
| `G` | Toggle grid snap |
| `R` | Rotate the building ghost +45°. Building placement only. |
| `,` / `.` | Rotate the building ghost −15° / +15°. Building placement only. |
| `Space` | Pause or resume the game clock |
| `F12` | Save a screenshot to `user://shots/` (developer builds only) |

## Notes

- `R`, `,` and `.` rotate the building ghost only while the building tool is active. Other tools
  ignore them.
- `Ctrl+Z` does nothing while a drag is live. Undoing mid-stroke would corrupt the command's
  before/after snapshot.
- `Esc` during a drag leaves nothing half-built and charges nothing.
- The tool options bar shows the active tool's options and cost preview. It sits above the bottom
  bar and clears the flyout when the flyout is open.
- A road, parcel or building can be inspected with a left click when no tool is active. A walking
  citizen cannot be clicked yet.
