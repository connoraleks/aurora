# Which book an Audible screenshot belongs to

**Why.** With several books in Currently reading, a shared screenshot of Audible's player could be turned
down, or land in another book that also has a "Chapter 2". The title on the cover was never used.

**What the reader sees.** Sure: saved at once, with an Undo. Not sure: "Which book?". More than 1% earlier
than their place: "Move back" or "Keep 33%". The Shortcuts action asks the same on its notification's buttons.

**How it decides** (`AudibleLog.decide`), stopping at the first that leaves exactly one book:

1. **The numbers.** Time played plus time left is the chapter's length (within 3 s), and the book's time left
   says how far from its end the chapter is (within 2 min, times the speed). The chapter's number has to match
   too when it can be read. Over 787 audiobooks, a chapter fits another given book about once in 10,000.
2. **The title on screen** (`TitleOnScreen`). Covers are often misread and the author's name rarely is, so a
   short or misread title needs the author's surname beside it.
3. **The only book being read**, when it's an audiobook and its numbers don't say otherwise.
4. Otherwise it asks. A chapter's name alone never decides.

**Approaches.** Title first (misread too often on covers), always confirming (a tap on every share), or
numbers first with a question as the last step. Connor chose saving at once with an Undo (2027-01-02).

**Known limits.** Another narrator's length can put the place a little off. A book whose ebook and audiobook
name their chapters differently has no chapter times on the phone, so it relies on its title.

**Not included.** Filling in from a screenshot inside a book's log sheet, on the website and the phone: the
book is known there.
