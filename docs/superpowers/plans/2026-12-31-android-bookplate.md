# Android, your page, third pull request: profile picture and bookplate. Implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** you make a bookplate on the phone, and pick the picture people know you by: a photo, one of the twelve drawings in a color, or your bookplate.

**Architecture:** `rules` holds what a bookplate is and where its parts stand, checked against the website by shared cases; the drawings' paths come from the website's file through the generated `profile_pictures.json`'s neighbor, `bookplate_motifs.json`. `design/BookplateView` draws one at any size, for a page and for a file. The bookplate is one more step of Customize your page (`profiles.bookplate`, its own column). The picture is chosen in one sheet, opened from Settings, and saved as a file in `avatars/<your id>/` whose name says which kind it is, as the website and the iPhone do.

**Tech stack:** Kotlin, Compose, supabase-kt: what's there already.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md`, part 3.

## Global constraints

- The same 512 by 512 files with the same names as the website's and the iPhone's (`ready-<drawing>-<color>-<ms>.png`, `bookplate-<ms>.png`, `<ms>.jpg`), so every other app shows and opens them alike.
- A photo leaves the phone only as what's seen of it: a square of 512, without place, time or camera.
- Nothing looks saved until the database said yes. After a lost answer your profile is asked before it's called failed. Double taps do nothing. Older files are taken away only once the new address is saved.
- A bookplate is printed: its paper and inks are the same on every theme.
- A page shows one picture, never two: a bookplate stands there only while it's your picture or you have none.
- No button for the guestbook or the library card, and no word that promises one before it's there: the bookplate's hint leaves both out until parts 3c and 3d.
- 48 dp targets, 4.5:1 text, text that grows. The iPhone app's words.

## Review focus

- Your bookplate is your picture, and you change it, or take it off: the picture follows, or goes back to your initial. The bookplate is saved and the picture's upload fails: what's said, and what trying again does.
- A bookplate made by a newer app: an unknown drawing with initials, an unknown frame. Opening the step and saving something else must not change it.
- A photo that's sideways, see-through, a strip of 1 by 5000, an animation, or not a picture; the phone turned or the app closed while the sheet is open.
- A picture changed on another device since this sheet opened; "Remove picture" tapped while the sheet saves.
- Initials: accents, small letters, emoji, four letters pasted, and the ones that aren't printed.

## Tasks

### Task 1: bookplates and pictures as rules, with shared cases

**Files:** new `src/domain/shared-cases-bookplate.ts`, `shared-cases.ts`; `src/design/android-tokens.test.ts` (writes `res/raw/bookplate_motifs.json`), `scripts/android-verdict.mjs` (names it); new `rules/{Bookplate,ProfilePicture}.kt` (`StarterPicture.kt` stays); tests `BookplateTest`, `ProfilePictureTest`.

**Produces:**
- `data class Bookplate(frame: PlateFrame, ink: PlateInk, motif: PlateMotif?, initials: String)` with `stored: JsonObject?`, `problem: String?`, `label(owner: String?)`, `layout(size): PlateLayout`, `shapes(small): List<PlateShape>`; `companion of(json: JsonElement?): Bookplate?`, `cleanInitials(text)`, `initialsOf(name)`, `sample(name)`, `PAPER`, `SMALL = 40`.
- `sealed interface PictureKind { None, Photo, Plate, Ready(picture) }`, `ProfilePictures.kind(url)`, `fileName(ReadyPicture, now)`, `plateFileName(now)`, `photoFileName(now)`, `plateIsPicture(url)`, `plateScale(frame)`, `shownIn`.

- [ ] Cases `bookplate-read`, `bookplate-store`, `bookplate-problem`, `bookplate-label`, `bookplate-layout`, `bookplate-frame`, `clean-initials`, `name-initials`, `bookplate-lists`, `picture-kind`, `picture-files`; `npm run -s cases`, `npm run -s tokens`, the website's tests. Fail, build, pass.
- [ ] Commit.

### Task 2: drawn, on a page and in a file

