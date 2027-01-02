import { ask, type SharedCases } from "./shared-cases-ask";
import {
  SHELF_BOOKS_SHOWN,
  SHELF_FEED_COVERS,
  SHELF_NOTE_MAX,
  SHELF_REPLY_MAX,
  addMissingLabel,
  addedMissingText,
  copiedFromText,
  libraryAudience,
  parseSharedShelf,
  parseSharedShelves,
  shareShelfError,
  shelfMessage,
  sharedStatusText,
  shelfFacts,
  shelfFeedFacts,
  shelfMark,
  shelfMoreCovers,
  shelfProgressText,
  shelfReplyError,
  suggestionError,
} from "./shelves";

/** Shelves friends share. Every question holds a shelf as the database hands it over. */

type Raw = Record<string, unknown>;
const person = (id: string, name: string) => ({ id, username: id, display_name: name, avatar_url: null });
const priya = person("priya", "Priya Shah");
const sam = person("sam", "Sam");
const book = (id: string, over: Raw = {}) => ({ id, title: `Book ${id}`, authors: ["Somebody"], cover_url: null, ...over });
const at = "2026-12-27T15:00:00Z";

const shelf = (over: Raw = {}): Raw => ({
  id: "s1",
  name: "Cozy fantasy for beginners",
  description: "Start here.",
  numbered: true,
  visibility: "link",
  shared_at: at,
  owner: priya,
  count: 12,
  my_read: 7,
  missing: 4,
  books: [
    { entry_id: null, book: book("b1"), note: "The one everyone means.", suggested_by: null, mine: { status: "finished", percent: 100 } },
    { entry_id: null, book: book("b2", { cover_url: "https://covers.example/b2.jpg" }), note: null, suggested_by: sam, mine: null },
    { book: null },
    { entry_id: null, book: book("b3"), note: null, suggested_by: null, mine: { status: "reading", percent: 41.6 } },
  ],
  copied_from: { owner: sam, shelf: { id: "s0", name: "Cozy" } },
  viewer: "friend",
  cheers: [{ emoji: "clap", from_user: "jo" }],
  reply_count: 2,
  last_reply: { author_id: "sam", author_name: "Sam", body: "No Goblin Emperor?", created_at: at },
  can_answer: true,
  replies: [
    { id: "r1", author: sam, body: "No Goblin Emperor?", created_at: at },
    { id: "r2", author: null, body: "Nobody's", created_at: at },
  ],
  suggestions: [
    { id: "g1", from: sam, book: book("b9"), note: "It's the coziest.", created_at: at },
    { id: "g2", from: null, book: book("b8"), note: null, created_at: at },
    { id: "g3", from: sam, book: null, note: null, created_at: at },
  ],
  copies: null,
  ...over,
});

const SHELVES: unknown[] = [
  shelf(),
  shelf({ viewer: "owner", my_read: null, missing: null, copied_from: null, copies: { count: 2, latest_name: "Maya Lopez" }, books: [{ entry_id: "c1", book: book("b1"), note: "Mine." }] }),
  { id: "s2", name: "Bare", owner: priya, viewer: "guest", books: [{ book: book("b1") }] },
  { id: "s3", name: "Empty", owner: priya, viewer: "link" },
  shelf({ copied_from: { owner: null, shelf: null } }),
  shelf({ copied_from: { owner: priya, shelf: null }, visibility: "everyone" }),
  shelf({ visibility: "private", numbered: "yes", can_answer: null }),
  null,
  {},
  "shelf",
  { id: "s4", name: "Nobody's", viewer: "friend" },
  shelf({ viewer: "somebody" }),
  shelf({ id: null }),
  shelf({ name: "" }),
];

const COUNTS = [0, 1, 2, 12, 1000, 12345];
const counted = COUNTS.flatMap((count) => [null, 0, 1, count - 1, count].filter((n) => n === null || n >= 0).map((myRead) => ({ count, myRead })));
const REFUSALS = [
  null,
  "shelf_empty",
  "shelf_private",
  "shelf_reply_rate_limit",
  "shelf not found",
  'violates check constraint "shelf_replies_body_length"',
  'duplicate key value violates unique constraint "shelf_suggestions_once"',
  "shelf_suggestion_on_shelf",
  "shelf_suggestion_rate_limit",
  "shelf_suggestion_full",
  'violates check constraint "shelf_suggestions_note"',
  "anything else",
];

