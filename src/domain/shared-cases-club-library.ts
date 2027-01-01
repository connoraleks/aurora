import { ADD_NOTE, clubReadLabel, editionsText, FREE_NOTE, freeBookLabel, openText, placesIn, placeText, yourPlaceText, type LibraryCopy } from "./club-library";
import { libraryStatus } from "./club-hub";
import { librivoxPage, standardEbooksPage } from "./get-a-copy";
import { ask, type SharedCases } from "./shared-cases-ask";
import { labelWords } from "./shared-cases-looks";

/** What a club's library says about its books, and where their free editions are. */

const copy = (over: Partial<LibraryCopy> = {}): LibraryCopy => ({ user_id: "me", book_id: "b", status: "reading", progress_percent: 42, rating: null, ...over });
const COPIES = [
  null,
  copy(),
  copy({ progress_percent: 0 }),
  copy({ progress_percent: 99.9, rating: 8 }),
  copy({ status: "finished", progress_percent: 100 }),
  copy({ status: "finished", progress_percent: 100, rating: 9 }),
  copy({ status: "did_not_finish", progress_percent: 30, rating: 2 }),
  copy({ status: "want_to_read", progress_percent: 0 }),
  copy({ status: "somethingnew", progress_percent: 10 }),
];
const EDITIONS = [
  { ebook: true, audiobook: true },
  { ebook: true, audiobook: false },
  { ebook: false, audiobook: true },
];

export const CLUB_LIBRARY_CASES: Record<string, SharedCases> = {
  "club-library-editions": ask("src/domain/club-library.ts", EDITIONS, (editions) => ({ text: editionsText(editions), open: openText(editions) })),
  "club-library-read": ask("src/domain/club-library.ts", COPIES, (mine) => labelWords(clubReadLabel("Dune", mine))),
  "club-library-free": ask(
    "src/domain/club-library.ts",
    [
      ...COPIES.map((mine) => ({ mine, readers: ["Ana Ruiz"], ...EDITIONS[0] })),
      ...EDITIONS.map((editions) => ({ mine: null, readers: [] as string[], ...editions })),
      { mine: null, readers: ["Mei", "Leo Park"], ...EDITIONS[1] },
      { mine: null, readers: ["Priya Shah", "Leo", "Ana"], ...EDITIONS[2] },
    ],
    ({ mine, readers, ebook, audiobook }) => labelWords(freeBookLabel("Emma", mine, readers, { ebook, audiobook })),
  ),
  "club-library-places": ask(
    "src/domain/club-library.ts",
    [
      [],
      [
        copy({ user_id: "leo", progress_percent: 12.6 }),
        copy({ user_id: "ana", status: "finished", progress_percent: 100 }),
        copy({ user_id: "priya", progress_percent: 99.9 }),
        copy({ user_id: "tie", progress_percent: 12.6 }),
        copy({ user_id: "maya", status: "want_to_read", progress_percent: 0 }),
        copy({ user_id: "gone", status: "did_not_finish", progress_percent: 60 }),
        copy({ user_id: "early", status: "finished", progress_percent: 80 }),
        copy({ user_id: "leo", book_id: "other", progress_percent: 80 }),
      ],
    ],
    (copies) => placesIn("b", copies).map((c) => ({ who: c.user_id, place: placeText(c) })),
  ),
  "club-library-yours": ask("src/domain/club-library.ts", COPIES, yourPlaceText),
  "club-library-pages": ask("src/domain/get-a-copy.ts", [{ ebook: "jane-austen/emma", audiobook: "271" }], ({ ebook, audiobook }) => ({ ebook: standardEbooksPage(ebook), audiobook: librivoxPage(audiobook) })),
  "club-library-notes": ask("src/domain/club-library.ts", ["free", "add"] as const, (which) => (which === "free" ? FREE_NOTE : ADD_NOTE)),
  "club-library-tile": ask("src/domain/club-hub.ts", [0, 1, 2, 200], libraryStatus),
};
