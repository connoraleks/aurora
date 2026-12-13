import { describe, expect, it, vi } from "vitest";
import { parseExport } from "@/domain/imports";

vi.mock("server-only", () => ({}));
const { importChunkSchema } = await import("./imports");

const CSV = [
  "Book Id,Title,Author,Author l-f,Additional Authors,ISBN,ISBN13,My Rating,Average Rating,Publisher,Binding,Number of Pages,Year Published,Original Publication Year,Date Read,Date Added,Bookshelves,Bookshelves with positions,Exclusive Shelf,My Review,Spoiler,Private Notes,Read Count,Owned Copies",
  `8855321,"Leviathan Wakes (The Expanse, #1)",James S.A. Corey,"Corey, James S.A.","",="0316129089",="9780316129084",5,4.27,Orbit,Paperback,561,2011,2011,2021/03/14,2020/12/01,"sci-fi, favourites","sci-fi (#3), favourites (#1)",read,"Loved it.",true,,2,1`,
  `13497818,The Fifth Season,N.K. Jemisin,"Jemisin, N.K.","",="",="",0,4.3,Orbit,Kindle Edition,468,2015,2015,,2023/01/02,"currently-reading",,currently-reading,,,,0,0`,
  `1,"Piranesi",Susanna Clarke,"Clarke, Susanna","",="",="",0,4.2,Bloomsbury,Hardcover,272,2020,2020,,2023/02/02,"to-read",,to-read,,,,0,0`,
].join("\r\n");

describe("rows sent back by the iPhone app", () => {
  it("parsed rows survive a JSON round trip and pass the batch check", () => {
    // The app gets rows from /api/v1/imports/parse and posts them back untouched.
    const rows = JSON.parse(JSON.stringify(parseExport(CSV).rows));
    const chunk = importChunkSchema.safeParse({ rows, options: { wantToRead: false, reviews: true } });
    expect(chunk.success).toBe(true);
    expect(chunk.data?.rows).toHaveLength(3);
  });

  it("takes StoryGraph rows with moods and pace, and refuses moods Book Worms doesn't have", () => {
    const text = "Title,Authors,ISBN/UID,Format,Read Status,Moods,Pace,Star Rating\nPiranesi,Susanna Clarke,,hardcover,read,\"mysterious, reflective\",slow,4.5";
    const rows = JSON.parse(JSON.stringify(parseExport(text).rows));
    expect(importChunkSchema.safeParse({ rows }).data?.rows[0]).toMatchObject({ moods: ["mysterious", "reflective"], pace: "slow" });
    expect(importChunkSchema.safeParse({ rows: [{ ...rows[0], moods: ["spooky"] }] }).success).toBe(false);
  });

  it("refuses more than 25 rows in one batch", () => {
    const row = JSON.parse(JSON.stringify(parseExport(CSV).rows[0]));
    expect(importChunkSchema.safeParse({ rows: Array(26).fill(row) }).success).toBe(false);
  });
});
