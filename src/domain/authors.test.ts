import { describe, expect, it } from "vitest";
import { cleanAuthors, splitJointCredit, transliterate } from "./authors";
import { parseOpenLibrary } from "./book-search";

describe("cleanAuthors", () => {
  it("gives Roadside Picnic its English authors, once each", () => {
    // As Open Library's search lists the work (December 2026).
    const listed = ["Аркадий Стругацкий", "Борис Стругацкий", "Arkady and Boris Strugatsky"];
    expect(cleanAuthors(listed)).toEqual(["Arkady Strugatsky", "Boris Strugatsky"]);
    expect(cleanAuthors(listed, "fre")).toEqual(["Arkady Strugatsky", "Boris Strugatsky"]);
  });

  it("drops Cyrillic names that another romanization already lists", () => {
    expect(cleanAuthors(["Фёдор Достоевский", "Fyodor Dostoyevsky"])).toEqual(["Fyodor Dostoyevsky"]);
    expect(cleanAuthors(["Лев Толстой", "Leo Tolstoy", "Lev Tolstoy"])).toEqual(["Leo Tolstoy", "Lev Tolstoy"]);
  });

  it("romanizes a Cyrillic-only list", () => {
    expect(cleanAuthors(["Михаил Булгаков"])).toEqual(["Mikhail Bulgakov"]);
  });

  it("keeps Russian names for Russian readers", () => {
    expect(cleanAuthors(["Аркадий Стругацкий", "Борис Стругацкий", "Arkady and Boris Strugatsky"], "rus")).toEqual([
      "Аркадий Стругацкий",
      "Борис Стругацкий",
      "Arkady Strugatsky",
      "Boris Strugatsky",
    ]);
  });

  it("drops other scripts only when a Latin name is listed", () => {
    expect(cleanAuthors(["村上春樹", "Haruki Murakami"])).toEqual(["Haruki Murakami"]);
    expect(cleanAuthors(["村上春樹"])).toEqual(["村上春樹"]);
  });

  it("leaves ordinary lists alone", () => {
    expect(cleanAuthors(["Susanna Clarke"])).toEqual(["Susanna Clarke"]);
    expect(cleanAuthors(["Matt Dinniman", "Matt Dinniman"])).toEqual(["Matt Dinniman"]);
    expect(cleanAuthors(["Douglas Preston", "Lincoln Child"])).toEqual(["Douglas Preston", "Lincoln Child"]);
    expect(cleanAuthors(["John Smith", "Joan Smith"])).toEqual(["John Smith", "Joan Smith"]);
  });
});

describe("splitJointCredit", () => {
  it("shares a surname across a joint credit", () => {
    expect(splitJointCredit("Arkady and Boris Strugatsky")).toEqual(["Arkady Strugatsky", "Boris Strugatsky"]);
    expect(splitJointCredit("Douglas Preston & Lincoln Child")).toEqual(["Douglas Preston", "Lincoln Child"]);
    expect(splitJointCredit("Ilf and Petrov")).toEqual(["Ilf", "Petrov"]);
    expect(splitJointCredit("Susanna Clarke")).toEqual(["Susanna Clarke"]);
  });
});

describe("transliterate", () => {
  it("romanizes Russian names the way English editions spell them", () => {
    expect(transliterate("Аркадий Стругацкий")).toBe("Arkady Strugatsky");
    expect(transliterate("Фёдор Достоевский")).toBe("Fyodor Dostoevsky");
    expect(transliterate("Лев Толстой")).toBe("Lev Tolstoy");
    expect(transliterate("Haruki Murakami")).toBe("Haruki Murakami");
  });
});

describe("search results", () => {
  it("clean Open Library's author list", () => {
    const [book] = parseOpenLibrary({
      docs: [
        {
          key: "/works/OL2654586W",
          title: "Пикник на обочине",
          author_name: ["Аркадий Стругацкий", "Борис Стругацкий", "Arkady and Boris Strugatsky"],
          editions: { docs: [{ title: "Roadside Picnic", language: ["eng"] }] },
        },
      ],
    });
    expect(book.title).toBe("Roadside Picnic");
    expect(book.authors).toEqual(["Arkady Strugatsky", "Boris Strugatsky"]);
  });
});
