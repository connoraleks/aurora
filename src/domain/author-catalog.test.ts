import { describe, expect, it } from "vitest";
import { authorBio, friendsLine, parseAuthorWorks, workTitle, type FriendRead } from "./author-catalog";

let n = 0;
const work = (title: string, edition: string | null = title, extra: Record<string, unknown> = {}, language = ["eng"]) => ({
  key: `/works/OL${++n}W`,
  title,
  author_name: ["Stephen King"],
  first_publish_year: 1990,
  cover_i: n,
  ...(edition ? { editions: { docs: [{ key: `/books/OL${n}M`, title: edition, language }] } } : {}),
  ...extra,
});
const inSeries = (name: string, position: string) => ({ series_name: [name], series_position: [position] });
const titles = (...docs: object[]) => parseAuthorWorks({ docs }).map((b) => b.title);

describe("workTitle", () => {
  it("takes the English edition's title for a work filed in another language", () => {
    expect(workTitle("A Torre Negra", "The Waste Lands", "eng")).toBe("The Waste Lands");
    expect(workTitle("Пикник на обочине", "Roadside Picnic", "eng")).toBe("Roadside Picnic");
  });
  it("keeps an English work's own title when the edition is named after the series or cut short", () => {
    expect(workTitle("The Gunslinger", "The Dark Tower", "eng")).toBe("The Gunslinger");
    expect(workTitle("The Final Empire", "Mistborn", "eng")).toBe("The Final Empire");
    expect(workTitle("Danse Macabre", "Stephen King's Danse Macabre", "eng")).toBe("Danse Macabre");
    expect(workTitle("Arcanum Unbounded", "Bezkres magii", "eng")).toBe("Arcanum Unbounded");
  });
  it("gives other readers the edition in their language", () => {
    expect(workTitle("The Shining", "Shining", "ger")).toBe("Shining");
  });
});

describe("parseAuthorWorks", () => {
  it("keeps the order and says where a book sits in its series", () => {
    const books = parseAuthorWorks({ docs: [work("It"), work("A Torre Negra", "The Waste Lands", inSeries("The Dark Tower", "3"))] });
    expect(books.map((b) => [b.title, b.seriesName, b.seriesPosition])).toEqual([
      ["It", null, null],
      ["The Waste Lands", "The Dark Tower", 3],
    ]);
  });
  it("leaves out box sets, halves of a book and coloring books", () => {
    expect(
      titles(
        work("Throne of Glass"),
        work("Throne of Glass / Crown of Midnight", "Throne of Glass Box Set"),
        work("Court of Thorns and Roses 1-4", null, inSeries("A Court of Thorns and Roses", "1-4")),
        work("Words of Radiance, Part Two", "Words of Radiance"),
        work("Kingdom of Ash - Part 2"),
        work("Throne of Glass Coloring Book"),
        work("Mistborn", "Mistborn Trilogy"),
        work("Throne of Glass 1-3 set"),
      ),
    ).toEqual(["Throne of Glass"]);
  });
  it("keeps a novel that is called a trilogy", () => {
    expect(titles(work("The New York Trilogy"))).toEqual(["The New York Trilogy"]);
  });
  it("lists a title once", () => {
    expect(titles(work("Misery"), work("MISERY"))).toEqual(["Misery"]);
  });
  it("drops works only found in another language, unless that is all there is", () => {
    const polish = work("Dom Ziemi i Krwi", "Dom Ziemi i Krwi", {}, ["pol"]);
    expect(titles(work("Misery"), polish)).toEqual(["Misery"]);
    expect(titles(polish)).toEqual(["Dom Ziemi i Krwi"]);
  });
  it("answers nothing for a reply it doesn't know", () => {
    expect(parseAuthorWorks(null)).toEqual([]);
    expect(parseAuthorWorks({ docs: [{ title: "No key" }] })).toEqual([]);
  });
});

describe("authorBio", () => {
  it("reads either shape and takes out links, emphasis and sources", () => {
    expect(authorBio({ type: "/type/text", value: "Ann Vale is the author of the *Harbor* books, starting with [*The Lamp*][3].\r\n\r\n[3]: https://openlibrary.org/works/OL1W" })).toBe(
      "Ann Vale is the author of the Harbor books, starting with The Lamp.",
    );
    expect(authorBio("Ann Vale was an American author of quiet novels.\r\nSource: [Wikipedia](https://en.wikipedia.org/wiki/Ann)")).toBe(
      "Ann Vale was an American author of quiet novels.",
    );
  });
  it("cuts a long one at the end of a sentence", () => {
    const bio = authorBio(`${"She wrote many books by the sea. ".repeat(40)}`)!;
    expect(bio.length).toBeLessThanOrEqual(700);
    expect(bio.endsWith("sea.")).toBe(true);
  });
  it("is null when there's nothing to show", () => {
    expect(authorBio(undefined)).toBeNull();
    expect(authorBio("Author.")).toBeNull();
  });
});

describe("friendsLine", () => {
  const read = (friendId: string, title: string, rating: number | null): FriendRead => ({ friendId, bookId: title, title, rating });
  const names: Record<string, string> = { m: "Maya", j: "Jon" };
  const line = (...reads: FriendRead[]) => friendsLine("Stephen King", reads, (id) => names[id]);
  it("counts friends, not books, and names the best rated", () => {
    expect(line(read("m", "Misery", 10), read("m", "It", 8), read("j", "It", 9))).toBe("2 friends read Stephen King. They rate Misery highest.");
    expect(line(read("m", "Misery", 9))).toBe("Maya read Stephen King and rates Misery highest.");
  });
  it("leaves the book out when nobody rated one well", () => {
    expect(line(read("m", "Misery", null), read("j", "It", 5))).toBe("2 friends read Stephen King.");
    expect(line(read("m", "Misery", 4))).toBe("Maya read Stephen King.");
    expect(line()).toBeNull();
  });
});
