# Book Worms iPhone app: screenshots for the UI/UX audit

Built from `origin/main` at `58c13b15b6ab9dae7efbdcd47d5bfcda2b44707d` (Debug, simulator). Sample data only, nobody signed in. Never merge this branch.

Simulators: iPhone 17 (iOS 27.2, 24B8117), iPad Pro 13-inch M5 (iOS 27.2, 24B8117), iPhone Duo (iOS 27.2, 24B91016s). System appearance is light and text size is the default (Large) unless the line says otherwise. Images are full pixel size, JPEG quality 80.

Book covers are the app's own generated ones: the sample data has no cover art unless `-showcaseCovers` is in the flags.

## Seen live

Facts only, seen in the simulators. The build is Debug, with the app's own sample data.

- **Harness mode `welcome` crashes at launch** (iPhone 17, Duo folded, iPad): `No Observable object of type DeepLinks found`. `LayoutHarnessView` doesn't pass `DeepLinks` to `WelcomeView`; the real app does. `-showcaseScript welcome-friend` runs on that mode, so it crashes too.
- **Reader, Night app theme, reader colour on Auto:** on iPhone 17 the page opens white. That held on every launch without `-readerChrome 1`: from the harness, from the Continue button on the book page, after a clean install, in single-page mode, and once with the phone itself in dark mode. With `-readerChrome 1` (controls showing from the start) it is black. On the Duo, folded and half open, it was black every time.
- **Settings, iPhone 17, scrolled to the end:** the accessibility tree reports "Delete account…" on top of "Done" at Done's position. A real touch on Done did close the sheet.
- **First load, clean install, data still loading:** Library shows "0 books, 0 read" with no loading sign. Home greets "Good evening, reader." with only "Arrange Home" below it.
- **Longer menus, folded Duo:** the book page's "..." menu is cut off after "Share" and Library's view menu after "Order inside"; the rest is reached by scrolling the menu. On iPhone 17 the view menu is cut off after "Covers".

Caused by the sample data, not by the app:

- `more/notifications-unread`: the bell and the Social tab report 5 unread while the list says "Nothing yet". The fixture sets the count but has no notification rows.
- `more/library-discover`: "Couldn't load suggestions". The fixture has no answer for that request.

## Not captured

- **Make it yours onboarding (and the welcome-friend variant):** harness mode `welcome` crashes (see Seen live). The sample profile is already onboarded, so the real flow isn't reachable without a code change or signing in.
- **Notifications list with items, Discover with suggestions, add-a-book search results:** no sample data. The empty or error states are captured for the first two, and the search sheet before typing for the third.
- **Empty Library and empty Social friends list:** no sample data for them.
- **Batch 4 screens (Settings, menus, sheets) on iPad and unfolded Duo:** captured on iPhone 17 and folded Duo only.

## Files


### duo-folded/more

