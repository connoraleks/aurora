# Batch B: Continue reading first on Home (PR 342)

Built from `claude/ui-audit-b-home` at `3c0d677` (Debug, iOS 27.2 simulators, sample data). Never merge this branch.

The whole of Home fits on one iPad screen, so there are no iPad scroll shots. Half open like a book, the scroll script moves only the left side.

## iPhone 17

- [home-largest-text-scroll-2.jpg](iphone-17/home-largest-text-scroll-2.jpg): `-layoutHarness showcase-home -showcaseTheme night -showcaseScript book-more (text size AX5)`
- [home-largest-text.jpg](iphone-17/home-largest-text.jpg): `-layoutHarness showcase-home -showcaseTheme night (text size AX5)`
- [home-least.jpg](iphone-17/home-least.jpg): `-layoutHarness showcase-home -showcaseTheme night -showcaseHome nostats,noclubs,noalmost,onebook`
- [home-loading.jpg](iphone-17/home-loading.jpg): `-layoutHarness showcase-home -showcaseTheme night -showcaseLatency 8000,8000`
- [home-nostats.jpg](iphone-17/home-nostats.jpg): `-layoutHarness showcase-home -showcaseTheme night -showcaseHome nostats`
- [home-scroll-2.jpg](iphone-17/home-scroll-2.jpg): `-layoutHarness showcase-home -showcaseTheme night -showcaseScript book-more`
- [home-scroll-end.jpg](iphone-17/home-scroll-end.jpg): `-layoutHarness showcase-home -showcaseTheme night -showcaseScript book-end`
- [home-update-notice.jpg](iphone-17/home-update-notice.jpg): `-layoutHarness showcase-home -showcaseTheme night -showcaseUpdate appstore`
- [home.jpg](iphone-17/home.jpg): `-layoutHarness showcase-home -showcaseTheme night`
- [library-loading.jpg](iphone-17/library-loading.jpg): `-layoutHarness showcase-library -showcaseTheme night -showcaseLatency 8000,8000`

## iPhone Duo, folded

- [home-largest-text-scroll-2.jpg](duo-folded/home-largest-text-scroll-2.jpg): `-layoutHarness showcase-home -showcaseTheme night -showcaseScript book-more (text size AX5)`
- [home-largest-text.jpg](duo-folded/home-largest-text.jpg): `-layoutHarness showcase-home -showcaseTheme night (text size AX5)`
- [home-least.jpg](duo-folded/home-least.jpg): `-layoutHarness showcase-home -showcaseTheme night -showcaseHome nostats,noclubs,noalmost,onebook`
- [home-loading.jpg](duo-folded/home-loading.jpg): `-layoutHarness showcase-home -showcaseTheme night -showcaseLatency 8000,8000`
- [home-nostats.jpg](duo-folded/home-nostats.jpg): `-layoutHarness showcase-home -showcaseTheme night -showcaseHome nostats`
- [home-scroll-2.jpg](duo-folded/home-scroll-2.jpg): `-layoutHarness showcase-home -showcaseTheme night -showcaseScript book-more`
- [home-scroll-end.jpg](duo-folded/home-scroll-end.jpg): `-layoutHarness showcase-home -showcaseTheme night -showcaseScript book-end`
- [home-update-notice.jpg](duo-folded/home-update-notice.jpg): `-layoutHarness showcase-home -showcaseTheme night -showcaseUpdate appstore`
- [home.jpg](duo-folded/home.jpg): `-layoutHarness showcase-home -showcaseTheme night`
- [library-loading.jpg](duo-folded/library-loading.jpg): `-layoutHarness showcase-library -showcaseTheme night -showcaseLatency 8000,8000`

## iPhone Duo, unfolded upright

- [home-scroll-2.jpg](duo-unfolded-upright/home-scroll-2.jpg): `-layoutHarness showcase-home -showcaseTheme night -showcaseScript book-more`
- [home-scroll-end.jpg](duo-unfolded-upright/home-scroll-end.jpg): `-layoutHarness showcase-home -showcaseTheme night -showcaseScript book-end`
- [home.jpg](duo-unfolded-upright/home.jpg): `-layoutHarness showcase-home -showcaseTheme night`

## iPhone Duo, unfolded sideways

- [home-scroll-2.jpg](duo-unfolded-sideways/home-scroll-2.jpg): `-layoutHarness showcase-home -showcaseTheme night -showcaseScript book-more`
- [home-scroll-end.jpg](duo-unfolded-sideways/home-scroll-end.jpg): `-layoutHarness showcase-home -showcaseTheme night -showcaseScript book-end`
- [home.jpg](duo-unfolded-sideways/home.jpg): `-layoutHarness showcase-home -showcaseTheme night`

## iPhone Duo, half open 130 degrees, like a book

- [home-scroll-end.jpg](duo-halfopen-book/home-scroll-end.jpg): `-layoutHarness showcase-home -showcaseTheme night -showcaseScript book-end`
- [home.jpg](duo-halfopen-book/home.jpg): `-layoutHarness showcase-home -showcaseTheme night`

## iPhone Duo, half open 130 degrees, like a laptop

- [home-scroll-2.jpg](duo-halfopen-laptop/home-scroll-2.jpg): `-layoutHarness showcase-home -showcaseTheme night -showcaseScript book-more`
- [home-scroll-end.jpg](duo-halfopen-laptop/home-scroll-end.jpg): `-layoutHarness showcase-home -showcaseTheme night -showcaseScript book-end`
- [home.jpg](duo-halfopen-laptop/home.jpg): `-layoutHarness showcase-home -showcaseTheme night`

## iPad Pro 13-inch (M5), upright

- [home.jpg](ipad-pro-13/home.jpg): `-layoutHarness showcase-home -showcaseTheme night`
