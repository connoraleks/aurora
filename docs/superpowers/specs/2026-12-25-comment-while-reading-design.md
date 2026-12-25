# Comment and react while reading: design

**Asked by Connor, 2026-12-25:** comment to the club from the page you are on: a new comment tied to a couple of pages or a certain sentence plus a thought, or just emojis on a phrase or chunk. He picked "Put it in 1.3", built as drawn: https://claude.ai/artifact/RqXDu7xoSjfdUJNkJqwzeP

## Goals

- From the page: select words, tap an emoji or Comment, done. From the reader's controls: comment on this page, the last two pages or this chapter. From the audiobook player: comment on what you just heard.
- Clubmates see it **on the page** (dotted amber underline and a small chip in the margin) once they reach it, and in the club's discussion on both apps.
- Nobody sees it before they have read that far.

## Not goals

- No reading marks on the website: it has no reader. Its discussion shows and makes the same passages.
- No comments to friends outside a club (that is "notes that wait for a friend"), no comic pages, no notifications for reactions.
- Never store a book's text beyond the words somebody picked (1,000 characters at most).

## Finding that shapes it

A comment today locks at the end of the chapter of the writer's *logged* place. When that place is behind (it was: 0.18% instead of 14.77%), the comment opens far too early. A passage locks at **its own end**, measured in the open book or audiobook, never at the logged place.

## How it works

**Passage.** A new row, `passages`: one spot in a club's book that people reacted to or commented on. Kind `text` (picked words), `pages`, `chapter` or `audio`; the words (text only); a label ("Page 112", "Pages 108 to 109", "3. Weather"); where it starts and ends as percents. Two people who pick the same words within 3 points of each other land on the same passage.

**Comments** stay ordinary `comments` with a `passage_id`, so replies, edits, hiding, reports, notifications and "New" all work as before. A comment is never anchored before its passage ends, and a reply takes its parent's passage.

**Reactions** to a passage are their own rows from a fixed list of 17 emoji. The six on the panel: ❤️ 😂 😮 😢 🔥 🤔. Under +: 😭 😡 😱 👏 😍 💀 👀 💔 🎉 ✨ 💯.

**The lock.** You see a passage's comments and reactions once your place is at or past them. The phone knows more than the logged place: it also sends the end of the page on screen, and the database allows it up to 5 points past the logged place. It never sends it while you look around away from your place. Your own marks always show. Blocks and hidden comments work as in the discussion. A passage with nothing left that you may see is not shown.

**Finding the words in another edition.** On the phone only: the same word sequence within 4 points of the percent; else its first or last five words; else a chip in the margin at that place with no underline. Pages, chapters and audio spots get a chip only.

**Settings, per device** ("Club marks"): Show marks on the page (on), Show reactions (on), Wait for the end of the chapter (off).

## Calls made here (easy to change)

1. The panel replaces the system menu only when one of your clubs is reading the book. Otherwise selecting works as before. Look Up and Share move under ⋯.
2. Several clubs reading the same book: the last one you picked is kept, and the sheet lets you change it.
3. A reply from the page answers the first comment there, so its author is told.
4. A selection over 1,000 characters is kept as a place with no words.
5. Editions differ by a point or two, so a mark can open slightly after the sentence. It never opens before the place it was measured at.

## Approaches considered

- **Reuse quotes posted to a club** (what works today): no shared spot for reactions, and a quote lands in your own library.
- **Everything as comments, emoji included:** no schema work, but a page of "😂" comments, and each would notify the club.
- **Passages with comments and reactions on them** (picked): one spot, one mark on the page, old rules kept.
