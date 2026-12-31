# Android: Theme and colors (part 1b) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** "Theme and colors" in Settings and Search opens one sheet where you pick Night or Paper, a ready-made theme or your own colors, your cards, the cover glow, your heading font and your theme book, and the whole app wears it once it's saved.

**Architecture:** What there is to pick, and its words, is plain Kotlin in `rules` (`ThemeChoices`), checked against the website's answers. `ThemeModel` loads your theme fresh, saves only the columns you changed, and hands what the account now has to `AppThemeStore`, which dresses the app. The sheet keeps a draft that outlives a turned phone and wears the picked mode before you save. The color picker is ours, because Android has none.

**Tech Stack:** Kotlin, Jetpack Compose, supabase-kt, Robolectric and Roborazzi, UiAutomator.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md` (part 1, "Theme and colors"). The iPhone app is the second authority: `ios/Aurora/Friends/ProfileSpaceViews.swift` (`stepSections(.theme)`), `ThemeChoices.swift`.

Part 1 is three pull requests: 1a Settings (624), **1b this**, 1c What's new, newer version, usage stats, crash reports.

## Global Constraints

- No changes to the iPhone app, the website or the database. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`.
- `minSdk` 29. Colors from `Theme`/`Tokens` or the theme shown. Touch targets 48 dp, text 4.5:1, text grows with the phone.
- Words are the iPhone app's, in US English. ✕ closes a sheet.
- Nothing looks saved until the database said yes. After a lost answer, reload before saying it failed. Double taps do nothing.
- Only changed columns are sent. A color goes with its choice (`accent` with `accent_color`), and is null unless the choice is Custom.
- An unknown word from a newer version shows as the app's own look and is not overwritten by saving something else.
- No JitPack. Nothing personal in a log.

## Review Focus

- The theme can't be loaded, or only Night or Paper can't: nothing is saved as if it were the default.
- The page saves and the look doesn't, or the answer is lost: the app wears what the account has, and Save tries the rest.
- The phone turns, or Android closes the app, with colors picked and not saved: they're still there, and leaving still asks.
- An answer from before a save arrives after it, or arrives after somebody else signed in.
- The largest text and TalkBack: every choice says its name and whether it's picked, every color says a name, and the sliders can be moved without seeing them.

---

### Task 1: What there is to pick

**Files:** Create `rules/.../ThemeChoices.kt`, `rules/.../ColorName.kt`, `src/domain/shared-cases-theme.ts`; modify `AppTheme.kt`, `PageTheme.kt` (`@Serializable`), `ColorMath.kt`, `src/domain/shared-cases.ts`; test `ThemeChoicesTest.kt`, `ColorNameTest.kt`.

**Produces:**
- `data class ThemeOption(key, label, hint: String? = null)`; `data class ReadyTheme(id, label, backdrop, accent, font)`.
- `object ThemeChoices { modes, glows, cards, fonts: List<ThemeOption>; ready: List<ReadyTheme>; CUSTOM_ACCENT "#5b8def"; CUSTOM_BACKDROP "#2f6f73"; CUSTOM_CARD "#6b4a7a"; NOTE_MAX 140; BOOK_HINT; ready(theme): ReadyTheme?; name(mode, theme: PageTheme?): String; glowLine(title, appWide): String; cleanLine(text, most): String; backdropNote(theme); accentNote(theme) }`.
- `AppTheme.accentTone(theme, mode)`, `stops(theme): List<String>?`, `ownStops(color): List<String>`, `glowOpacity(mode)`.
- `data class Hsv(h, s, v)`, `ColorMath.toHsv/fromHsv`; `colorName(hex): String`.

- [ ] **Step 1:** Cases `theme-choices` (every list in order, the ready-made ones, the three colors), `theme-name` (each mode with null, each ready-made, one of your own, one with other cards), `theme-glow-line` (a title or none, app-wide or not), `clean-line`, `theme-swatches` (`accentTone` through `PRESET_ACCENTS`/custom, `washStops`). By hand, because the words live in the website's page: `backdropNote` ("Now: Meadow, from the ready-made themes. Pick a color to use your own." and "Your own color fills the page, exactly as you picked it. Night or Paper changes the cards."), `accentNote` for `#10204a` over the app's own page ("We made your color a little lighter on Night so buttons and links stay easy to read. The hue stays yours."), over a custom backdrop (three parts with "cards" and "on the page"), and one that needed nothing ("The color of buttons, links and little touches."). `colorName`: `#000000` Black, `#ffffff` White, `#808080` Gray, `#2f6f73` "Dark teal", `#5b8def` "Light blue", `#f2a65a` "Light orange", `#e53935` Red, `#6b4a7a` "Muted purple". HSV there and back for every sample is the same hex. Run `npm run -s cases` and `/tmp/g.sh :rules:test --tests '*ThemeChoicesTest*' --tests '*ColorNameTest*'`. Expected: doesn't compile.
- [ ] **Step 2:** Write them. Expected: PASS. Commit.

### Task 2: Your theme at the database, and what the app wears

**Files:** Create `app/.../data/ThemeBackend.kt`, `app/.../theme/ThemeModel.kt`; modify `Backend.kt`, `SupabaseBackend.kt` (or `SupabaseTheme.kt`), `AppThemeStore.kt`, `MainScreen.kt` (refresh when the app comes back), tests' `FakeBackend.kt`; test `SupabaseThemeTest.kt`, `ThemeModelTest.kt`, `AppThemeStoreTest.kt`.

