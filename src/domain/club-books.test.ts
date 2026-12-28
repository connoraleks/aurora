import { expect, it } from "vitest";
import { startBookQuestion } from "./club-books";

it("names the book that ends when the next one starts", () => {
  expect(startBookQuestion("The Salt Road", "The Lantern Keeper")).toEqual({
    question: "Start The Salt Road now?",
    detail: "The Lantern Keeper ends for everyone and moves to the club's finished books.",
  });
});
