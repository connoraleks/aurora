import { describe, expect, it } from "vitest";
import { counted, firstName, formatCount, listed, listedShort } from "./words";

describe("wording", () => {
  it("writes numbers and how many of something", () => {
    expect(formatCount(1234.4)).toBe("1,234");
    expect(counted(1, "book")).toBe("1 book");
    expect(counted(0, "book")).toBe("0 books");
    expect(counted(1200, "finish", "finishes")).toBe("1,200 finishes");
  });

  it("takes a first name from however it was typed", () => {
    expect(firstName("Ana de la Cruz")).toBe("Ana");
    expect(firstName("  Ana   Cruz ")).toBe("Ana");
    expect(firstName("Ana")).toBe("Ana");
    expect(firstName("")).toBe("");
  });

  it("lists everything", () => {
    expect(listed([])).toBe("");
    expect(listed(["Emma"])).toBe("Emma");
    expect(listed(["Emma", "Circe"])).toBe("Emma and Circe");
    expect(listed(["Emma", "Circe", "Dune"], "or")).toBe("Emma, Circe or Dune");
  });

  it("shortens a long list", () => {
    expect(listedShort(["Ana", "Leo"])).toBe("Ana and Leo");
    expect(listedShort(["Ana", "Leo", "Kim"])).toBe("Ana, Leo and Kim");
    expect(listedShort(["Ana", "Leo", "Kim", "Bo"])).toBe("Ana, Leo and 2 more");
    expect(listedShort(["Ana", "Leo", "Kim"], { most: 2 })).toBe("Ana, Leo and 1 more");
    expect(listedShort(["Ana", "Leo", "Kim"], { most: 2, rest: "others" })).toBe("Ana, Leo and 1 other");
    expect(listedShort(["Ana", "Leo", "Kim", "Bo"], { rest: "others" })).toBe("Ana, Leo and 2 others");
  });
});
