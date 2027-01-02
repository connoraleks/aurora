// Makes fifty-four readers on the local Supabase for the phone tests (android/phone-test.sh). One comes back
// to a picture, the Rainy window theme and a book on each shelf, one reads on in a book with pages and
// chapters and an audiobook, one has a series to keep in order, one makes a shelf of their own, one makes
// stacks and has finished enough for a keepsake, one moves books by dragging, one sets goals, one changes their settings and deletes their account, one has no books yet,
// one asks another to be friends, one is that one's friend and a stranger to the first, one makes a page of
// their own that a friend looks at, one is about to earn their first achievement, one starts a club and one
// joins it, two talk about a book one is further along in, two meet about one, two vote and want to read the same, two pick their club's next book, two share its library, two read toward its goal, one shares what their
// club votes on with another, two compete, one sends another a book and a note, two read a book together, one lends another a book, one shares a shelf with a friend, one would give a friend a book, two say what their club read before, one hears what a friend did, and one is alerted to what a friend writes. Prints what the tests are told, as Gradle properties.
import { randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";

const { API_URL: api, PUBLISHABLE_KEY: publishable, SECRET_KEY: key } = process.env;
if (!api || !publishable || !key) throw new Error("API_URL, PUBLISHABLE_KEY and SECRET_KEY are not set. Run android/phone-test.sh.");

async function ask(path, method, body, headers = {}) {
  const picture = body instanceof Buffer;
  const answer = await fetch(`${api}${path}`, {
    method,
    headers: { apikey: key, "Content-Type": picture ? "image/png" : "application/json", ...headers },
    body: picture ? body : JSON.stringify(body),
  });
  if (!answer.ok) throw new Error(`${method} ${path}: ${answer.status} ${await answer.text()}`);
  const text = await answer.text();
  return text ? JSON.parse(text) : null;
}
const add = (table, rows) => ask(`/rest/v1/${table}`, "POST", rows, { Prefer: "return=representation" });

/** The year Home would ask for a goal for. Everybody said no to that already, or its card would lie over what a test looks at. */
const goalYear = new Date(Date.now() + 31 * 24 * 60 * 60 * 1000).getUTCFullYear();

/** Somebody with a password who is all set up. `picture` is a file for their profile. `fresh`: Make it yours has yet to come by itself. `asked`: in December and January Home asks them for the new year's goal. */
async function signUp(name, picture, fresh = false, asked = false) {
  const username = `t_${randomUUID().replaceAll("-", "").slice(0, 16)}`;
  const email = `${username}@example.com`;
  const password = randomUUID();
  const now = new Date().toISOString();
  const { id } = await ask("/auth/v1/admin/users", "POST", {
    email, password, email_confirm: true, user_metadata: { full_name: name, has_password: true },
  });
  if (picture) await ask(`/storage/v1/object/avatars/${id}/phone.png`, "POST", picture);
  await ask(`/rest/v1/profiles?id=eq.${id}`, "PATCH", {
    username, display_name: name, onboarded_at: now, ...(picture && { avatar_url: `${api}/storage/v1/object/public/avatars/${id}/phone.png` }),
  });
  if (!fresh) await add("signup_answers", { user_id: id, make_it_yours_seen_at: now, ...(!asked && { goal_prompt_closed_for: goalYear }) });
  return { id, email, password };
}
const addBooks = (by, books) => add("books", books.map((book) => ({ ...book, created_by: by })));
const addCopies = (of, books, copies) => add("user_books", Object.entries(copies).map(([title, copy]) => ({
  user_id: of, book_id: books.find((book) => book.title === title).id, format: null, total_pages: null, total_seconds: null,
  progress_percent: 0, rating: null, started_on: null, finished_on: null, review: null, review_has_spoilers: false, ...copy,
})));

/** What somebody put on their page: `top` is their Top 8, and `review` the copy whose review they're proud of. */
async function dress(who, page, top, review) {
  await add("profile_pages", { user_id: who.id, ...page, featured_review_id: review.id });
  await add("top_books", top.map((copy, i) => ({ user_id: who.id, book_id: copy.book_id, position: i + 1 })));
}

const back = await signUp("Phone Reader", readFileSync(new URL("../../public/icons/icon-192.png", import.meta.url)));
await add("profile_pages", { user_id: back.id, backdrop: "rain", accent: "sky", heading_font: "sans" });
await addCopies(back.id, await addBooks(back.id, [
  { title: "Piranesi", authors: ["Susanna Clarke"], page_count: 272 },
  { title: "Emma", authors: ["Jane Austen"], page_count: 474 },
  { title: "Middlemarch", authors: ["George Eliot"], page_count: 880 },
  { title: "Dracula", authors: ["Bram Stoker"], page_count: 418 },
  { title: "Ulysses", authors: ["James Joyce"], page_count: 730 },
]), {
  // Percents are never rounded up: 41, not 42.
  Piranesi: { status: "reading", progress_percent: 41.86, started_on: "2026-12-01" },
  Emma: { status: "reading", progress_percent: 0.4, started_on: "2026-12-02" },
  Middlemarch: { status: "finished", progress_percent: 100, rating: 9, started_on: "2026-10-01", finished_on: "2026-11-20" },
  Dracula: { status: "want_to_read" },
  Ulysses: { status: "did_not_finish", progress_percent: 12 },
});

const booked = await signUp("Booked Reader");
const theirs = await addBooks(booked.id, [{ title: "The Lantern Keeper", authors: ["Mara Ellison"], page_count: 310 }, { title: "Salt Road", authors: ["Ines Duarte"], page_count: null }]);
await add("book_chapters", ["The Empty Boat", "What the Gulls Knew", "Winter Tide"].map((title, i) => ({ book_id: theirs.find((book) => book.page_count === 310).id, kind: "text", idx: i, title, start_percent: i * 30 })));
await addCopies(booked.id, theirs, {
  "The Lantern Keeper": { status: "reading", format: "physical", total_pages: 310, progress_percent: 20, started_on: "2026-12-01" },
  "Salt Road": { status: "reading", format: "audiobook", total_seconds: 45_000, started_on: "2026-12-02" },
});

// Rows added together have the same columns.
const inSeries = (series_position) => ({ series_name: series_position && "The Harbor Years", series_position, series_count: series_position && 2 });
/** Somebody with a series, which is put together from the books that were read, and two others. */
async function signUpWithSeries(name) {
  const who = await signUp(name);
  await addCopies(who.id, await addBooks(who.id, [
    { title: "Harbor Storm", authors: ["Ida Moss"], page_count: 340, ...inSeries(2) },
    { title: "Harbor Lights", authors: ["Ida Moss"], page_count: 300, ...inSeries(1) },
    { title: "Salt Road", authors: ["Ines Duarte"], page_count: 280, ...inSeries(null) },
    { title: "Winter Post", authors: ["Tomas Reyes"], page_count: 210, ...inSeries(null) },
  ]), {
    "Harbor Storm": { status: "finished", progress_percent: 100, started_on: "2026-10-01", finished_on: "2026-10-12" },
    "Harbor Lights": { status: "finished", progress_percent: 100, started_on: "2026-09-02", finished_on: "2026-09-20" },
    "Salt Road": { status: "want_to_read" },
    "Winter Post": { status: "finished", progress_percent: 100, rating: 8, started_on: "2026-11-01", finished_on: "2026-11-09" },
  });
  return who;
}
const shelving = await signUpWithSeries("Shelving Reader");
const stacking = await signUpWithSeries("Stacking Reader");

const arranging = await signUp("Arranging Reader");
await addCopies(arranging.id, await addBooks(arranging.id, [
  { title: "Harbor Lights", authors: ["Ida Moss"], page_count: 300 },
  { title: "Salt Road", authors: ["Ines Duarte"], page_count: 280 },
  { title: "Winter Post", authors: ["Tomas Reyes"], page_count: 210 },
]), {
  "Harbor Lights": { status: "want_to_read" },
  "Salt Road": { status: "want_to_read" },
  "Winter Post": { status: "finished", progress_percent: 100, rating: 8, started_on: "2026-11-01", finished_on: "2026-11-09" },
});

const dragging = await signUp("Dragging Reader");
await addCopies(dragging.id, await addBooks(dragging.id, [
  { title: "Harbor Lights", authors: ["Ida Moss"], page_count: 300 },
  { title: "Salt Road", authors: ["Ines Duarte"], page_count: 280 },
  { title: "Winter Post", authors: ["Tomas Reyes"], page_count: 210 },
]), {
  "Harbor Lights": { status: "want_to_read", library_position: 1 },
  "Salt Road": { status: "want_to_read", library_position: 2 },
  "Winter Post": { status: "want_to_read", library_position: 3 },
});

const aiming = await signUp("Aiming Reader");
await addCopies(aiming.id, await addBooks(aiming.id, [{ title: "The Lantern Keeper", authors: ["Mara Ellison"], page_count: 310 }]), {
  "The Lantern Keeper": { status: "reading", format: "physical", total_pages: 310, progress_percent: 20, started_on: "2026-12-01" },
});

const settling = await signUp("Settling Reader");

const finding = await signUp("Finding Reader");

// The names FriendsPathTest looks for: nobody else's has a word of them.
const asking = await signUp("Odile Harrow");
// Two books of theirs are for friends to see, and one only for them.
const forFriends = { status: "finished", progress_percent: 100, started_on: "2026-11-01", finished_on: "2026-11-15" };
const finished = await addCopies(asking.id, await addBooks(asking.id, [
  { title: "The Copper Orchard", authors: ["Lena Voss"], page_count: 290 },
  { title: "Letters to Nobody", authors: ["Piet Arden"], page_count: 180 },
  { title: "The Drowned Choir", authors: ["Wen Aldous"], page_count: 350 },
]), {
  "The Copper Orchard": { ...forFriends, private: false }, "Letters to Nobody": { ...forFriends, private: true },
  "The Drowned Choir": { ...forFriends, private: false, review: "The bell ringer did it.", review_has_spoilers: true },
});
// The private one is in their Top 8 too, where only they see it.
await dress(asking, { backdrop: "rain", accent: "sky", status_text: "Counting the bells" }, [finished[2], finished[1]], finished[2]);
// What they thought of each comes after, as it does in the app: stars a book arrives with are no news to anybody.
for (const [at, review] of ["Slow to start, then I couldn't stop.", "The last letter is mine."].entries()) {
  await ask(`/rest/v1/user_books?id=eq.${finished[at].id}`, "PATCH", { rating: 9, review });
}
const asked = await signUp("Bram Castellan");
await addCopies(asked.id, await addBooks(asked.id, [{ title: "The Salt Almanac", authors: ["Ida Renn"], page_count: 400 }]), {
  "The Salt Almanac": { status: "reading", format: "physical", total_pages: 400, progress_percent: 10, started_on: "2026-12-10" },
});
const stranger = await signUp("Perpetua Lind");
const strange = await addCopies(stranger.id, await addBooks(stranger.id, [{ title: "The Quiet Ferry", authors: ["Anselm Roe"], page_count: 260 }, { title: "Ropewalk", authors: ["Anselm Roe"], page_count: 240 }]), {
  "The Quiet Ferry": { status: "reading", format: "physical", total_pages: 260, progress_percent: 30, started_on: "2026-12-05" },
  Ropewalk: { status: "finished", progress_percent: 100, started_on: "2026-09-01", finished_on: "2026-09-09", review: "I'd walk it again." },
});
await dress(stranger, { backdrop: "rain", accent: "sky" }, strange, strange[1]);

// Somebody of the asked reader's, whom the asking one shouldn't see after them on the same phone.
await add("friendships", { requester_id: stranger.id, addressee_id: asked.id, status: "accepted", responded_at: new Date().toISOString() });

// The names FriendsPathTest looks for aren't among these either.
const dressing = await signUp("Dressing Reader");
await addCopies(dressing.id, await addBooks(dressing.id, [
  { title: "Harbor Lights", authors: ["Ida Moss"], page_count: 300 },
  { title: "Winter Post", authors: ["Tomas Reyes"], page_count: 210 },
]), {
  "Harbor Lights": { status: "want_to_read" },
  "Winter Post": { status: "finished", progress_percent: 100, rating: 8, started_on: "2026-11-01", finished_on: "2026-11-09" },
});
const watching = await signUp("Watching Reader");
await add("friendships", { requester_id: watching.id, addressee_id: dressing.id, status: "accepted", responded_at: new Date().toISOString() });

const earning = await signUp("Earning Reader");
await addCopies(earning.id, await addBooks(earning.id, [{ title: "The Lantern Keeper", authors: ["Mara Ellison"], page_count: 310 }]), {
  "The Lantern Keeper": { status: "reading", format: "physical", total_pages: 310, progress_percent: 90, started_on: "2026-12-01" },
});
await add("friendships", { requester_id: watching.id, addressee_id: earning.id, status: "accepted", responded_at: new Date().toISOString() });

const making = await signUp("Making Reader", undefined, true);
await addCopies(making.id, await addBooks(making.id, [{ title: "Harbor Lights", authors: ["Ida Moss"], page_count: 300 }]), {
  "Harbor Lights": { status: "reading", format: "physical", total_pages: 300, progress_percent: 40, started_on: "2026-12-01" },
});

// The names ClubsPathTest looks for. Both are in the book their club will read.
const starting = await signUp("Gwendolyn Ferris");
const joining = await signUp("Joss Whitlock");
const clubRead = await addBooks(starting.id, [{ title: "The Tidal Clock", authors: ["Ines Duarte"], page_count: 200 }]);
for (const [who, progress_percent] of [[starting, 30], [joining, 60]]) {
  await addCopies(who.id, clubRead, { "The Tidal Clock": { status: "reading", format: "physical", total_pages: 200, progress_percent, started_on: "2026-12-01" } });
}

// The names DiscussionPathTest looks for. They're as far into their book as the test counts on.
const leading = await signUp("Maren Oakes");
const trailing = await signUp("Tobias Wren");
const talkedOf = await addBooks(leading.id, [{ title: "The Hollow Bell", authors: ["Ida Renn"], page_count: 200 }]);
for (const [who, progress_percent] of [[leading, 60], [trailing, 30]]) {
  await addCopies(who.id, talkedOf, { "The Hollow Bell": { status: "reading", format: "physical", total_pages: 200, progress_percent, started_on: "2026-12-01" } });
}

// The names MeetingsPathTest looks for.
const hosting = await signUp("Wilhelmina Pryce");
const coming = await signUp("Anders Toll");
const metAbout = await addBooks(hosting.id, [{ title: "The Glass Harbor", authors: ["Mara Ellison"], page_count: 200 }]);
for (const who of [hosting, coming]) {
  await addCopies(who.id, metAbout, { "The Glass Harbor": { status: "reading", format: "physical", total_pages: 200, progress_percent: 30, started_on: "2026-12-01" } });
}

// The names DecidingPathTest looks for. Both want to read one book, and each another.
const deciding = await signUp("Cordelia Vance");
const voting = await signUp("Rufus Marlow");
const decidedOn = await addBooks(deciding.id, [
  { title: "The Paper Lighthouse", authors: ["Wen Aldous"], page_count: 200 },
  { title: "Winter Almanac", authors: ["Ida Renn"], page_count: 240 },
  { title: "The Ninth Ferry", authors: ["Piet Arden"], page_count: 310 },
  { title: "Saltmarsh", authors: ["Lena Voss"], page_count: 280 },
]);
for (const [who, other] of [[deciding, "The Ninth Ferry"], [voting, "Saltmarsh"]]) {
  await addCopies(who.id, decidedOn, {
    "The Paper Lighthouse": { status: "reading", format: "physical", total_pages: 200, progress_percent: 30, started_on: "2026-12-01" },
    "Winter Almanac": { status: "want_to_read" }, [other]: { status: "want_to_read" },
  });
}

// The names VotePathTest looks for. Both bring what they want to read: one book is on both lists.
const running = await signUp("Clementine Rook");
const ranking = await signUp("Barnaby Stell");
const pickedFrom = await addBooks(running.id, [
  { title: "The Weathervane", authors: ["Wen Aldous"], page_count: 200 },
  { title: "Amber Cartography", authors: ["Ida Renn"], page_count: 260 },
  { title: "Nightjar Street", authors: ["Piet Arden"], page_count: 300 },
  { title: "A Hive of Glass", authors: ["Lena Voss"], page_count: 220 },
]);
for (const [who, other] of [[running, "Nightjar Street"], [ranking, "A Hive of Glass"]]) {
  await addCopies(who.id, pickedFrom, {
    "The Weathervane": { status: "reading", format: "physical", total_pages: 200, progress_percent: 30, started_on: "2026-12-01" },
    "Amber Cartography": { status: "want_to_read" }, [other]: { status: "want_to_read" },
  });
}

// The names ClubLibraryPathTest looks for. What they put in their club's library is in nobody's yet.
const adding = await signUp("Philippa Crane");
const opening = await signUp("Jasper Nunn");
const stood = await addBooks(adding.id, [{ title: "The Glasshouse Tide", authors: ["Wen Aldous"], page_count: 200 }]);
for (const who of [adding, opening]) {
  await addCopies(who.id, stood, { "The Glasshouse Tide": { status: "reading", format: "physical", total_pages: 200, progress_percent: 30, started_on: "2026-12-01" } });
}

// The names ClubGoalPathTest looks for. One finished a book today, which is this year whenever it is.
const counting = await signUp("Ottoline Marsh");
const helping = await signUp("Casper Quill");
const together = await addBooks(counting.id, [
  { title: "The Tin Observatory", authors: ["Ida Renn"], page_count: 200 },
  { title: "Forty Winters", authors: ["Piet Arden"], page_count: 240 },
]);
const midway = { status: "reading", format: "physical", total_pages: 200, progress_percent: 30, started_on: "2026-12-01" };
const today = new Date().toISOString().slice(0, 10);
await addCopies(counting.id, together, { "The Tin Observatory": midway });
await addCopies(helping.id, together, { "The Tin Observatory": midway, "Forty Winters": { status: "finished", progress_percent: 100, started_on: "2026-12-01", finished_on: today } });

// The one that reads in the club that ClubRoomPathTest decorates.
const furnishing = await signUp("Hester Vale");
const calling = await signUp("Osric Penn");
const lit = await addBooks(furnishing.id, [{ title: "The Lantern Keepers", authors: ["Mara Teel"], page_count: 200 }]);
for (const who of [furnishing, calling]) await addCopies(who.id, lit, { "The Lantern Keepers": midway });

// The names ShowingPathTest looks for. The club votes on two that wait on one's shelf, and the other joins for that.
const sharing = await signUp("Thaddeus Bly");
const following = await signUp("Winifred Sole");
const shown = await addBooks(sharing.id, [
  { title: "The Kite Ledger", authors: ["Wen Aldous"], page_count: 200 },
  { title: "Copper Tidings", authors: ["Ione Marsh"], page_count: 260 },
  { title: "A Field of Lanterns", authors: ["Piet Arden"], page_count: 300 },
]);
await addCopies(sharing.id, shown, {
  "The Kite Ledger": { status: "reading", format: "physical", total_pages: 200, progress_percent: 30, started_on: "2026-12-01" },
  "Copper Tidings": { status: "want_to_read" }, "A Field of Lanterns": { status: "want_to_read" },
});

// The names LeaguePathTest looks for: friends in one book, which one of them keeps to themselves.
const racing = await signUp("Leopold Hatch");
const chasing = await signUp("Imogen Frost");
const raced = await addBooks(racing.id, [{ title: "The Long Meadow", authors: ["Ida Renn"], page_count: 200 }]);
await addCopies(racing.id, raced, { "The Long Meadow": { ...midway, private: true } });
await addCopies(chasing.id, raced, { "The Long Meadow": midway });
await add("friendships", { requester_id: racing.id, addressee_id: chasing.id, status: "accepted", responded_at: new Date().toISOString() });

// The names NotesPathTest looks for: friends in one book, and one of them has finished another.
const sending = await signUp("Delphine Ashby");
const receiving = await signUp("Magnus Thorne");
const passedOn = await addBooks(sending.id, [
  { title: "The Night Archive", authors: ["Ida Renn"], page_count: 200 },
  { title: "The Clockwork Pear", authors: ["Piet Arden"], page_count: 240 },
]);
await addCopies(sending.id, passedOn, { "The Night Archive": { ...midway, progress_percent: 60 }, "The Clockwork Pear": { status: "finished", progress_percent: 100, started_on: "2026-11-01", finished_on: "2026-11-15" } });
await addCopies(receiving.id, passedOn, { "The Night Archive": midway });
await add("friendships", { requester_id: sending.id, addressee_id: receiving.id, status: "accepted", responded_at: new Date().toISOString() });

// The names BuddyReadPathTest looks for: friends who are as far as each other in one book.
const pacing = await signUp("Ottilie Brandt");
const keeping = await signUp("Silas Merrow");
const shared = await addBooks(pacing.id, [{ title: "The Glass Orchard", authors: ["Ida Renn"], page_count: 200 }]);
// Not yet where the first of four weeks ends.
for (const who of [pacing, keeping]) await addCopies(who.id, shared, { "The Glass Orchard": { ...midway, progress_percent: 10 } });
await add("friendships", { requester_id: pacing.id, addressee_id: keeping.id, status: "accepted", responded_at: new Date().toISOString() });

// The names LendingPathTest looks for: friends, one of whom has a paper book to lend.
const lending = await signUp("Euphemia Drake");
const borrowing = await signUp("Lucian Moor");
const lent = await addBooks(lending.id, [
  { title: "A Ladder of Rain", authors: ["Ida Renn"], page_count: 200 },
  { title: "The Marble Heron", authors: ["Wen Aldous"], page_count: 220 },
]);
await addCopies(lending.id, lent, { "A Ladder of Rain": midway, "The Marble Heron": { status: "finished", format: "physical", total_pages: 220, progress_percent: 100, started_on: "2026-11-01", finished_on: "2026-11-15" } });
await addCopies(borrowing.id, lent, { "A Ladder of Rain": midway });
await add("friendships", { requester_id: lending.id, addressee_id: borrowing.id, status: "accepted", responded_at: new Date().toISOString() });

// The names SharedShelfPathTest looks for: friends, one of whom has a shelf to share, with a book on it that nobody else may know of.
const gathering = await signUp("Agatha Pell");
const visiting = await signUp("Cosmo Fenn");
const lamps = await addBooks(gathering.id, [
  { title: "The Lamp Tender", authors: ["Nora Quay"], page_count: 260 },
  { title: "The Quiet Ledger", authors: ["Abel Strand"], page_count: 190 },
  { title: "Cold Harbor Hymns", authors: ["Piet Sorel"], page_count: 310 },
  { title: "Letters to a Ferryman", authors: ["Ines Vogt"], page_count: 230 },
]);
const read = { status: "finished", progress_percent: 100, started_on: "2026-11-01", finished_on: "2026-11-15" };
const onTheShelf = await addCopies(gathering.id, lamps, { "The Lamp Tender": { ...read, private: false }, "The Quiet Ledger": { ...read, private: true }, "Cold Harbor Hymns": { ...read, private: false } });
await addCopies(visiting.id, lamps, { "The Lamp Tender": read, "Letters to a Ferryman": read });
const [fog] = await add("collections", { user_id: gathering.id, name: "Lamps in the fog" });
await add("collection_books", onTheShelf.map((copy, i) => ({ collection_id: fog.id, user_book_id: copy.id, position: i + 1 })));
await add("friendships", { requester_id: gathering.id, addressee_id: visiting.id, status: "accepted", responded_at: new Date().toISOString() });

// The names GiveBookPathTest looks for: friends, one of whom wants a book that's sold in print (e2e/outside-world.mjs).
const giving = await signUp("Rosalind Ames");
const wishing = await signUp("Hollis Crewe");
await addCopies(wishing.id, await addBooks(wishing.id, [{ title: "The Kite Maker", authors: ["Wren Aldous"], page_count: 280, open_library_id: "OL900004W" }]), { "The Kite Maker": { status: "want_to_read" } });
await add("friendships", { requester_id: giving.id, addressee_id: wishing.id, status: "accepted", responded_at: new Date().toISOString() });

// The names PastBooksPathTest looks for: the one who runs a club, whom Home asks for a goal, and a member of it.
const remembering = await signUp("Ephraim Holt", undefined, false, true);
const listening = await signUp("Saskia Voss");
const bell = await addBooks(remembering.id, [{ title: "The Bell at Farrow", authors: ["Nell Strand"], page_count: 300 }]);
for (const who of [remembering, listening]) await addCopies(who.id, bell, { "The Bell at Farrow": midway });

// The names NotificationsPathTest looks for: friends, one of whom recommends the other a book and cheers their reading.
const telling = await signUp("Beatrix Lorne");
const hearing = await signUp("Alistair Gage");
await addCopies(telling.id, await addBooks(telling.id, [{ title: "The Salt Almanac", authors: ["Mira Holt"], page_count: 240 }]), { "The Salt Almanac": { status: "finished", progress_percent: 100, started_on: "2026-11-01", finished_on: "2026-11-15" } });
await addCopies(hearing.id, await addBooks(hearing.id, [{ title: "The Copper Tide", authors: ["Jory Penhale"], page_count: 200 }]), { "The Copper Tide": midway });
await add("friendships", { requester_id: telling.id, addressee_id: hearing.id, status: "accepted", responded_at: new Date().toISOString() });

// The names ChatPathTest looks for: friends who read the same book, one of them further along.
const writing = await signUp("Ronan Vey");
const answering = await signUp("Sabine Holloway");
const signal = await addBooks(writing.id, [{ title: "The Night Signal", authors: ["Edda Brook"], page_count: 200 }]);
await addCopies(writing.id, signal, { "The Night Signal": midway });
await addCopies(answering.id, signal, { "The Night Signal": { ...midway, progress_percent: 60 } });
await add("friendships", { requester_id: writing.id, addressee_id: answering.id, status: "accepted", responded_at: new Date().toISOString() });

// Two friends: one's phone is told when the other writes.
const waiting = await signUp("Isolde Farrow");
const knocking = await signUp("Percival Dunn");
await add("friendships", { requester_id: waiting.id, addressee_id: knocking.id, status: "accepted", responded_at: new Date().toISOString() });

// Everybody has every achievement already and has seen it, or the card for a new one would lie over what a test
// looks at. Two have yet to get their first: it's what their tests are about.
const stamps = await ask("/rest/v1/achievements?select=key,thresholds,yearly", "GET");
const year = new Date().getFullYear();
const seen_at = "2026-01-01T12:00:00Z";
for (const who of [back, booked, shelving, stacking, arranging, dragging, aiming, settling, finding, asking, asked, stranger, dressing, watching, earning, making, starting, joining, leading, trailing, hosting, coming, deciding, voting, running, ranking, adding, opening, counting, helping, furnishing, calling, sharing, following, racing, chasing, sending, receiving, pacing, keeping, lending, borrowing, gathering, visiting, giving, wishing, remembering, listening, telling, hearing, writing, answering, waiting, knocking]) {
  const has = [stacking, earning].includes(who) ? stamps.filter((stamp) => stamp.key !== "bookworm") : stamps;
  await add("user_achievements", has.flatMap(({ key, thresholds, yearly }) =>
    (yearly ? [year - 1, year, year + 1] : thresholds.map((_, i) => i + 1)).map((level) => ({ user_id: who.id, key, level, earned_at: seen_at, seen_at, backfilled: true }))));
}

const args = {
  key: publishable, email: back.email, password: back.password, userId: back.id,
  bookedEmail: booked.email, bookedPassword: booked.password, bookedUserId: booked.id,
  shelvingEmail: shelving.email, shelvingPassword: shelving.password, shelvingUserId: shelving.id,
  arrangingEmail: arranging.email, arrangingPassword: arranging.password, arrangingUserId: arranging.id,
  stackingEmail: stacking.email, stackingPassword: stacking.password, stackingUserId: stacking.id,
  draggingEmail: dragging.email, draggingPassword: dragging.password, draggingUserId: dragging.id,
  aimingEmail: aiming.email, aimingPassword: aiming.password, aimingUserId: aiming.id,
  settlingEmail: settling.email, settlingPassword: settling.password, settlingUserId: settling.id,
  findingEmail: finding.email, findingPassword: finding.password, findingUserId: finding.id,
  askingEmail: asking.email, askingPassword: asking.password, askingUserId: asking.id,
  askedEmail: asked.email, askedPassword: asked.password, askedUserId: asked.id,
  strangerEmail: stranger.email, strangerPassword: stranger.password, strangerUserId: stranger.id,
  dressingEmail: dressing.email, dressingPassword: dressing.password, dressingUserId: dressing.id,
  watchingEmail: watching.email, watchingPassword: watching.password, watchingUserId: watching.id,
  earningEmail: earning.email, earningPassword: earning.password, earningUserId: earning.id,
  makingEmail: making.email, makingPassword: making.password, makingUserId: making.id,
  startingEmail: starting.email, startingPassword: starting.password, startingUserId: starting.id,
  joiningEmail: joining.email, joiningPassword: joining.password, joiningUserId: joining.id,
  leadingEmail: leading.email, leadingPassword: leading.password, leadingUserId: leading.id,
  trailingEmail: trailing.email, trailingPassword: trailing.password, trailingUserId: trailing.id,
  hostingEmail: hosting.email, hostingPassword: hosting.password, hostingUserId: hosting.id,
  comingEmail: coming.email, comingPassword: coming.password, comingUserId: coming.id,
  decidingEmail: deciding.email, decidingPassword: deciding.password, decidingUserId: deciding.id,
  votingEmail: voting.email, votingPassword: voting.password, votingUserId: voting.id,
  runningEmail: running.email, runningPassword: running.password, runningUserId: running.id,
  rankingEmail: ranking.email, rankingPassword: ranking.password, rankingUserId: ranking.id,
  addingEmail: adding.email, addingPassword: adding.password, addingUserId: adding.id,
  openingEmail: opening.email, openingPassword: opening.password, openingUserId: opening.id,
  countingEmail: counting.email, countingPassword: counting.password, countingUserId: counting.id,
  helpingEmail: helping.email, helpingPassword: helping.password, helpingUserId: helping.id,
  furnishingEmail: furnishing.email, furnishingPassword: furnishing.password, furnishingUserId: furnishing.id,
  callingEmail: calling.email, callingPassword: calling.password, callingUserId: calling.id,
  sharingEmail: sharing.email, sharingPassword: sharing.password, sharingUserId: sharing.id,
  followingEmail: following.email, followingPassword: following.password, followingUserId: following.id,
  racingEmail: racing.email, racingPassword: racing.password, racingUserId: racing.id,
  chasingEmail: chasing.email, chasingPassword: chasing.password, chasingUserId: chasing.id,
  sendingEmail: sending.email, sendingPassword: sending.password, sendingUserId: sending.id,
  receivingEmail: receiving.email, receivingPassword: receiving.password, receivingUserId: receiving.id,
  pacingEmail: pacing.email, pacingPassword: pacing.password, pacingUserId: pacing.id,
  keepingEmail: keeping.email, keepingPassword: keeping.password, keepingUserId: keeping.id,
  lendingEmail: lending.email, lendingPassword: lending.password, lendingUserId: lending.id,
  borrowingEmail: borrowing.email, borrowingPassword: borrowing.password, borrowingUserId: borrowing.id,
  gatheringEmail: gathering.email, gatheringPassword: gathering.password, gatheringUserId: gathering.id,
  visitingEmail: visiting.email, visitingPassword: visiting.password, visitingUserId: visiting.id,
  givingEmail: giving.email, givingPassword: giving.password, givingUserId: giving.id,
  wishingEmail: wishing.email, wishingPassword: wishing.password, wishingUserId: wishing.id,
  rememberingEmail: remembering.email, rememberingPassword: remembering.password, rememberingUserId: remembering.id,
  listeningEmail: listening.email, listeningPassword: listening.password, listeningUserId: listening.id,
  tellingEmail: telling.email, tellingPassword: telling.password, tellingUserId: telling.id,
  hearingEmail: hearing.email, hearingPassword: hearing.password, hearingUserId: hearing.id,
  writingEmail: writing.email, writingPassword: writing.password, writingUserId: writing.id,
  answeringEmail: answering.email, answeringPassword: answering.password, answeringUserId: answering.id,
  waitingEmail: waiting.email, waitingPassword: waiting.password, waitingUserId: waiting.id,
  knockingEmail: knocking.email, knockingPassword: knocking.password, knockingUserId: knocking.id,
};
console.log(Object.entries(args).map(([name, value]) => `-Pandroid.testInstrumentationRunnerArguments.${name}=${value}`).join(" "));