- [add-book-search.jpg](duo-folded/more/add-book-search.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-library -showcaseTheme night, then tap + and Find a book to track`
- [arrange-home.jpg](duo-folded/more/arrange-home.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-home -showcaseScript book-end -showcaseTheme night, then tap Arrange Home`
- [book-menu.jpg](duo-folded/more/book-menu.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-book -showcaseTheme night, then tap the ... button`
- [comic-page.jpg](duo-folded/more/comic-page.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness comic -comicPanelView 0 (sample comic drawn for this capture)`
- [comic-panel-view.jpg](duo-folded/more/comic-panel-view.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness comic -comicPanelView 1 (sample comic drawn for this capture)`
- [customize-arrange.jpg](duo-folded/more/customize-arrange.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness customize -customizeScrollTo arrange`
- [customize-favorites.jpg](duo-folded/more/customize-favorites.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness customize -customizeScrollTo favorites`
- [customize-shelf-look.jpg](duo-folded/more/customize-shelf-look.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness customize -customizeScrollTo shelf-look`
- [customize.jpg](duo-folded/more/customize.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness customize`
- [library-add-menu.jpg](duo-folded/more/library-add-menu.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-library -showcaseTheme night, then tap + (Add)`
- [library-discover.jpg](duo-folded/more/library-discover.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-library -showcaseTheme night, then tap Discover`
- [library-view-menu.jpg](duo-folded/more/library-view-menu.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-library -showcaseTheme night, then tap Shelves, arrange and view`
- [notifications-unread.jpg](duo-folded/more/notifications-unread.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-home -showcaseBadges -showcaseTheme night, then tap Notifications`
- [notifications.jpg](duo-folded/more/notifications.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-home -showcaseTheme night, then tap Notifications`
- [profile-showcase.jpg](duo-folded/more/profile-showcase.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness profile`
- [reader-contents.jpg](duo-folded/more/reader-contents.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-reader -showcaseTheme night -readerChrome 1, then tap Contents`
- [reader-controls.jpg](duo-folded/more/reader-controls.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-reader -showcaseTheme night -readerChrome 1`
- [reader-from-continue.jpg](duo-folded/more/reader-from-continue.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-book -showcaseTheme night, then tap Continue`
- [reader-sepia.jpg](duo-folded/more/reader-sepia.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-reader -showcaseTheme night -showcaseReader sepia`
- [reader-settings.jpg](duo-folded/more/reader-settings.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-reader -showcaseTheme night -readerChrome 1, then tap Themes and settings`
- [settings-2.jpg](duo-folded/more/settings-2.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-home -showcaseTheme night, then tap Settings and scroll down once`
- [settings-3.jpg](duo-folded/more/settings-3.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-home -showcaseTheme night, then tap Settings and scroll well down`
- [settings.jpg](duo-folded/more/settings.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-home -showcaseTheme night, then tap Settings`
- [sign-in.jpg](duo-folded/more/sign-in.jpg): iPhone Duo, folded (hinge closed). `no flags (built app pointed at a dummy server address)`
- [you-badges-avatar.jpg](duo-folded/more/you-badges-avatar.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-you -showcaseTheme night -showcaseBadges -showcaseAvatar`

### duo-folded/night

- [book-end.jpg](duo-folded/night/book-end.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-book -showcaseScript book-end -showcaseTheme night`
- [book-finished.jpg](duo-folded/night/book-finished.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-book-finished -showcaseTheme night`
- [book-log.jpg](duo-folded/night/book-log.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-book -showcaseScript book-log -showcaseTheme night`
- [book-more.jpg](duo-folded/night/book-more.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-book -showcaseScript book-more -showcaseTheme night`
- [book-new.jpg](duo-folded/night/book-new.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-book-new -showcaseTheme night`
- [book-readers.jpg](duo-folded/night/book-readers.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-book -showcaseScript book-readers -showcaseTheme night`
- [book-shelves.jpg](duo-folded/night/book-shelves.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-book -showcaseScript book-shelves -showcaseTheme night`
- [book.jpg](duo-folded/night/book.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-book -showcaseTheme night`
- [club-more.jpg](duo-folded/night/club-more.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-club -showcaseScript club-more -showcaseTheme night`
- [club.jpg](duo-folded/night/club.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-club -showcaseTheme night`
- [discussion-more.jpg](duo-folded/night/discussion-more.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-discussion -showcaseScript discussion-more -showcaseTheme night`
- [discussion.jpg](duo-folded/night/discussion.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-discussion -showcaseTheme night`
- [friends.jpg](duo-folded/night/friends.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-friends -showcaseTheme night`
- [home-invite.jpg](duo-folded/night/home-invite.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-home -showcaseHome invite,noclubs -showcaseScript home-invite -showcaseTheme night`
- [home.jpg](duo-folded/night/home.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-home -showcaseTheme night`
- [library.jpg](duo-folded/night/library.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-library -showcaseTheme night`
- [log.jpg](duo-folded/night/log.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-log -showcaseTheme night`
- [profile.jpg](duo-folded/night/profile.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-profile -showcaseTheme night`
- [reader.jpg](duo-folded/night/reader.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-reader -showcaseTheme night`
- [social.jpg](duo-folded/night/social.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-social -showcaseTheme night`
- [stats.jpg](duo-folded/night/stats.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-stats -showcaseTheme night`
- [you.jpg](duo-folded/night/you.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-you -showcaseTheme night`

### duo-folded/paper

- [book.jpg](duo-folded/paper/book.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-book -showcaseTheme paper`
- [club.jpg](duo-folded/paper/club.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-club -showcaseTheme paper`
- [discussion.jpg](duo-folded/paper/discussion.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-discussion -showcaseTheme paper`
- [home.jpg](duo-folded/paper/home.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-home -showcaseTheme paper`
- [library.jpg](duo-folded/paper/library.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-library -showcaseTheme paper`
- [social.jpg](duo-folded/paper/social.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-social -showcaseTheme paper`
- [stats.jpg](duo-folded/paper/stats.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-stats -showcaseTheme paper`
- [you.jpg](duo-folded/paper/you.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-you -showcaseTheme paper`

### duo-folded/states

- [book-longtitle.jpg](duo-folded/states/book-longtitle.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-book -showcaseTheme night -showcaseHome longtitle`
- [home-covers.jpg](duo-folded/states/home-covers.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-home -showcaseTheme night -showcaseCovers`
- [home-longtitle.jpg](duo-folded/states/home-longtitle.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-home -showcaseTheme night -showcaseHome longtitle`
- [home-update-notice.jpg](duo-folded/states/home-update-notice.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-home -showcaseTheme night -showcaseUpdate appstore`
- [library-covers.jpg](duo-folded/states/library-covers.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-library -showcaseTheme night -showcaseCovers`
- [social-noclubs.jpg](duo-folded/states/social-noclubs.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-social -showcaseTheme night -showcaseHome noclubs`

### duo-folded/text-ax-large

- [book.jpg](duo-folded/text-ax-large/book.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-book -showcaseTheme night`
- [club.jpg](duo-folded/text-ax-large/club.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-club -showcaseTheme night`
- [home.jpg](duo-folded/text-ax-large/home.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-home -showcaseTheme night`
- [library.jpg](duo-folded/text-ax-large/library.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-library -showcaseTheme night`
- [log.jpg](duo-folded/text-ax-large/log.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-log -showcaseTheme night`

### duo-folded/text-xxxl

- [book.jpg](duo-folded/text-xxxl/book.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-book -showcaseTheme night`
- [club.jpg](duo-folded/text-xxxl/club.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-club -showcaseTheme night`
- [home.jpg](duo-folded/text-xxxl/home.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-home -showcaseTheme night`
- [library.jpg](duo-folded/text-xxxl/library.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-library -showcaseTheme night`
- [log.jpg](duo-folded/text-xxxl/log.jpg): iPhone Duo, folded (hinge closed). `-layoutHarness showcase-log -showcaseTheme night`

### duo-halfopen-book/night

- [book.jpg](duo-halfopen-book/night/book.jpg): iPhone Duo, half open 130 degrees, held like a book. `-layoutHarness showcase-book -showcaseTheme night`
- [home.jpg](duo-halfopen-book/night/home.jpg): iPhone Duo, half open 130 degrees, held like a book. `-layoutHarness showcase-home -showcaseTheme night`
- [library.jpg](duo-halfopen-book/night/library.jpg): iPhone Duo, half open 130 degrees, held like a book. `-layoutHarness showcase-library -showcaseTheme night`
- [reader.jpg](duo-halfopen-book/night/reader.jpg): iPhone Duo, half open 130 degrees, held like a book. `-layoutHarness showcase-reader -showcaseTheme night`
- [social.jpg](duo-halfopen-book/night/social.jpg): iPhone Duo, half open 130 degrees, held like a book. `-layoutHarness showcase-social -showcaseTheme night`

### duo-halfopen-laptop/night

- [book.jpg](duo-halfopen-laptop/night/book.jpg): iPhone Duo, half open 130 degrees, propped like a laptop. `-layoutHarness showcase-book -showcaseTheme night`
- [home.jpg](duo-halfopen-laptop/night/home.jpg): iPhone Duo, half open 130 degrees, propped like a laptop. `-layoutHarness showcase-home -showcaseTheme night`
- [library.jpg](duo-halfopen-laptop/night/library.jpg): iPhone Duo, half open 130 degrees, propped like a laptop. `-layoutHarness showcase-library -showcaseTheme night`
- [reader.jpg](duo-halfopen-laptop/night/reader.jpg): iPhone Duo, half open 130 degrees, propped like a laptop. `-layoutHarness showcase-reader -showcaseTheme night`
- [social.jpg](duo-halfopen-laptop/night/social.jpg): iPhone Duo, half open 130 degrees, propped like a laptop. `-layoutHarness showcase-social -showcaseTheme night`

### duo-unfolded-sideways/night

- [book.jpg](duo-unfolded-sideways/night/book.jpg): iPhone Duo, unfolded flat, sideways. `-layoutHarness showcase-book -showcaseTheme night`
- [club.jpg](duo-unfolded-sideways/night/club.jpg): iPhone Duo, unfolded flat, sideways. `-layoutHarness showcase-club -showcaseTheme night`
- [discussion.jpg](duo-unfolded-sideways/night/discussion.jpg): iPhone Duo, unfolded flat, sideways. `-layoutHarness showcase-discussion -showcaseTheme night`
- [home.jpg](duo-unfolded-sideways/night/home.jpg): iPhone Duo, unfolded flat, sideways. `-layoutHarness showcase-home -showcaseTheme night`
- [library.jpg](duo-unfolded-sideways/night/library.jpg): iPhone Duo, unfolded flat, sideways. `-layoutHarness showcase-library -showcaseTheme night`
- [social.jpg](duo-unfolded-sideways/night/social.jpg): iPhone Duo, unfolded flat, sideways. `-layoutHarness showcase-social -showcaseTheme night`
- [stats.jpg](duo-unfolded-sideways/night/stats.jpg): iPhone Duo, unfolded flat, sideways. `-layoutHarness showcase-stats -showcaseTheme night`
- [you.jpg](duo-unfolded-sideways/night/you.jpg): iPhone Duo, unfolded flat, sideways. `-layoutHarness showcase-you -showcaseTheme night`

### duo-unfolded-upright/night

- [book.jpg](duo-unfolded-upright/night/book.jpg): iPhone Duo, unfolded flat, upright. `-layoutHarness showcase-book -showcaseTheme night`
- [club.jpg](duo-unfolded-upright/night/club.jpg): iPhone Duo, unfolded flat, upright. `-layoutHarness showcase-club -showcaseTheme night`
- [discussion.jpg](duo-unfolded-upright/night/discussion.jpg): iPhone Duo, unfolded flat, upright. `-layoutHarness showcase-discussion -showcaseTheme night`
- [home.jpg](duo-unfolded-upright/night/home.jpg): iPhone Duo, unfolded flat, upright. `-layoutHarness showcase-home -showcaseTheme night`
- [library.jpg](duo-unfolded-upright/night/library.jpg): iPhone Duo, unfolded flat, upright. `-layoutHarness showcase-library -showcaseTheme night`
- [social.jpg](duo-unfolded-upright/night/social.jpg): iPhone Duo, unfolded flat, upright. `-layoutHarness showcase-social -showcaseTheme night`
- [stats.jpg](duo-unfolded-upright/night/stats.jpg): iPhone Duo, unfolded flat, upright. `-layoutHarness showcase-stats -showcaseTheme night`
- [you.jpg](duo-unfolded-upright/night/you.jpg): iPhone Duo, unfolded flat, upright. `-layoutHarness showcase-you -showcaseTheme night`

### ipad-pro-13/night

- [book.jpg](ipad-pro-13/night/book.jpg): iPad Pro 13-inch (M5), upright. `-layoutHarness showcase-book -showcaseTheme night`
- [club.jpg](ipad-pro-13/night/club.jpg): iPad Pro 13-inch (M5), upright. `-layoutHarness showcase-club -showcaseTheme night`
- [discussion.jpg](ipad-pro-13/night/discussion.jpg): iPad Pro 13-inch (M5), upright. `-layoutHarness showcase-discussion -showcaseTheme night`
- [home.jpg](ipad-pro-13/night/home.jpg): iPad Pro 13-inch (M5), upright. `-layoutHarness showcase-home -showcaseTheme night`
- [library.jpg](ipad-pro-13/night/library.jpg): iPad Pro 13-inch (M5), upright. `-layoutHarness showcase-library -showcaseTheme night`
- [social.jpg](ipad-pro-13/night/social.jpg): iPad Pro 13-inch (M5), upright. `-layoutHarness showcase-social -showcaseTheme night`
- [stats.jpg](ipad-pro-13/night/stats.jpg): iPad Pro 13-inch (M5), upright. `-layoutHarness showcase-stats -showcaseTheme night`
- [you.jpg](ipad-pro-13/night/you.jpg): iPad Pro 13-inch (M5), upright. `-layoutHarness showcase-you -showcaseTheme night`

### iphone-17/more

- [add-book-search.jpg](iphone-17/more/add-book-search.jpg): iPhone 17, upright. `-layoutHarness showcase-library -showcaseTheme night, then tap + and Find a book to track`
- [arrange-home.jpg](iphone-17/more/arrange-home.jpg): iPhone 17, upright. `-layoutHarness showcase-home -showcaseScript book-end -showcaseTheme night, then tap Arrange Home`
- [book-menu.jpg](iphone-17/more/book-menu.jpg): iPhone 17, upright. `-layoutHarness showcase-book -showcaseTheme night, then tap More (the ... button)`
- [comic-page.jpg](iphone-17/more/comic-page.jpg): iPhone 17, upright. `-layoutHarness comic -comicPanelView 0 (sample comic drawn for this capture)`
- [comic-panel-view.jpg](iphone-17/more/comic-panel-view.jpg): iPhone 17, upright. `-layoutHarness comic -comicPanelView 1 (sample comic drawn for this capture)`
- [customize-arrange.jpg](iphone-17/more/customize-arrange.jpg): iPhone 17, upright. `-layoutHarness customize -customizeScrollTo arrange`
- [customize-favorites.jpg](iphone-17/more/customize-favorites.jpg): iPhone 17, upright. `-layoutHarness customize -customizeScrollTo favorites`
- [customize-shelf-look.jpg](iphone-17/more/customize-shelf-look.jpg): iPhone 17, upright. `-layoutHarness customize -customizeScrollTo shelf-look`
- [customize.jpg](iphone-17/more/customize.jpg): iPhone 17, upright. `-layoutHarness customize`
- [library-add-menu.jpg](iphone-17/more/library-add-menu.jpg): iPhone 17, upright. `-layoutHarness showcase-library -showcaseTheme night, then tap + (Add)`
- [library-discover.jpg](iphone-17/more/library-discover.jpg): iPhone 17, upright. `-layoutHarness showcase-library -showcaseTheme night, then tap Discover`
- [library-view-menu.jpg](iphone-17/more/library-view-menu.jpg): iPhone 17, upright. `-layoutHarness showcase-library -showcaseTheme night, then tap Shelves, arrange and view`
- [notifications-unread.jpg](iphone-17/more/notifications-unread.jpg): iPhone 17, upright. `-layoutHarness showcase-home -showcaseBadges -showcaseTheme night, then tap Notifications`
- [notifications.jpg](iphone-17/more/notifications.jpg): iPhone 17, upright. `-layoutHarness showcase-home -showcaseTheme night, then tap Notifications`
- [profile-showcase.jpg](iphone-17/more/profile-showcase.jpg): iPhone 17, upright. `-layoutHarness profile`
- [reader-contents.jpg](iphone-17/more/reader-contents.jpg): iPhone 17, upright. `-layoutHarness showcase-reader -showcaseTheme night -readerChrome 1, then tap Contents`
- [reader-controls.jpg](iphone-17/more/reader-controls.jpg): iPhone 17, upright. `-layoutHarness showcase-reader -showcaseTheme night -readerChrome 1`
- [reader-from-continue.jpg](iphone-17/more/reader-from-continue.jpg): iPhone 17, upright. `-layoutHarness showcase-book -showcaseTheme night, then tap Continue`
- [reader-sepia.jpg](iphone-17/more/reader-sepia.jpg): iPhone 17, upright. `-layoutHarness showcase-reader -showcaseTheme night -showcaseReader sepia`
- [reader-settings.jpg](iphone-17/more/reader-settings.jpg): iPhone 17, upright. `-layoutHarness showcase-reader -showcaseTheme night -readerChrome 1, then tap Themes and settings`
- [settings-2.jpg](iphone-17/more/settings-2.jpg): iPhone 17, upright. `-layoutHarness showcase-home -showcaseTheme night, then tap Settings and scroll down once`
- [settings-3.jpg](iphone-17/more/settings-3.jpg): iPhone 17, upright. `-layoutHarness showcase-home -showcaseTheme night, then tap Settings and scroll well down`
- [settings.jpg](iphone-17/more/settings.jpg): iPhone 17, upright. `-layoutHarness showcase-home -showcaseTheme night, then tap Settings`
- [sign-in.jpg](iphone-17/more/sign-in.jpg): iPhone 17, upright. `no flags (built app pointed at a dummy server address)`
- [you-badges-avatar.jpg](iphone-17/more/you-badges-avatar.jpg): iPhone 17, upright. `-layoutHarness showcase-you -showcaseTheme night -showcaseBadges -showcaseAvatar`

### iphone-17/night

- [book-end.jpg](iphone-17/night/book-end.jpg): iPhone 17, upright. `-layoutHarness showcase-book -showcaseScript book-end -showcaseTheme night`
- [book-finished.jpg](iphone-17/night/book-finished.jpg): iPhone 17, upright. `-layoutHarness showcase-book-finished -showcaseTheme night`
- [book-log.jpg](iphone-17/night/book-log.jpg): iPhone 17, upright. `-layoutHarness showcase-book -showcaseScript book-log -showcaseTheme night`
- [book-more.jpg](iphone-17/night/book-more.jpg): iPhone 17, upright. `-layoutHarness showcase-book -showcaseScript book-more -showcaseTheme night`
- [book-new.jpg](iphone-17/night/book-new.jpg): iPhone 17, upright. `-layoutHarness showcase-book-new -showcaseTheme night`
- [book-readers.jpg](iphone-17/night/book-readers.jpg): iPhone 17, upright. `-layoutHarness showcase-book -showcaseScript book-readers -showcaseTheme night`
- [book-shelves.jpg](iphone-17/night/book-shelves.jpg): iPhone 17, upright. `-layoutHarness showcase-book -showcaseScript book-shelves -showcaseTheme night`
- [book.jpg](iphone-17/night/book.jpg): iPhone 17, upright. `-layoutHarness showcase-book -showcaseTheme night`
- [club-more.jpg](iphone-17/night/club-more.jpg): iPhone 17, upright. `-layoutHarness showcase-club -showcaseScript club-more -showcaseTheme night`
- [club.jpg](iphone-17/night/club.jpg): iPhone 17, upright. `-layoutHarness showcase-club -showcaseTheme night`
- [discussion-more.jpg](iphone-17/night/discussion-more.jpg): iPhone 17, upright. `-layoutHarness showcase-discussion -showcaseScript discussion-more -showcaseTheme night`
- [discussion.jpg](iphone-17/night/discussion.jpg): iPhone 17, upright. `-layoutHarness showcase-discussion -showcaseTheme night`
- [friends.jpg](iphone-17/night/friends.jpg): iPhone 17, upright. `-layoutHarness showcase-friends -showcaseTheme night`
- [home-invite.jpg](iphone-17/night/home-invite.jpg): iPhone 17, upright. `-layoutHarness showcase-home -showcaseHome invite,noclubs -showcaseScript home-invite -showcaseTheme night`
- [home.jpg](iphone-17/night/home.jpg): iPhone 17, upright. `-layoutHarness showcase-home -showcaseTheme night`
- [library.jpg](iphone-17/night/library.jpg): iPhone 17, upright. `-layoutHarness showcase-library -showcaseTheme night`
- [log.jpg](iphone-17/night/log.jpg): iPhone 17, upright. `-layoutHarness showcase-log -showcaseTheme night`
- [profile.jpg](iphone-17/night/profile.jpg): iPhone 17, upright. `-layoutHarness showcase-profile -showcaseTheme night`
- [reader.jpg](iphone-17/night/reader.jpg): iPhone 17, upright. `-layoutHarness showcase-reader -showcaseTheme night`
- [social.jpg](iphone-17/night/social.jpg): iPhone 17, upright. `-layoutHarness showcase-social -showcaseTheme night`
- [stats.jpg](iphone-17/night/stats.jpg): iPhone 17, upright. `-layoutHarness showcase-stats -showcaseTheme night`
- [you.jpg](iphone-17/night/you.jpg): iPhone 17, upright. `-layoutHarness showcase-you -showcaseTheme night`

### iphone-17/paper

- [book.jpg](iphone-17/paper/book.jpg): iPhone 17, upright. `-layoutHarness showcase-book -showcaseTheme paper`
- [club.jpg](iphone-17/paper/club.jpg): iPhone 17, upright. `-layoutHarness showcase-club -showcaseTheme paper`
- [discussion.jpg](iphone-17/paper/discussion.jpg): iPhone 17, upright. `-layoutHarness showcase-discussion -showcaseTheme paper`
- [home.jpg](iphone-17/paper/home.jpg): iPhone 17, upright. `-layoutHarness showcase-home -showcaseTheme paper`
- [library.jpg](iphone-17/paper/library.jpg): iPhone 17, upright. `-layoutHarness showcase-library -showcaseTheme paper`
- [social.jpg](iphone-17/paper/social.jpg): iPhone 17, upright. `-layoutHarness showcase-social -showcaseTheme paper`
- [stats.jpg](iphone-17/paper/stats.jpg): iPhone 17, upright. `-layoutHarness showcase-stats -showcaseTheme paper`
- [you.jpg](iphone-17/paper/you.jpg): iPhone 17, upright. `-layoutHarness showcase-you -showcaseTheme paper`

### iphone-17/states

- [book-longtitle.jpg](iphone-17/states/book-longtitle.jpg): iPhone 17, upright. `-layoutHarness showcase-book -showcaseTheme night -showcaseHome longtitle`
- [home-covers.jpg](iphone-17/states/home-covers.jpg): iPhone 17, upright. `-layoutHarness showcase-home -showcaseTheme night -showcaseCovers`
- [home-end.jpg](iphone-17/states/home-end.jpg): iPhone 17, upright. `-layoutHarness showcase-home -showcaseTheme night -showcaseScript book-end`
- [home-least-end.jpg](iphone-17/states/home-least-end.jpg): iPhone 17, upright. `-layoutHarness showcase-home -showcaseTheme night -showcaseHome nostats,noclubs,noalmost,onebook -showcaseScript book-end`
- [home-least.jpg](iphone-17/states/home-least.jpg): iPhone 17, upright. `-layoutHarness showcase-home -showcaseTheme night -showcaseHome nostats,noclubs,noalmost,onebook (clean install)`
- [home-loading.jpg](iphone-17/states/home-loading.jpg): iPhone 17, upright. `-layoutHarness showcase-home -showcaseTheme night -showcaseLatency 8000,8000 (clean install)`
- [home-longtitle.jpg](iphone-17/states/home-longtitle.jpg): iPhone 17, upright. `-layoutHarness showcase-home -showcaseTheme night -showcaseHome longtitle`
- [home-noclubs-end.jpg](iphone-17/states/home-noclubs-end.jpg): iPhone 17, upright. `-layoutHarness showcase-home -showcaseTheme night -showcaseHome noclubs -showcaseScript book-end`
- [home-nostats-end.jpg](iphone-17/states/home-nostats-end.jpg): iPhone 17, upright. `-layoutHarness showcase-home -showcaseTheme night -showcaseHome nostats -showcaseScript book-end`
- [home-nostats.jpg](iphone-17/states/home-nostats.jpg): iPhone 17, upright. `-layoutHarness showcase-home -showcaseTheme night -showcaseHome nostats (clean install)`
- [home-onebook-end.jpg](iphone-17/states/home-onebook-end.jpg): iPhone 17, upright. `-layoutHarness showcase-home -showcaseTheme night -showcaseHome onebook -showcaseScript book-end`
- [home-update-notice.jpg](iphone-17/states/home-update-notice.jpg): iPhone 17, upright. `-layoutHarness showcase-home -showcaseTheme night -showcaseUpdate appstore`
- [library-covers.jpg](iphone-17/states/library-covers.jpg): iPhone 17, upright. `-layoutHarness showcase-library -showcaseTheme night -showcaseCovers`
- [library-loading.jpg](iphone-17/states/library-loading.jpg): iPhone 17, upright. `-layoutHarness showcase-library -showcaseTheme night -showcaseLatency 8000,8000 (clean install)`
- [social-noclubs.jpg](iphone-17/states/social-noclubs.jpg): iPhone 17, upright. `-layoutHarness showcase-social -showcaseTheme night -showcaseHome noclubs`

### iphone-17/text-ax-large

- [book.jpg](iphone-17/text-ax-large/book.jpg): iPhone 17, upright. `-layoutHarness showcase-book -showcaseTheme night`
- [club.jpg](iphone-17/text-ax-large/club.jpg): iPhone 17, upright. `-layoutHarness showcase-club -showcaseTheme night`
- [home.jpg](iphone-17/text-ax-large/home.jpg): iPhone 17, upright. `-layoutHarness showcase-home -showcaseTheme night`
- [library.jpg](iphone-17/text-ax-large/library.jpg): iPhone 17, upright. `-layoutHarness showcase-library -showcaseTheme night`
- [log.jpg](iphone-17/text-ax-large/log.jpg): iPhone 17, upright. `-layoutHarness showcase-log -showcaseTheme night`

### iphone-17/text-xxxl

- [book.jpg](iphone-17/text-xxxl/book.jpg): iPhone 17, upright. `-layoutHarness showcase-book -showcaseTheme night`
- [club.jpg](iphone-17/text-xxxl/club.jpg): iPhone 17, upright. `-layoutHarness showcase-club -showcaseTheme night`
- [home.jpg](iphone-17/text-xxxl/home.jpg): iPhone 17, upright. `-layoutHarness showcase-home -showcaseTheme night`
- [library.jpg](iphone-17/text-xxxl/library.jpg): iPhone 17, upright. `-layoutHarness showcase-library -showcaseTheme night`
- [log.jpg](iphone-17/text-xxxl/log.jpg): iPhone 17, upright. `-layoutHarness showcase-log -showcaseTheme night`
