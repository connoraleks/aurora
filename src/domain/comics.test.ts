import { describe, expect, it } from "vitest";
import {
  comicLabel,
  issuePosition,
  issuesThrough,
  kindForSeriesType,
  comicNameTitle,
  parseComicName,
  parseComicQuery,
  parseMetronIssue,
  parseMetronIssueList,
  parseMetronSeriesList,
  collectsLabel,
  collectsReadLine,
  parseReprints,
  rankComicSeries,
  seriesAddedMessage,
  seriesTitle,
  comicSeriesLine,
  type ComicSeries,
} from "./comics";

describe("issue numbers", () => {
  it("sorts by the leading number", () => {
    expect(issuePosition("12")).toBe(12);
    expect(issuePosition("1.5")).toBe(1.5);
    expect(issuePosition("#7")).toBe(7);
    expect(issuePosition("0")).toBe(0);
    expect(issuePosition("1.MU")).toBe(1);
    expect(issuePosition("Annual 1")).toBeNull();
    expect(issuePosition(null)).toBeNull();
  });

  it("labels covers by kind", () => {
    expect(comicLabel("issue", "12")).toBe("#12");
    expect(comicLabel("collected", "3")).toBe("Vol. 3");
    expect(comicLabel("collected", null)).toBe("TPB");
    expect(comicLabel("graphic_novel", null)).toBe("GN");
    expect(comicLabel(null, "3")).toBeNull();
  });
});

describe("parseComicQuery", () => {
  it("splits a trailing issue number", () => {
    expect(parseComicQuery("Saga 12")).toEqual({ series: "Saga", number: "12" });
    expect(parseComicQuery("saga #12")).toEqual({ series: "saga", number: "12" });
    expect(parseComicQuery("Saga")).toEqual({ series: "Saga", number: null });
    // A bare number is a title, not an issue.
    expect(parseComicQuery("1984")).toEqual({ series: "1984", number: null });
  });

  it("reads pasted file names", () => {
    expect(parseComicQuery("Absolute Martian Manhunter v02 - The Agency (2026) (digital) (Son of Ultron-Empire)")).toEqual({
      series: "Absolute Martian Manhunter",
      number: "2",
    });
    expect(parseComicQuery("Saga 012 (2013) (Digital) (Zone-Empire).cbz")).toEqual({ series: "Saga", number: "12" });
  });
});

describe("parseComicName", () => {
  it("cleans scanner file names", () => {
    const name = parseComicName("Absolute Martian Manhunter v02 - The Agency (2026) (digital) (Son of Ultron-Empire).cbz");
    expect(name).toEqual({ series: "Absolute Martian Manhunter", number: null, volume: 2, subtitle: "The Agency", year: 2026 });
    expect(comicNameTitle(name)).toBe("Absolute Martian Manhunter Vol. 2: The Agency");
    expect(comicNameTitle(parseComicName("Batman_125_(2022)_[digital].cbr"))).toBe("Batman #125");
    expect(comicNameTitle(parseComicName("Saga v01 003 (2012).cbz"))).toBe("Saga #3");
    expect(comicNameTitle(parseComicName("Watchmen (1987).pdf"))).toBe("Watchmen");
    expect(comicNameTitle(parseComicName("Akira Volume 1"))).toBe("Akira Vol. 1");
  });
});

describe("Metron", () => {
  const seriesList = {
    count: 2,
    results: [
      {
        id: 77,
        series: "Saga (2012)",
        year_began: 2012,
        year_end: null,
        issue_count: 72,
        volume: 1,
        publisher: { id: 1, name: "Image" },
        series_type: { id: 1, name: "Ongoing Series" },
        modified: "2025-01-01T00:00:00Z",
      },
      { id: 78, series: "Saga Deluxe Edition (2014)", series_type: { name: "Hard Cover" }, publisher: { name: "Image" } },
      { id: "bad" },
    ],
  };

  it("reads series and what kind they make", () => {
    const list = parseMetronSeriesList(seriesList);
    expect(list).toHaveLength(2);
    expect(list[0]).toMatchObject({ metronSeriesId: "77", name: "Saga (2012)", publisher: "Image", issueCount: 72, kind: "issue" });
    expect(list[1].kind).toBe("collected");
    expect(kindForSeriesType("Graphic Novel")).toBe("graphic_novel");
    expect(kindForSeriesType("Trade Paperback")).toBe("collected");
    expect(seriesTitle("Saga (2012)")).toBe("Saga");
  });

  it("reads a series' issues in order", () => {
    const issues = parseMetronIssueList(
      {
        results: [
          { id: 2, number: "2", series: { id: 77, name: "Saga" }, cover_date: "2012-04-01", image: "https://static.metron.cloud/2.jpg" },
          { id: 1, number: "1", series: { id: 77, name: "Saga" }, store_date: "2012-03-14", image: "http://insecure/1.jpg" },
          { id: 3, number: "Annual 1", series: { id: 77, name: "Saga" } },
        ],
      },
      { name: "Saga (2012)", kind: "issue", metronSeriesId: "77" },
    );
    expect(issues.map((i) => i.number)).toEqual(["1", "2", "Annual 1"]);
    expect(issues[0]).toMatchObject({ title: "Saga #1", seriesName: "Saga (2012)", coverUrl: null, publishedYear: 2012, position: 1 });
    expect(issues[1].coverUrl).toBe("https://static.metron.cloud/2.jpg");
    expect(issuesThrough(issues, 1).map((i) => i.metronId)).toEqual(["1"]);
  });

  it("reads an issue's writers, pages and ISBN", () => {
    const issue = parseMetronIssue({
      id: 9,
      number: "12",
      page: 32,
      isbn: "978-1-60706-601-9",
      series: { id: 77, name: "Saga", year_began: 2012, series_type: { name: "Ongoing Series" } },
      credits: [
        { id: 1, creator: "Brian K. Vaughan", role: [{ id: 1, name: "Writer" }] },
        { id: 2, creator: "Fiona Staples", role: [{ id: 2, name: "Artist" }] },
      ],
    });
    expect(issue).toMatchObject({
      title: "Saga #12",
      seriesName: "Saga (2012)",
      pageCount: 32,
      authors: ["Brian K. Vaughan"],
      isbn13: "9781607066019",
      kind: "issue",
    });
  });
});

