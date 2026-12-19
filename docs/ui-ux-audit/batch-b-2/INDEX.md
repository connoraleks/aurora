# Batch B, second round of pictures (PR 342)

Built from `claude/ui-audit-b-home` at `502c773`, Debug, iOS 27.2 simulators, sample data only.
Never merge this branch: it only holds pictures.

Folders: `iphone-17`, `duo-folded`, `duo-unfolded-sideways` (update notice only).

| Picture | Launch flags |
| --- | --- |
| `home` | `-layoutHarness showcase-home -showcaseTheme night` |
| `home-update-notice` | the same, plus `-showcaseUpdate appstore` |
| `home-update-notice-testflight` | the same, plus `-showcaseUpdate testflight` |
| `home-largest-text` | as `home`, with the simulator's text size at accessibility-extra-extra-extra-large |
| `library-loading` | `-layoutHarness showcase-library -showcaseTheme night -showcaseLatency 8000,8000` |
