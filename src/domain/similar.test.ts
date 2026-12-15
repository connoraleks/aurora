import { describe, expect, it } from "vitest";
import {
  bestBlend,
  blendProfiles,
  closestSeed,
  isCollection,
  parseEditionSeries,
  parseSimilarWorks,
  rankSimilar,
  seriesFromEditions,
  sharedNote,
  similarBooks,
  similarQuery,
  similarReason,
  subjectProfile,
  tidySubject,
  titleList,
} from "./similar";
import { isOddEdition } from "./discovery";

const doc = (key: string, title: string, author: string, subject: string[], rating = 4.2, count = 300) => ({
  key: `/works/${key}`,
  title,
  author_name: [author],
  ratings_average: rating,
  ratings_count: count,
  subject,
});

const HAIL_MARY = [
  "Science fiction",
  "Fiction, science fiction, general",
  "Space flight",
  "Interplanetary voyages",
  "Survival",
  "Astronauts",
  "Extraterrestrial beings",
  "Amnesia",
  "nyt:hardcover-fiction=2021-05-23",
  "Ciencia ficción",
];

describe("tidySubject", () => {
  it("drops list tags, foreign words and bare genres", () => {
    expect(tidySubject("nyt:hardcover-fiction=2021-05-23")).toBeNull();
    expect(tidySubject("Ciencia ficción")).toBeNull();
    expect(tidySubject("New York Times bestseller")).toBeNull();
  });

  it("keeps the last part of a genre path and merges synonyms", () => {
    expect(tidySubject("Fiction / Science Fiction / Hard Science Fiction")).toBe("hard science fiction");
    expect(tidySubject("Interplanetary voyages")).toBe("space flight");
    expect(tidySubject("Manned space flight")).toBe("space flight");
    expect(tidySubject("Married people -- Fiction")).toBe("marriage");
  });
});

describe("subjectProfile", () => {
  it("separates specific subjects from broad genres", () => {
    const p = subjectProfile(HAIL_MARY);
    expect(p.fiction).toBe(true);
    expect(p.genres).toContain("science-fiction");
    expect(p.specific).toEqual(expect.arrayContaining(["space flight", "survival", "astronauts", "amnesia"]));
    // "Interplanetary voyages" and "Space flight" are the same thing, counted once.
    expect(p.specific.filter((s) => s === "space flight")).toHaveLength(1);
    expect(p.specific).not.toContain("science fiction");
  });

  it("builds a search for the specific subjects, fiction only", () => {
    const q = similarQuery(["space flight", "survival"], true);
    expect(q).toBe('(subject:"space flight" OR subject:"survival") AND subject:"fiction"');
  });
});

describe("rankSimilar", () => {
  const seed = subjectProfile(HAIL_MARY);
  const works = parseSimilarWorks({
    docs: [
      doc("OL1W", "The Martian", "Andy Weir", ["Science fiction", "Space flight", "Survival", "Astronauts", "Mars"]),
      doc("OL2W", "Dune", "Frank Herbert", ["Science fiction", "Deserts", "Politics"]),
      doc("OL3W", "Seveneves", "Neal Stephenson", ["Science fiction", "Space flight", "Survival"], 3.9),
      doc("OL4W", "Hatchet", "Gary Paulsen", ["Fiction", "Survival", "Wilderness", "Juvenile fiction", "Children"]),
      doc("OL5W", "Mars Trilogy Box Set", "Kim Stanley Robinson", ["Science fiction", "Space flight", "Survival"]),
      doc("OL6W", "Space Flight Handbook", "N. Author", ["Space flight", "Astronauts", "Survival"]),
      doc("OL7W", "A Fantasy Voyage", "F. Writer", ["Fantasy", "Fiction", "Space flight", "Survival", "Dragons"]),
    ],
  });

  it("ranks by shared specific subjects and drops weak or wrong-kind matches", () => {
    const ranked = rankSimilar(seed, works);
    const titles = ranked.map((m) => m.work.candidate.title);
    expect(titles[0]).toBe("The Martian");
    expect(titles).toContain("Seveneves");
    // One shared subject isn't enough; non-fiction, box sets and other defining genres are out.
    expect(titles).not.toContain("Dune");
    expect(titles).not.toContain("Space Flight Handbook");
    expect(titles).not.toContain("Mars Trilogy Box Set");
    expect(titles).not.toContain("A Fantasy Voyage");
    expect(titles).not.toContain("Hatchet");
    expect(ranked[0].shared).toEqual(expect.arrayContaining(["space flight", "survival", "astronauts"]));
  });

  it("sinks books about what the reader disliked", () => {
    const plain = rankSimilar(seed, works).map((m) => m.work.candidate.title);
    const sunk = rankSimilar(seed, works, { disliked: new Set(["astronauts", "mars"]) }).map(
      (m) => m.work.candidate.title,
    );
    expect(plain.indexOf("The Martian")).toBeLessThan(plain.indexOf("Seveneves"));
    expect(sunk.indexOf("The Martian")).toBeGreaterThan(sunk.indexOf("Seveneves"));
  });

  it("leaves out the seed itself and loosens up when there are few matches", () => {
    expect(rankSimilar(seed, works, { exclude: new Set(["OL1W"]) }).map((m) => m.work.candidate.title)).not.toContain(
      "The Martian",
    );
    const loose = similarBooks(seed, works, {}, 8).map((m) => m.work.candidate.title);
    expect(loose).toContain("The Martian");
  });
});

