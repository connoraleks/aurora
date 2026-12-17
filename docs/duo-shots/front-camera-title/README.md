# Reader: running title beside the folded Duo's camera

iPhone Duo simulator (iOS 27.2), DEBUG build of `claude/project-thread-oowsac` at 78b78d1, showcase reader
("The Lantern Keeper", chapter 3 "Weather"). Measured from the screenshots, in points: "ink" is the drawn glyphs.
Expected label frame on the folded screen: x 86-380, y 40-56.

| File | Screen | Running title ink | Text |
|---|---|---|---|
| folded-chapter-title.jpg | folded upright, mid-chapter (page 2 of 3), Night (7299e80) | "3. Weather", x 205-261, y 43-51, rgb 127/127/127 on black, 5.24:1 | first line ink 86pt (line at 80) |
| folded-first-page-book-title.jpg | folded upright, chapter's first page | "The Lantern Keeper", x 181-284, y 43-53 | chapter heading below |
| folded-chapter-title-camera-corner.jpg | as the first, `-showFrontCamera` | x 205-261 | red corner x 392-465, y 0-73 |
| folded-long-book-title-camera-corner.jpg | first page, `-showcaseHome longtitle`, `-showFrontCamera` | "The Lighthouse Keeper's Midnight Masquerade", x 109-355, y 43-53 (fits, no ellipsis needed) | |
| folded-bookmark-and-title.jpg | bookmarked page, controls hidden | x 205-261, y 43-51 | ribbon x 369-381, y 11-32: no overlap |
| folded-controls-shown.jpg | controls shown | covered by the controls' title band, nothing doubled | |
| folded-paper-chapter-title.jpg | Paper theme (7299e80) | x 205-261, y 43-51, rgb 118/118/118 on white, 4.54:1 | |
| folded-sepia-chapter-title.jpg | Sepia theme (7299e80) | x 205-261, y 43-51, rgb 123/105/90 on 250/244/232, 4.78:1 | |
| folded-sideways-no-title.jpg | folded, turned sideways (spread) | none | text ink from 50pt |
| unfolded-sideways-spread.jpg | unfolded sideways 951x669, `-showFrontCamera` | none, no red corner | right page first line ink 51pt (line at 44, as on main) |
| unfolded-upright.jpg | unfolded upright 669x951, `-showFrontCamera`, chapter's first page | none, no red corner | heading "3" ink at 74pt = 44pt margin + the heading's own space (30pt, as folded: 80 -> 110) |

The bookmark ribbon in the two unfolded shots is the bookmark set for folded-bookmark-and-title.jpg (same spread).

## Margin ink contrast (7299e80)

The page number and the running title share one ink (`ReaderTheme.marginInk`). Measured from the strongest
ink pixel of each against the page colour (WCAG ratio). Positions did not move: title ink x 205-261, y 43-51;
page number ink x 218-247, y 643-651, as at 78b78d1.

| Theme | Page | Ink (title and page number) | Ratio | Before (78b78d1) |
|---|---|---|---|---|
| Night | 0/0/0 | 127/127/127 (45% fade) | 5.24:1 | 115/115/115, 4.43:1 |
| Paper | 255/255/255 | 118/118/118 (40% fade) | 4.54:1 | 140/140/140, 3.36:1 |
| Sepia | 250/244/232 | 123/105/90 (20% fade) | 4.78:1 | 2.4:1 by the commit's own figure (not shot) |

Other rows above were taken at 78b78d1 (the ink was lighter there; nothing else changed).
