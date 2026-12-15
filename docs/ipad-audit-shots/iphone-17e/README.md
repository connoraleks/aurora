# iPhone 17e audit: before and after

iPhone 17e simulator (6.1-inch), reviewer sample account. Every screen looked right at the
default text size. At the largest accessibility text size (AX5) four places broke; the fixes
are on `claude/iphone-17e-audit-fixes`.

| Screen | Before | After |
| --- | --- | --- |
| Home, notifications prompt | `push-before-largest-text.jpg`: the two pills squeeze into circles, "Turn on no…" | `push-after-largest-text.jpg`: stacked, full width, label whole |
| Stats, Daily rings | `rings-before-largest-text.jpg`: legend beside the rings breaks words ("To-day", "pag-es") | `rings-after-largest-text.jpg`: legend under the rings, caption under each label, "Daily goal" under the title |
| Stats, the three tiles | `tiles-before-largest-text.jpg`: "Lon…", "pa…", "bo…" | `tiles-after-largest-text.jpg`: one tile per row |
| Stats, the year figures | `year-before-largest-text.jpg`: "fin-ishe-d", "lis-tene-d" | `year-after-largest-text.jpg`: one figure per row |
| Stats, Goal header | (seen while checking the fix: "Chang/e") | `goal-after-largest-text.jpg`: "Change" under the title |

The same column layout also applies to "Reading time" on Stats, which this account has no data for.
