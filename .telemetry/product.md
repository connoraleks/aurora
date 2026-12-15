# Product model: Book Worms (codename Aurora)

**Captured:** 2026-12-15 (from the repository, docs/ux-process.md and project notes; not an interview)

## What it is
A social reading app for book clubs and friends. Readers track books in any format (paper,
e-reader, audiobook, comics), log progress by hand or by reading in the iPhone app's own reader,
and talk about club books behind a spoiler gate that follows each member's progress.
Consumer product, free, no billing. Category: B2C social / habit tracker.

## Platforms
- Website: Next.js on Vercel (bookworms.live), server actions + Supabase Postgres.
- iPhone app: SwiftUI (ios/), same Supabase database. The EPUB and comic readers are iPhone-only.
- Rule: every feature ships on both (the reader is the exception).

## Primary value action
A reader logs progress on a book (`progress_events`), by hand or from the in-app reader.
Secondary: posting in a club's spoiler-safe discussion.

## Entities
- Reader (profile). No accounts/workspaces above the reader.
- Book on a reader's shelf (`user_books`: want_to_read, reading, finished; format physical/ebook/audiobook).
- Club (members, current book, discussion, meetings, votes, polls, wishlists).
- Friendship (requests, cheers, league/duels, guestbook).

Clubs are social groups, not billing accounts: no analytics group hierarchy. User-level tracking only.

## Feature areas
Onboarding (Welcome, Make it yours), Home, Library (shelves, stacks, arrange), Find a book,
Book page (progress logger, reviews, quotes, Get a copy), Reader (EPUB, comics, Story So Far),
Clubs (discussion, meetings, vote, polls, wishlists, invites), Friends (feed, profiles, league),
Discover, Import (Goodreads, StoryGraph, Hardcover), Stats and goals, Achievements,
Notifications, Settings, Widgets (iPhone).

## Analytics destination
TelemetryDeck only (app "Bookworms", namespace com.bookworms), hand-rolled sender on both
platforms, no SDK. Free plan: 50,000 signals a month for accounts created after 2026-07-01;
past that the namespace stops accepting data.

## Constraints
- Privacy-light: no names, emails, titles, club names, ids or typed text in any signal.
- App Privacy label today: Usage Data > Product Interaction, Analytics, not linked, no tracking.
- The Postgres database already records every created thing (books, progress, comments, votes,
  RSVPs, imports, quotes, Discover answers) exactly. Usage stats exist for what it cannot see:
  platform, entry point, screens reached, things tried and abandoned, device layout.

## Why track (docs/ux-process.md)
Connor's route to better UI/UX is "feedback + analytics": after 4-6 weeks of data, decide
whether to pay a designer for the 2-3 flows that hurt most.
