# Reader: the folded iPhone Duo's front camera (PR 303)

Taken on an iPhone Duo simulator (iOS 27.2), DEBUG build of `claude/project-thread-oowsac` at 538fbd0,
showcase reader (`-layoutHarness showcase-reader`). `-showFrontCamera` tints the 74pt corner the reader keeps clear.
Positions are measured from the screenshots, in points; "text" is the ink of the first and last lines.

| File | Screen | First line ink top | Notes |
|---|---|---|---|
| before-folded-upright-text-at-44pt.jpg | folded upright 466x678, app not yet told the phone folds (same layout as before the fix) | 51pt (line at 44pt) | first line runs to x 421, through the camera's corner (392-466, 0-74) |
| folded-upright-camera-corner.jpg | folded upright, `-showFrontCamera` | 86pt (line at 80pt) | red corner x 392-465, y 0-73, top right |
| folded-upright.jpg | folded upright, no tint | 86pt | same layout |
| folded-upright-bookmark-ribbon.jpg | folded upright, bookmarked page, controls hidden | 86pt | ribbon ink x 369-381, 85pt in from the right edge, left of the corner |
| folded-sideways-camera-top-left.jpg | folded, top of phone to the left (678x466 spread) | 50pt | corner top left (0-73); text starts at x 92, clear of it |
| folded-sideways-camera-bottom-right.jpg | folded, top of phone to the right | 50pt | corner bottom right (604-677, 392-465); text ends at x 581, y 405 |
