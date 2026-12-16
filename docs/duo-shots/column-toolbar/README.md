# Duo side-column toolbar (branch claude/ios-duo-column-toolbar)

Showcase data, iPhone Duo simulator, iOS 27.2. `before/` is main at 3f77d8c; `after/` is 3757948.

- folded-*: folded (466x678 window). Column order after: bell, gear, then the tab's own (at most two).
- *-crowded: DEBUG `-columnToolbarOffset 60` standing in for a Live Activity pushing the column 60pt down.
  The rail's tabs shorten to 47pt (labels kept) to stay 8pt clear.
- folded-library-menu / -shelf-menu: the options menu's Shelves section (Arrange; Edit, Arrange, Delete with a shelf selected).
- folded-library-delete-confirm: Delete still asks first.
- folded-library-add-menu: + no longer repeats Arrange shelves.
- folded-library-select: select mode, unchanged.
- sideways-* (951x669), halfopen-*: plenty of room, the rail stays slim even with the offset.
- upright-*: the Duo unfolded upright, a top bar as on an ordinary iPhone.
