# iPhone widgets

Aurora ships these widgets in the `AuroraWidgets` extension (`ios/AuroraWidgets`):

| Widget | Sizes | Shows | Tap opens |
|---|---|---|---|
| Continue reading | Small, Medium, Large, Lock Screen inline + rectangular | Cover, %, time left, finish estimate; Large adds "Also reading". Long-press → Edit Widget to pin one book. | The book (the reader if the file is on the phone, else its page) |
| Book and stats | Small, Medium, Large, Lock Screen inline + rectangular | Cover, title and % next to the streak, this week's pages or listening time, and the yearly goal as a count (a percent when the goal is in pages or hours); Large adds a bar for each of the last seven days. For looking only: no buttons. Long-press → Edit Widget to pin one book. | The book; the stats open Stats on Medium and Large |
| Bookshelf | Medium, Large | This year's finished books as spines drawn by the same rules as the Library's Spines view (its cover's colors, its genre's lettering and binding, as thick as it is long, a series matching), the current book leaning at the end and outlines for the rest of the goal. Long-press → Edit Widget for the settings below | Library |
| Cover | Small, Medium, Large, and the tall size on an unfolded iPhone Duo | Large and the tall size: the whole cover, uncut whatever its shape, over its own art blurred. Small and Medium: the top of the art, edge to edge. Both melt into a panel with where you are, Continue and +. Long-press → Edit Widget for the book, the + steps and Colors (your app theme, or the cover's own) | Continue opens the book; the rest opens Home |
| Today's rings | Small, Lock Screen circular + rectangular | Today, this week and streak rings. Long-press → Edit Widget for the background | Stats |
| Reading goal | Small, Lock Screen circular | Yearly goal ring + streak. Long-press → Edit Widget for the background | Stats |
| Reading streak | Lock Screen circular + inline | Streak days; "read today" when it's at risk | Stats |

Book and stats (and the Bookshelf) at every size and state, drawn from the widget's own code by
`ios/scripts/render-widgets.sh` (large iPhone, then the smallest):
[large](widgets/book-stats-large-phone.jpg), [small](widgets/book-stats-small-phone.jpg).
Run the script again after changing the widget and replace the two images.

The bookshelf's spines come from `ios/Shared/Spines.swift` (the rules the Library and the website share)
and `ios/Shared/WidgetSpines.swift` (fitting them on a shelf half as tall), and are drawn with the Library's parts
(`ios/Shared/SpineFace.swift`). The spine typefaces live in
`ios/Aurora/Resources/Fonts` and are members of the widget extension too, listed in its `UIAppFonts`:
a new face needs both.

A background that several widgets offer has the same name on each (Smoked glass, Night glow, Your book's cover,
Your book's cover, muted, My app theme); `src/design/widget-names.test.ts` checks it. Side by side, drawn by the
same script with the light iOS lays over them: [following your theme](widgets/themes-follow.jpg),
[the shared backgrounds](widgets/themes-choices.jpg), [as first added](widgets/themes-defaults.jpg).

My app theme is the app's own page on every widget (Connor, 2026-12-25). `WidgetThemeSync` works it out in the app:
a color you picked is painted as `ShelfWall.painted` paints it, with light or dark words by the color alone, and a
ready-made theme has the colors its page has on Night. Every widget draws it as the same plain wall, top to bottom
(`WidgetAppTheme.wall`), so any two match side by side. Words read at 4.5:1 and bars, rings and symbols at 3:1 with
iOS's light on (`WidgetThemeTests`). A widget takes its ink, tiles and accent from `widgetPalette`, set by
`widgetColors`, which goes back to cream where iOS doesn't draw the background (StandBy, the Lock Screen).
Never write `WidgetTheme.ink` in a widget that offers My app theme. Today's rings and Reading goal had no settings
before; their default, Black, is how they always looked.

## The Bookshelf's settings

`ios/AuroraWidgets/ShelfWidgetSettings.swift` holds what Edit Widget offers; every default is how the
widget looked before the setting existed, so a widget already on a Home Screen never changes by itself.

| Setting | Choices |
|---|---|
| Books | Finished this year, All the books I've read, My favorites (4.5 or 5 stars), Reading now, Want to read, or any of the reader's own shelves |
| Order | Shelf order, Newest finished first, Author, Series, Title, Color |
| Show | Spines or Covers |
| Shelf | Walnut, Oak, White, Black, My app theme's main color, My app theme's accent, Blush, Mustard yellow, Terracotta, Sage green, Midnight blue, Burgundy, Plum, Glass, No shelf, and four older glass looks (night glow, your book's cover, the same muted, my app theme) |
| Background | Match the shelf, eleven plain colors, My app theme's accent, Smoked glass, Night glow, Your book's cover, Your book's cover, muted, My app theme |
| Custom title, Show title, Show book count | The heading over the shelf |
| Outline books left in your goal | The dashed outlines on the year's shelf |

Previews: [settings](widgets/bookshelf-settings-large-phone.jpg), [shelves](widgets/bookshelf-looks-large-phone.jpg),
[backgrounds](widgets/bookshelf-backgrounds-large-phone.jpg),
[theme colors](widgets/bookshelf-theme-large-phone.jpg).

- Shelf used to be one Style (or Look) that set the background too. Its parameter is still `style`, and
  the four other glass styles stay in `ShelfStyle`, last in the list, for the widgets set to them: Match the
  shelf gives them the background they had. Don't hide them with an options provider: iOS then stores the
  setting another way, and widgets already set lose their look on the update.
- The theme's main color (a custom backdrop's color, or a preset's first) and accent reach the widget as
  picked in `WidgetAppTheme`, which the app rewrites when the theme changes. The shelf is painted with them.
  Match the shelf puts the main color on the accent, the accent on My app theme, and mustard and terracotta on cream.
- Background has no main color of its own: it was removed because a ready-made theme's color as picked is much
  paler than its page and didn't match the Cover (Connor, 2026-12-26). A widget set to it has `themeMain` saved.
  On iOS 27 `ShelfBackground.init(rawValue:)` reads that as My app theme, until the widget is next edited: Edit
  Widget says Match the shelf, and saves that. iOS 17 goes to Match the shelf at once (both tried on a simulator).
  No case can be taken out of an AppEnum without this, and one can't be hidden either: the build stops unless
  `caseDisplayRepresentations` names every case.
- `ShelfWall.painted` picks dark or cream ink for any color.
- The Cover widget's panel on My theme is the app's page (`WidgetAppTheme.wall`), as on every other widget, with
  cream or dark words by the color ([previews](widgets/cover-my-theme.jpg)).
- iOS lays a soft light over a widget's background on the Home Screen and not over what's drawn in front of it
  (about 12% white at the top of the tile, 5% at the foot; measured on an iPhone Duo). So the Cover's wall is drawn in
  `CoverWidgetBackground`, not behind the words, and wall contrast is checked with that light on
  (`ShelfWall.sheen`). The preview script doesn't draw it: compare colors on a real Home Screen.
- The heading's ink follows the background. A new plain color goes in `ShelfWall.all`, whose contrast is tested.
- The app writes every shelf into the snapshot (`shelves`, up to 72 books each, over one shared list,
  `shelfBooks`), so picking another one in Edit Widget works without opening the app.
  `ios/Shared/WidgetShelves.swift` has the shelves, the orders and how covers fit.
- Small covers (`…-260.jpg`) are saved after the snapshot. Until a book's cover is there, its title on
  its spine's color stands in.
- When not every book fits, finished shelves keep the latest finished and the others keep the start of
  the reader's order. The chosen order then arranges the books that stayed.
- Keep the kind `YearShelf` and the intent's name `ShelfStyleIntent`: renaming either resets the
  widgets people already have.

Research, mockups and what comes next (book club, log progress, extra-large dashboard):
project files `aurora/widgets/`.

## How the data gets there

The widgets never sign in or use the network. After every shelf/stats load, and when the app goes
to the background, the app (`Aurora/Widgets/WidgetSync.swift`) writes `widget-snapshot.json` and
small cover JPEGs to the shared App Group, then calls `WidgetCenter.reloadAllTimelines()` if anything
changed. The widget model and store live in `ios/Shared/`, compiled into both targets.

Timelines hold an entry for now and for the next two midnights, because the streak and the
"Done by Saturday" copy change at midnight. Everything else changes only when the app writes.

Links: `aurora://book/<book id>`, `aurora://stats`, `aurora://home` (routed by `DeepLinks`).

## Turning them on (paid Apple Developer team)

App Groups need a paid team, so they're opt-in like Sign in with Apple. On a free Personal Team the
app and widget still build and install; the widgets just say "Open Aurora to see your reading here".

Once the paid account is active, add to `ios/Config/Secrets.xcconfig`:

```
AURORA_ENTITLEMENTS = Aurora/Aurora.entitlements
AURORA_APP_GROUP = group.com.connoraleks.aurora
AURORA_WIDGET_ENTITLEMENTS = AuroraWidgets/AuroraWidgets.entitlements
```

then build (Secrets.xcconfig is read at build time, no project regeneration needed). Automatic signing registers the group and the
`com.connoraleks.aurora.widgets` App ID. Open the app once (signed in) so it writes the first
snapshot, then add the widgets from the Home Screen.

## Testing tips

- Xcode previews: open `ContinueReadingWidget.swift`, `BookStatsWidget.swift` or `GoalWidgets.swift`; previews use sample data.
- Turn on Settings → Developer → WidgetKit Developer Mode on the phone to lift reload limits.
- Check tinted and clear Home Screen styles: covers stay in color, the background turns to glass.
- iPhone Duo: check both folded and unfolded Home Screens.