describe("rankComicSeries", () => {
  const s = (name: string, seriesType: string, issueCount: number) => ({ name, seriesType, issueCount });
  // Metron's answer for "world war hulk", alphabetical.
  const found = [
    s("Marvel Spotlight: World War Hulk (2007)", "One-Shot", 1),
    s("What If? World War Hulk (2010)", "One-Shot", 1),
    s("World War Hulk (2007)", "Limited Series", 5),
    s("World War Hulk Aftersmash: Damage Control (2008)", "Limited Series", 3),
    s("World War Hulk Prologue: World Breaker (2007)", "One-Shot", 1),
    s("World War Hulks (2010)", "Limited Series", 2),
  ];

  it("puts the run named exactly what was typed first", () => {
    expect(rankComicSeries(found, "world war hulk").map((x) => x.name)).toEqual([
      "World War Hulk (2007)",
      "World War Hulk Aftersmash: Damage Control (2008)",
      "World War Hulks (2010)",
      "World War Hulk Prologue: World Breaker (2007)",
      "Marvel Spotlight: World War Hulk (2007)",
      "What If? World War Hulk (2010)",
    ]);
  });

  it("ignores case, punctuation and a leading The", () => {
    const list = [s("Amazing Spider-Man: Renew Your Vows (2015)", "Limited Series", 5), s("The Amazing Spider-Man (1963)", "Ongoing Series", 441)];
    expect(rankComicSeries(list, "amazing spider man")[0].name).toBe("The Amazing Spider-Man (1963)");
  });

  it("keeps Metron's order when nothing stands out", () => {
    const list = [s("Batman (2016)", "Ongoing Series", 150), s("Batman (2011)", "Ongoing Series", 52)];
    expect(rankComicSeries(list, "batman").map((x) => x.name)).toEqual(["Batman (2016)", "Batman (2011)"]);
  });
});

describe("comicSeriesLine", () => {
  const series = (over: Partial<ComicSeries>) => ({ publisher: "Image Comics", yearBegan: 2012, yearEnd: null, issueCount: 54, kind: "issue", ...over }) as ComicSeries;
  it("says who published it, when and how many", () => {
    expect(comicSeriesLine(series({}))).toBe("Image Comics · 2012– · 54 issues");
    expect(comicSeriesLine(series({ yearEnd: 2019, issueCount: 1 }))).toBe("Image Comics · 2012–2019 · 1 issue");
  });
  it("says one year once", () => {
    expect(comicSeriesLine(series({ publisher: null, yearEnd: 2012, issueCount: null }))).toBe("2012");
  });
});

describe("seriesAddedMessage", () => {
  it("says what changed", () => {
    expect(seriesAddedMessage(5, "finished", "issue")).toBe("Marked 5 issues read.");
    expect(seriesAddedMessage(1, "want_to_read", "collected")).toBe("Added 1 volume to Want to read.");
    expect(seriesAddedMessage(0, "finished", "issue")).toBe("You'd already read all of these.");
    expect(seriesAddedMessage(0, "want_to_read", "issue")).toBe("These are all in your library already.");
  });
});

describe("collected editions", () => {
  it("names the issues a trade reprints", () => {
    const reprints = [1, 2, 3, 4, 5].map((n) => ({ id: 500 + n, issue: `World War Hulk (2007) #${n}` }));
    expect(parseReprints(reprints)).toEqual({ metronIds: ["501", "502", "503", "504", "505"], label: "World War Hulk #1–5" });
  });

  it("groups series, joins runs and counts the rest", () => {
    expect(collectsLabel(["Incredible Hulk (1999) #106", "Incredible Hulk (1999) #107", "World War Hulk (2007) #1", "Incredible Hulk (1999) #109"])).toBe(
      "Incredible Hulk #106–107, #109; World War Hulk #1",
    );
    expect(collectsLabel(["A #1", "B #1", "C #1", "D #1", "E #1"])).toBe("A #1; B #1; C #1 and 2 more series");
    expect(collectsLabel(["Saga (2012) #1", "Saga (2012) #Annual 1"])).toBe("Saga #1, #Annual 1");
  });

  it("skips bad entries and gives nothing for an empty list", () => {
    expect(parseReprints([{ id: "x", issue: "Saga #1" }, { id: 7 }])).toBeNull();
    expect(parseReprints(undefined)).toBeNull();
  });

  it("only reads reprints on collected editions", () => {
    const detail = (seriesType: string) => ({
      id: 9,
      number: "1",
      series: { id: 3, name: "World War Hulk", year_began: 2008, series_type: { name: seriesType } },
      reprints: [{ id: 501, issue: "World War Hulk (2007) #1" }],
    });
    expect(parseMetronIssue(detail("Hard Cover"))?.collects?.label).toBe("World War Hulk #1");
    expect(parseMetronIssue(detail("Limited Series"))?.collects).toBeNull();
  });

  it("says how much of a trade was read as single issues", () => {
    expect(collectsReadLine(0, 5)).toBeNull();
    expect(collectsReadLine(5, 5)).toBe("You've read all 5 of these as single issues.");
    expect(collectsReadLine(3, 5)).toBe("You've read 3 of these 5 as single issues.");
  });
});
