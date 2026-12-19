# Batch D pictures (long pages)

Built from `claude/ui-audit-d-long-pages` at `9154f10`, Debug, iOS 27.2 simulators, sample data only.
Never merge this branch: it only holds pictures.

Folders: `iphone-17`, `duo-folded`, `duo-unfolded-sideways`, each with `night` (and `paper` on iPhone).

| Picture | How it was made |
| --- | --- |
| `customize` | `-layoutHarness customize -aurora.theme night` (or `paper`) |
| `customize-<step>` | the same, plus `-customizeScrollTo <step>` |
| `customize-theme-changed`, `customize-list-after-theme` | Theme step after tapping Meadow, then the list after Back |
| `customize-lost-change-after-back` | whole app: Customize, Theme, Meadow, Back. The list says Book Worms again and Save is off |
| `profile`, `profile-usual` | `-layoutHarness profile`, without and with `-profileOrder usual` |
| `profile-bookcase-empty` | `-layoutHarness profile`, scrolled: this sample has no books |
| `showcase-profile` | `-layoutHarness showcase-profile -showcaseTheme night` |
| `profile-top`, `profile-bookcase-top`, `-folded`, `-open` | `showcase-profile` plus `-showcaseBooks 30`, scrolled, before and after See all |
| `...-oak` | the same plus `-showcaseShelf oak` (`usual-books`: without the 30 extra books) |
| `recheck-customize-two-changes-kept` | `fba099d`: the list after changing Theme, then Favorites, going Back each time |
| `recheck-bookcase-folded-oak` | `fba099d`: oak boards at full width while folded (iPhone 17 and folded Duo) |

`tested-fixes.patch` holds two small fixes tried on simulators only. Both are on the branch since `fba099d`.