export const SHELVES_CASES: Record<string, SharedCases> = {
  "shelf-read": ask("src/domain/shelves.ts", SHELVES, (row) => {
    const s = parseSharedShelf(row);
    return (
      s && {
        said: [s.id, s.name, s.description, s.visibility, s.shared_at, s.owner.display_name, s.viewer],
        is: [s.numbered, s.can_answer],
        counts: [s.count, s.my_read, s.missing, s.reply_count, s.copies?.count ?? null],
        books: s.books.map((b) => [b.entry_id, b.book.id, b.book.cover_url, b.note, b.suggested_by?.display_name ?? null, b.mine?.status ?? null]),
        from: s.copied_from && [s.copied_from.owner?.display_name ?? null, s.copied_from.shelf?.id ?? null, copiedFromText(s.copied_from)],
        cheers: s.cheers.map((c) => [c.emoji, c.from_user]),
        last: s.last_reply && [s.last_reply.author_name, s.last_reply.body],
        replies: s.replies.map((r) => [r.id, r.author.id, r.body]),
        suggestions: s.suggestions.map((x) => [x.id, x.from?.id ?? null, x.book.id, x.note]),
      }
    );
  }),
  "shelf-rows": ask("src/domain/shelves.ts", [null, {}, [], SHELVES], (rows) => parseSharedShelves(rows).map((s) => s.id)),
  "shelf-most": ask("src/domain/shelves.ts", ["most"], () => [SHELF_REPLY_MAX, SHELF_NOTE_MAX, SHELF_BOOKS_SHOWN, SHELF_FEED_COVERS]),
  "shelf-facts": ask(
    "src/domain/shelves.ts",
    counted.flatMap((q) => [true, false].map((numbered) => ({ ...q, numbered }))),
    ({ count, myRead, numbered }) => [shelfFacts({ count, numbered }), shelfProgressText({ count, my_read: myRead }), shelfFeedFacts({ count, my_read: myRead })],
  ),
  "shelf-covers": ask(
    "src/domain/shelves.ts",
    [[0, 0], [3, 3], [5, 5], [6, 5], [12, 5], [1234, 5]].map(([count, shown]) => ({ count, shown })),
    ({ count, shown }) => shelfMoreCovers({ count, books: Array.from({ length: shown }, () => ({}) as never) }),
  ),
  "shelf-add": ask("src/domain/shelves.ts", [null, -1, 0, 1, 2, 4, 1234], (missing) => [addMissingLabel(missing), addedMissingText(missing ?? 0)]),
  "shelf-mark": ask(
    "src/domain/shelves.ts",
    [null, ...["finished", "did_not_finish", "want_to_read", "something"].map((status) => ({ status, percent: 30 })), ...[0, 0.4, 41.6, 99.9].map((percent) => ({ status: "reading", percent }))],
    shelfMark,
  ),
  "shelf-library": ask("src/domain/shelves.ts", ["everyone", "friends_and_clubs", "friends", "only_me"], libraryAudience),
  "shelf-status": ask(
    "src/domain/shelves.ts",
    [
      { shared: false, cheers: 4, replies: 2, copies: 0, latest: null },
      { shared: true, cheers: 0, replies: 0, copies: null, latest: null },
      { shared: true, cheers: 0, replies: 0, copies: 0, latest: null },
      { shared: true, cheers: 1, replies: 0, copies: 0, latest: null },
      { shared: true, cheers: 0, replies: 1, copies: 3, latest: "Maya" },
      { shared: true, cheers: 4, replies: 2, copies: 1, latest: "Maya Lopez" },
      { shared: true, cheers: 0, replies: 0, copies: 1, latest: null },
      { shared: true, cheers: 0, replies: 0, copies: 1200, latest: "Maya" },
    ],
    ({ shared, cheers, replies, copies, latest }) =>
      sharedStatusText(
        {
          shared_at: shared ? at : null,
          cheers: Array.from({ length: cheers }, (_, n) => ({ emoji: "clap", from_user: `u${n}` })),
          reply_count: replies,
          copies: copies === null ? null : { count: copies, latest_name: latest },
        },
        () => "Dec 27",
      ),
  ),
  "shelf-message": ask("src/domain/shelves.ts", ["Cozy fantasy", 'The "good" ones', "Années 30 📚"], (name) => shelfMessage(name, "https://bookworms.live/shelves/5a170000-0000-4000-8000-00000000000a")),
  "shelf-refused": ask("src/domain/shelves.ts", REFUSALS, (message) => [shareShelfError(message ?? undefined), shelfReplyError(message ?? undefined), suggestionError(message ?? undefined, "Priya")]),
};
