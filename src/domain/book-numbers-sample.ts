/**
 * The sample reader's finished books, for the iPhone app's sample library (its pictures and
 * click-through tests). Every title and name is made up, as in ShowcaseFixtures.swift; the
 * few old classics are the ones its club library holds.
 *
 * book-numbers-sample.test.ts counts these with the real rules and writes the answers into
 * ios/Aurora/Debug/ShowcaseNumbers.swift, so the app's sample is what the website would send.
 */
import type { ReadingFormat } from "./progress";
import type { NumbersBook } from "./book-numbers";

/** The ids ShowcaseFixtures.id(n) gives. */
const id = (n: number): string => `00000000-0000-4000-8000-${String(n).padStart(12, "0")}`;

type Row = [
  n: number,
  title: string,
  author: string,
  genre: string | null,
  published: number,
  pages: number,
  format: ReadingFormat,
  rating: number | null,
  finishedOn: string,
  hours?: number,
];

const ROWS: Row[] = [
  // 2026. Hollow Pines (104), Salt and Starlight (105) and Frankenstein (121) are books of the sample library.
  [104, "Hollow Pines", "R. J. Okafor", "mystery", 2021, 296, "physical", 8, "2026-12-10"],
  [105, "Salt and Starlight", "June Hartley", "fantasy", 2019, 352, "ebook", 10, "2026-11-19"],
  [9001, "The Ninth Lantern", "Mara Ellison", "fantasy", 2022, 412, "physical", 9, "2026-11-02"],
  [9002, "Lanterns at Low Tide", "Mara Ellison", "fantasy", 2020, 388, "ebook", 9, "2026-09-14"],
  [9003, "The Keeper's Daughter", "Mara Ellison", "fantasy", 2018, 344, "audiobook", 8, "2026-07-21", 11],
  [9004, "A Crown of Brine", "June Hartley", "fantasy", 2021, 468, "physical", 8, "2026-06-30"],
  [9005, "Ashfall Road", "June Hartley", "fantasy", 2023, 512, "ebook", 7, "2026-10-05"],
  [9006, "Winter Engines", "Theo Vance", "science-fiction", 2016, 304, "physical", 8, "2026-02-11"],
  [9007, "The Quiet Orbit", "Theo Vance", "science-fiction", 2019, 336, "audiobook", 9, "2026-03-28", 10],
  [9008, "Signal Fires", "Theo Vance", "science-fiction", 2024, 420, "ebook", 7, "2026-08-17"],
  [9009, "Low Gravity Hymns", "Dara Okonkwo", "science-fiction", 2011, 276, "physical", 6, "2026-05-09"],
  [9010, "The Paper Garden", "R. J. Okafor", "mystery", 2017, 318, "ebook", 9, "2026-04-02"],
  [9011, "Nine Bells for Marrow Lane", "R. J. Okafor", "mystery", 2023, 364, "audiobook", 8, "2026-10-27", 11.5],
  [9012, "A Small Matter of Keys", "Odile Brandt", "mystery", 1998, 244, "physical", 7, "2026-01-19"],
  [9013, "The Cartographer's Winter", "Ines Calder", "historical-fiction", 2015, 452, "physical", 10, "2026-03-08"],
  [9014, "Harbor of Clocks", "Ines Calder", "historical-fiction", 2012, 398, "ebook", 8, "2026-06-12"],
  [9015, "Thread and Thimble", "Odile Brandt", "historical-fiction", 2004, 286, "physical", null, "2026-08-30"],
  [9016, "The Long Table", "Cal Whitmore", "literary-fiction", 2020, 232, "physical", 8, "2026-01-05"],
  [9017, "Borrowed Weather", "Cal Whitmore", "literary-fiction", 2022, 198, "ebook", 7, "2026-05-25"],
  [9018, "What the Tide Keeps", "Noor Haddad", "literary-fiction", 1987, 264, "physical", 9, "2026-09-01"],
  [9019, "A Field Guide to Slow Mornings", "Noor Haddad", "memoir", 2018, 184, "audiobook", 8, "2026-02-22", 6],
  [9020, "Bright Hours, Dark Rooms", "Selma Ruiz", "memoir", 2021, 312, "ebook", null, "2026-07-04"],
  [9021, "The Salt Roads", "Selma Ruiz", "history", 2009, 624, "physical", 8, "2026-04-20"],
  [9022, "Moth Season", "Dara Okonkwo", "horror", 2014, 288, "ebook", 6, "2026-10-18"],
  [9023, "The Hollow Hour", "Tomas Lind", "horror", 1979, 216, "physical", 7, "2026-11-11"],
  [121, "Frankenstein", "Mary Shelley", "classics", 1818, 280, "ebook", 9, "2026-12-01"],
  [9024, "Notes from a Borrowed Kitchen", "Selma Ruiz", null, 2016, 172, "physical", 7, "2026-12-20"],
  // Earlier years.
  [9030, "The Drowned Library", "Mara Ellison", "fantasy", 2016, 432, "physical", 10, "2025-11-03"],
  [9031, "Static Bloom", "Theo Vance", "science-fiction", 2013, 348, "ebook", 8, "2025-08-14"],
  [123, "Pride and Prejudice", "Jane Austen", "classics", 1813, 432, "audiobook", 9, "2025-05-02", 11.5],
  [124, "Dracula", "Bram Stoker", "classics", 1897, 418, "ebook", 7, "2025-10-30"],
  [122, "The Time Machine", "H. G. Wells", "science-fiction", 1895, 118, "physical", 8, "2024-07-09"],
  [9035, "A Winter of Small Maps", "Ines Calder", "historical-fiction", 2008, 366, "physical", 9, "2024-12-12"],
  [9036, "Kettle Songs", "Noor Haddad", "poetry", 2010, 96, "physical", null, "2024-03-16"],
];

export const SAMPLE_FINISHED: NumbersBook[] = ROWS.map(
  ([n, title, author, genre, publishedYear, pages, format, rating, finishedOn, hours]) => ({
    id: id(n),
    title,
    authors: [author],
    coverUrl: null,
    genre,
    publishedYear,
    pages,
    seconds: hours ? hours * 3600 : null,
    format,
    rating,
    finishedOn,
  }),
);

/** The year the sample reader is in: the page opens on it. */
export const SAMPLE_YEAR = 2026;
