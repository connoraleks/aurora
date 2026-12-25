# Comment and react while reading: build plan

> **For agentic workers:** use superpowers:executing-plans, task by task. Steps use checkboxes.

**Goal:** Comment on or react to a spot in a club's book from the page or the audiobook, and see clubmates' marks there once you reach it, on the iPhone and the website.

**Architecture:** A `passages` table holds the spot; comments point at it and reactions hang off it. Four database functions carry every rule; both apps only call them. The iPhone finds the words in its own copy and draws marks as part of the page.

**Tech stack:** Postgres with RLS, Next.js, SwiftUI and the in-repo TextKit reader.

**Spec:** `docs/superpowers/specs/2026-12-25-comment-while-reading-design.md`

## Global constraints

- Goes into 1.3. Merging puts the website and migration live, so it merges only when the iPhone part is tested.
- Everything in AGENTS.md: tokens only, `sheetClose`, `ErrorText`, percents through `percentText` / `Percent`, reads in `src/lib/reads.ts`, 44 pt targets, US English, no em dashes in app text.
- Percents sent for a passage's end and for "reached" are rounded **up** to 0.01, so nothing opens early and a passage ending on the page's last word opens on that page.
- Reaction kinds, same order everywhere: `love laugh wow sad fire hmm` then `cry angry scared clap heart_eyes skull eyes broken party sparkle agree`.

## Review focus

- A direct table read must not show a passage, reaction or quote past the reader's place, whatever the app sends.
- `p_reached` of 100 from someone at 10% opens 15%, not the book.
- Removing the last reaction on a passage with no comments makes it disappear for everyone.
- Curly quotes, dashes, hyphenation and drop caps in one edition and not the other still match.
- The same short words ("Yes.") twice on nearby pages: mark the one nearest the percent.
- Posting offline fails with the typed words still there.

### Task 1: database

**Files:** create `supabase/migrations/20270325000500_passages.sql`, `supabase/tests/passages.test.ts`

**Produces:**
- `club_passages(p_club_book uuid, p_reached numeric default null) → json {passages: [Passage], next: number|null}`; `Passage = {id, kind, quote, label, from_percent, anchor_percent, created_at, comment_count, reactions: [{kind, count, mine}]}`
- `passage_thread(p_passage uuid, p_reached numeric default null) → json {passage: Passage, comments: [comment as COMMENT_COLUMNS]} | null`
- `mark_passage(p_club_book, p_kind, p_quote, p_from, p_to, p_label, p_reaction default null, p_comment default null) → uuid`
- `set_passage_reaction(p_passage, p_kind, p_on, p_reached default null) → void`

- [ ] Tests first: lock at the passage's end, `p_reached` clamp, outsiders, blocks both ways, admin-hidden comments, same words share a passage, far-apart same words don't, reply inherits the passage and anchor, comment can't change passage, own marks always show, empty passages vanish, unknown kind and overlong quote refused, account deletion.
- [ ] Migration; `npm run test:db`; commit.

### Task 2: website

**Files:** create `src/domain/passages.ts` (+ test), `src/app/(app)/clubs/[clubId]/books/[clubBookId]/passage-card.tsx`; modify `src/lib/reads.ts`, `src/lib/data.ts`, the discussion page, `composer.tsx`, `actions.ts`, privacy page, What's new, usage kinds, `docs/architecture.md`.

**Produces:** `PASSAGE_REACTIONS` (kind, emoji, label), `groupByPassage(comments, passages)`, `passageLock(percent)` = "Opens for each person at 41%.", `aboutChoices(...)`.

- [ ] Domain tests, then code; `npm run reads`; page and composer; typecheck, lint, unit, build, click-through; pictures at 466, 626, 1280; commit.

### Task 3: iPhone, shared parts

**Files:** create `ios/Aurora/Domain/Passages.swift`, `ios/Aurora/Domain/PassageFinder.swift`, `ios/Aurora/Services/PassageAPI.swift`, `ios/Aurora/Clubs/PassageViews.swift` (reaction pills, emoji picker, passage sheet, comment sheet); tests `PassagesTests.swift`, `PassageFinderTests.swift`; modify `DiscussionView.swift`, `SocialAPI.swift`.

**Produces:** `PassageFinder.find(quote:near:in:) -> PassagePlace?`, `PassageReaction.panel/.more`, `ClubMarkPrefs`.

- [ ] Finder tests (Foundation only, run in the cloud), then code; discussion shows passages as the website does; commit.

### Task 4: iPhone reader

**Files:** create `ios/Aurora/Reader/ClubMarks.swift` (model: clubs, fetch, placing), `ios/Aurora/Reader/SelectionPanel.swift`; modify `TextSelectionController`, `PageViewController`, `PagedReaderController`, `ReaderModel`, `ReaderView`.

- [ ] Panel, comment button beside the bookmark, comment sheet, marks on the page, tap to open, settings; commit.

### Task 5: audiobook player

**Files:** modify `AudiobookPlayerView.swift`; create `ios/Aurora/Audio/AudioComment.swift`.

- [ ] Comment beside Speed and Sleep with last 30 sec / 2 min / this chapter; a chip when a clubmate's spot goes by; commit.

### Task 6: check and ship

- [ ] iPhone build, unit tests and Duo pictures folded and open on the Mac; a two-account check on both apps; PR; tell the coordinator.
