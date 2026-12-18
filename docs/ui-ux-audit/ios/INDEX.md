# Book Worms iPhone app: screenshots for the UI/UX audit

Built from `origin/main` at `58c13b15b6ab9dae7efbdcd47d5bfcda2b44707d` (Debug, simulator). Sample data only, nobody signed in. Never merge this branch.

Simulators: iPhone 17 (iOS 27.2, 24B8117), iPad Pro 13-inch M5 (iOS 27.2, 24B8117), iPhone Duo (iOS 27.2, 24B91016s). System appearance is light and text size is the default (Large) unless the line says otherwise. Images are full pixel size, JPEG quality 80.

Book covers are the app's own generated ones: the sample data has no cover art unless `-showcaseCovers` is in the flags.

## Seen live

- **Harness mode `welcome` crashes at launch** (iPhone 17, Duo folded, iPad): `No Observable object of type DeepLinks found`. `LayoutHarnessView` doesn't pass `DeepLinks` to `WelcomeView`; the real app does. `-showcaseScript welcome-friend` runs on that mode, so it crashes too.
- **Reader, Night app theme, reader colour on Auto, phone in light mode:** the page opens white on iPhone 17 and black on the folded Duo. Same result 4 launches out of 4 on each.

## Files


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
