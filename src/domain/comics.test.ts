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
  seriesTitle,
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