describe("series from editions", () => {
  it("reads the many ways editions number a series", () => {
    expect(parseEditionSeries("The Expanse, Book 5")).toEqual({ name: "The Expanse", position: 5 });
    expect(parseEditionSeries("Liveship traders -- bk. II")).toEqual({ name: "Liveship traders", position: 2 });
    expect(parseEditionSeries("The First Law (2)")).toEqual({ name: "The First Law", position: 2 });
    expect(parseEditionSeries("Discworld #12")).toEqual({ name: "Discworld", position: 12 });
    expect(parseEditionSeries("A standalone novel")).toBeNull();
  });

  it("takes the most common answer and ignores publishers' numbered lines", () => {
    const json = {
      entries: [
        { series: ["The Expanse, Book 5"] },
        { series: ["Expanse (5)"] },
        { series: ["The Expanse, Book 5"] },
        { series: ["Orbit paperbacks ; 312"] },
      ],
    };
    expect(seriesFromEditions(json)).toEqual({ name: "The Expanse", position: 5 });
    expect(seriesFromEditions({ entries: [{ series: ["Penguin classics ; 7"] }] })).toBeNull();
    expect(seriesFromEditions(null)).toBeNull();
  });
});

describe("words on the card", () => {
  it("says what a match shares with the seed", () => {
    expect(similarReason(["space flight", "survival"], "Project Hail Mary: A Novel")).toBe(
      "Space flight and survival, like Project Hail Mary",
    );
    expect(sharedNote(["space flight", "survival", "astronauts", "amnesia"])).toBe(
      "Shares space flight, survival and astronauts",
    );
  });

  it("spots box sets and collections", () => {
    expect(isCollection("The Expanse Box Set: Books 1-3")).toBe(true);
    expect(isCollection("The Complete Sherlock Holmes")).toBe(true);
    expect(isCollection("The Martian")).toBe(false);
  });

  it("spots odd editions: several titles in one, bilingual copies, study guides", () => {
    expect(
      isCollection(
        "Works (Hitch Hiker's Guide to the Galaxy / Restaurant at the End of the Universe / Life, the Universe and Everything / So Long, and Thanks for All the Fish / Mostly Harmless / Young Zaphod Plays it Safe)",
      ),
    ).toBe(true);
    expect(isCollection("The Ultimate Hitchhiker's Guide")).toBe(true);
    expect(isCollection("Le Petit Prince / The Little Prince")).toBe(true);
    expect(isCollection("Dune", "Books 1-3")).toBe(true);
    expect(isCollection("Mistborn", "3-in-1 Edition")).toBe(true);
    expect(isCollection("SparkNotes: 1984")).toBe(true);
    expect(isCollection("Three Novels")).toBe(true);
    for (const real of [
      "The Hitchhiker's Guide to the Galaxy",
      "Life, the Universe and Everything",
      "The Three-Body Problem",
      "Six of Crows",
      "The Selection",
      "Works of Love",
      "S/Z",
      "The Collector",
    ]) {
      expect(isCollection(real), real).toBe(false);
    }
  });

  it("keeps comics' collected editions and omnibuses", () => {
    expect(isOddEdition("Saga: Compendium One", null, ["graphic-novels"])).toBe(false);
    expect(isOddEdition("Saga Deluxe Edition Volumes 1-3", null, [], true)).toBe(false);
    expect(isOddEdition("The Expanse Box Set: Books 1-3", null, ["science-fiction"])).toBe(true);
  });
});

describe("several favourites at once", () => {
  const martian = subjectProfile(["Science fiction", "Space flight", "Survival", "Mars", "Astronauts"]);
  const hailMary = subjectProfile(HAIL_MARY);
  const circe = subjectProfile(["Fiction", "Fantasy", "Witches", "Greek mythology", "Islands"]);

  it("keeps what two or more of them share", () => {
    const blend = blendProfiles([martian, hailMary, circe]);
    expect(blend?.specific).toEqual(["space flight", "survival", "astronauts"]);
    expect(blend?.fiction).toBe(true);
    expect(blendProfiles([martian, circe])).toBeNull();
    expect(blendProfiles([martian])).toBeNull();
  });

  it("falls back to the closest pair, then the best-known single favourite", () => {
    const gone = subjectProfile(["Fiction", "Marriage", "Missing persons", "Psychological fiction"]);
    expect(bestBlend([martian, hailMary, circe])?.members).toEqual([0, 1]);
    expect(bestBlend([circe, martian, gone, hailMary])?.members).toEqual([1, 3]);
    expect(bestBlend([gone, circe])?.members).toEqual([1]);
    expect(bestBlend([subjectProfile(["Fiction"])])).toBeNull();
  });

  it("names the favourite each match is most like", () => {
    const seeds = [
      { title: "The Martian", profile: martian },
      { title: "Circe", profile: circe },
    ];
    expect(closestSeed(["witches", "islands", "survival"], seeds)).toEqual({
      seed: seeds[1],
      shared: ["witches", "islands"],
    });
    expect(closestSeed(["dragons"], seeds)).toBeNull();
  });

  it("lists titles briefly", () => {
    expect(titleList(["Piranesi"])).toBe("Piranesi");
    expect(titleList(["Piranesi", "Circe: A Novel"])).toBe("Piranesi and Circe");
    expect(titleList(["A", "B", "C"])).toBe("A, B and C");
    expect(titleList(["A", "B", "C", "D"])).toBe("A, B and 2 more");
  });
});

describe("language-learning subjects", () => {
  it("are shelving noise, never a match or a reason", () => {
    expect(tidySubject("Textbooks for foreign speakers")).toBeNull();
    expect(tidySubject("Readers for new literates")).toBeNull();
    expect(tidySubject("English language -- Textbooks for foreign speakers")).toBeNull();
    expect(tidySubject("Vampires")).toBe("vampires");
  });
});