**Produces:**
- `@Serializable data class Worn(theme: PageTheme, appWide: Boolean, book: GlowBook?, note: String, look: Look?)`; `@Serializable data class MyTheme(worn: Worn, status: String, top: List<GlowBook>)`.
- `interface ThemeBackend { suspend fun myTheme(userId: String): MyTheme; suspend fun saveTheme(from: Worn, to: Worn); suspend fun saveLook(from: Look, to: Look) }`. `myTheme` reads `profile_pages`, `profile_space` (status, books with their covers) and `user_settings`; `look` is null only when that last one fails.
- `AppThemeStore.wear(userId, mine: MyTheme)`.
- `class ThemeModel(backend, themes, userId, notes) : ViewModel { val account: StateFlow<Worn?>; suspend fun load(): MyTheme?; suspend fun save(mine: MyTheme, to: Worn): Outcome }`.

- [ ] **Step 1:** `SupabaseThemeTest` against the fake server: nobody's theme is the defaults; a changed accent sends `user_id, accent, accent_color` only; leaving Custom sends its color as null; no book sends `theme_book_id` and `theme_note` null; a note is folded and cut; nothing changed asks nothing; `saveLook` sends only what changed. `ThemeModelTest`: loading dresses the app; saving dresses it at once and an older `refresh` that answers later is dropped; the page saved and the look not: Failed, the app wears the page, `account` says so, saving again sends only the look; a lost answer that did save is Saved; the look unknown is never sent. `AppThemeStoreTest`: `wear` is kept on the phone, and with the theme kept to your page the app has its own look. Expected: doesn't compile.
- [ ] **Step 2:** Write it. Expected: PASS. Commit.

### Task 3: How it's drawn

**Files:** Modify `design/Theme.kt` (`Dressed(look, theme, glow, content)` without the window's bars, used by `BookWormsTheme`; `modeOf(look)`), `design/ShelfChoices.kt` (`Part`, moved from `BookcaseLook.kt`); create `design/ThemeSwatches.kt` (`ReadySwatch`, `ModeSwatch`, `CardSwatch`, `GlowSwatch`, `ThemeSample(theme, status, look, cover)`), `design/ColorSheet.kt` (`ColorRow(title, hex, enabled, open)`, `ColorSheet(title, hex, pick, close, sample)`); test `ColorSheetTest.kt`.

- The sample is dressed by the same `dress()` as the app, on the page's own fill, with the cover's glow over it.
- The picker: the sample, hue, saturation and brightness sliders on tracks of their colors, twelve ready colors, and the color's number. It applies as you pick. A slider says what it is and the color's name. A number of six letters or digits applies once whole; anything else is refused while typed. A gray keeps the hue you had.

- [ ] **Step 1:** `ColorSheetTest`: moving hue calls `pick` with the new color; typing `#2F6F73` picks `#2f6f73` and moves the sliders; a half-typed number picks nothing; a ready color picks it; brightness to nothing and back keeps the hue; the hue slider says "Dark teal". Expected: doesn't compile.
- [ ] **Step 2:** Write them. Expected: PASS. Commit.

### Task 4: The sheet

**Files:** Create `app/.../theme/ThemeSheet.kt`; test `ThemeSheetTest.kt`, `ThemePictures.kt`.

**Order:** Bookcase look row (opens the sheet there is), sample, Night or Paper, Ready-made themes with "Your own", Backdrop, the glow line, Cards, Cover glow with its strength, Accent, Heading font, "Use these colors across the app", the note about all of it, Theme book.

- "Couldn't load your page. Check your connection and try again." with Try again; Save does nothing until it's there.
- Trying a ready-made theme keeps the colors you made for when you come back to "Your own", which keeps your font.
- Without the look, Night or Paper and Cover glow are left out.

- [ ] **Step 1:** `ThemeSheetTest`: each choice and what Save sends for it; Old library then Your own; the glow line with and without a book; strength hidden at Off; leaving asks "Save your changes?" and Save there saves; the draft survives `StateRestorationTester`; failing to load and trying again; a book picked from the library and taken away, with its note; the sheet wears Paper before it's saved and the app doesn't. Expected: FAIL.
- [ ] **Step 2:** Write it. Expected: PASS. **Step 3:** `ThemePictures`: top, middle, foot, the picker, a theme of your own; beside the iPhone's. Commit.

### Task 5: The ways in, and what lights Home

**Files:** Modify `SettingsPage.kt` ("Theme and colors", its value `ThemeChoices.name`, the note under Appearance), `SearchMatch.kt`, `shared-cases-find.ts`, `SearchRows.kt` (places `theme` and `settings`), `MainScreen.kt`, `BookWormsApp.kt`; `SettingsPathTest.kt` in `phone`; `app-features.ts` (`theme-choices`), `android/README.md`, `docs/architecture.md`; test `SettingsPageTest.kt`, `MainScreenTest.kt`, `BackdropTest.kt`.

- In the app's own look, Home and Library are lit by the book you're reading, with the others and what's next along the foot (CurrentReadsBackdrop on the iPhone), as the glow's words say. Under a theme of yours they stay as they are.

- [ ] **Step 1:** Tests: the row opens the sheet and says "Night, Old library" once saved; Search finds both places and opens them; Home's page has the book's glow and Stats doesn't; with a theme neither has. Expected: FAIL. **Step 2:** Write it. Expected: PASS.
- [ ] **Step 3:** The phone run picks Paper and Old library, saves, and reads both from the database. `/tmp/full.sh`, record pictures, website unit tests, types, eslint. Commit.
