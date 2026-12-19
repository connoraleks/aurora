# Club hub: iPhone app screenshots

Built from `claude/project-thread-0dv6sz`, Debug, iOS 27.2 simulators, Night, sample data only (the sample reader is a member, not an admin).
The `club-more`, unfolded and `club-rows*` pictures are from `b0a2cde`; the rest are from `4082510`, whose only iPhone difference is the Wishlists row's old words ("0 lists brought").
Never merge this branch: it only holds pictures.

Opened with `-layoutHarness showcase-club -showcaseTheme night`, plus the script named below.

| Picture | What it shows |
| --- | --- |
| `iphone-17/club`, `duo-folded/club`, `duo-unfolded-upright/club`, `duo-unfolded-sideways/club` | Club page, top |
| `club-more` | Club page, scrolled (`-showcaseScript club-more`) |
| `club-books` | Books page (`-showcaseScript club-books`) |
| `club-books-more` | Books page, scrolled (`-showcaseScript club-books-more`; on iPhone 17 scrolled by hand) |
| `club-people` | People page (`-showcaseScript club-people`) |
| `iphone-17/club-menu` | The ••• menu open, as a member sees it |
| `duo-folded-largest-text/` | Folded Duo at the largest accessibility text size: top, scrolled, the vote row (its status is cut off), and the rows after it |