**Files:** new `design/BookplateView.kt`; `design/PictureView.kt` (`PictureFile.png(context, plate)`, `PictureFile.photo(context, uri)`); tests `BookplateViewTest`, `PictureViewTest`.

**Produces:** `@Composable BookplateView(plate, modifier, owner: String? = null, decorative = false, small = false)`; `suspend PictureFile.png(context, Bookplate): ByteArray`; `fun interface Photos { suspend fun open(picture: Uri): OwnPhoto? }`, `OwnPhoto(jpeg, image)`, `LocalPhotos`.

- [ ] Tests, on real pixels: paper and ink where they belong for each frame; initials gone under 40 dp and there above; all 30 drawings differ and none is empty; a plate's file is 512 square, opaque, on paper to its corners; a photo is cut square from its middle, upright, white where see-through, never made larger, and carries no place. Fail, build, pass.
- [ ] Commit.

### Task 3: kept

**Files:** `data/{Backend,SupabaseBackend,AccountBackend,MyPageBackend,SupabaseMyPage,PeopleBackend,SupabasePeople}.kt`, `FakeBackend.kt`, `friends/{YourPage,PageCopy}.kt`; tests `SupabaseBackendTest`, `SupabaseMyPageTest`, `YourPageTest`, `SupabasePeopleTest`.

**Produces:** `setAvatar(file: OwnPicture?): String?` (`OwnPicture(name, bytes, type)`; null takes it off; the address saved); `MyPage.bookplate`, `MyPage.name`; `MyPageBackend.saveBookplate(plate: Bookplate?)`; `Someone.bookplate`.

- [ ] Tests: the file goes up before the address, older ones after it; taken off is a null address and no files; a bookplate this app can't draw reads as none and isn't sent again by another step; `bookplate` null is sent as null; a save of a bookplate that is your picture draws the picture again, and one taken off takes the picture off; when only the picture failed the bookplate stays saved, it's said, and trying again sends the picture alone. Fail, build, pass.
- [ ] Commit.

### Task 4: the Bookplate step

**Files:** new `friends/BookplateStep.kt`, `friends/{CustomizePage,PageSteps}.kt`; tests `PageStepsTest`, `CustomizePageTest`.

- [ ] Tests: the row after Status line says "None" or "On"; without one, three samples with your initials and "Make a bookplate"; frame, ink, drawing and initials each change every preview; None needs initials ("Pick a drawing or type your initials."); initials that aren't printed say "Pick different initials." and Save waits; typing cleans as you go; "Remove bookplate"; each choice is named and says it's picked; closing with changes asks. Fail, build, pass.
- [ ] Commit.

### Task 5: Profile picture, and where it shows

**Files:** new `settings/{ProfilePictureSheet,PictureModel}.kt`, `settings/{ProfileCard,SettingsModel}.kt`, `friends/PageHeader.kt`, `shell/MainScreen.kt`; tests `ProfilePictureSheetTest`, `ProfileCardTest`, `PersonPageTest`.

- [ ] Tests: Settings has your picture with "Add a picture" or "Change picture", and "Remove picture" which asks nothing and says when it failed; the sheet opens on what yours is; twelve drawings and eight colors, each named; Upload a photo, "Couldn't open that photo. Try another one."; Use my bookplate only when you have one; Save only with something new, once, and the sheet closes when it's saved; the photo is still there after the phone turned; your page, its last copy and Settings show the new one at once; a bookplate stands in the header in place of a picture you don't have. Fail, build, pass.
- [ ] Pictures at every size of phone on Night and Paper, looked at beside the iPhone's.
- [ ] Commit.

### Task 6: the phone, and the papers

- [ ] The saves once against the real database, with a throwaway test: a bookplate as you, as somebody else, and one it refuses; the avatars folder's rules read in `supabase/migrations`.
- [ ] Phone test: you make a bookplate, use it as your picture, and pick a drawing after that; a friend gets both addresses and can open the files.
- [ ] `app-features.ts`: `bookplate`, `profile-picture`. `docs/architecture.md`, `docs/google-play.md` if photos aren't in it yet.
- [ ] Full Android check, website tests; one fresh review; pull request.
