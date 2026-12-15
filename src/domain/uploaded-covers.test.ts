import { describe, expect, it } from "vitest";
import { fitWithin, isUploadedCover, staleUploads, uploadedCoverPath, uploadedCoverPrefix } from "./uploaded-covers";

const SB = "https://abc.supabase.co";
const ME = "11111111-1111-1111-1111-111111111111";
const BOOK = "22222222-2222-2222-2222-222222222222";

describe("uploaded covers", () => {
  it("names files under the reader's folder", () => {
    expect(uploadedCoverPath(ME, BOOK, 5)).toBe(`${ME}/${BOOK}-5.jpg`);
  });

  it("recognises only this reader's uploads", () => {
    const mine = uploadedCoverPrefix(SB, ME) + `${BOOK}-5.jpg`;
    expect(isUploadedCover(mine, SB, ME)).toBe(true);
    expect(isUploadedCover(mine, SB, "someone-else")).toBe(false);
    expect(isUploadedCover(`${uploadedCoverPrefix(SB, ME)}../x.jpg`, SB, ME)).toBe(false);
    expect(isUploadedCover("https://covers.openlibrary.org/b/id/1-L.jpg", SB, ME)).toBe(false);
  });

  it("finds files no book uses any more", () => {
    const prefix = uploadedCoverPrefix(SB, ME);
    expect(staleUploads(["a.jpg", "b.jpg"], [`${prefix}b.jpg`, null, "https://covers.openlibrary.org/b/id/1-L.jpg"], prefix)).toEqual(["a.jpg"]);
  });

  it("shrinks big photos and leaves small ones", () => {
    expect(fitWithin(3024, 4032)).toEqual({ width: 1350, height: 1800 });
    expect(fitWithin(600, 900)).toEqual({ width: 600, height: 900 });
  });
});
