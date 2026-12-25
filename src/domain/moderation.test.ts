import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { ALSO_NAMES, BLOCKLIST, containsProfanity, displayText, maskProfanity } from "./moderation";

describe("the word filter", () => {
  it("masks a swear word and its other forms, keeping the first letter", () => {
    expect(maskProfanity("what the fuck")).toBe("what the f•••");
    expect(maskProfanity("Bullshit, all of it")).toBe("B•••••••, all of it");
    expect(containsProfanity("those assholes")).toBe(true);
  });

  it("masks slurs", () => {
    for (const word of ["faggot", "retard", "tranny"]) expect(containsProfanity(`you ${word}`), word).toBe(true);
  });

  it("leaves words that only contain one alone", () => {
    for (const fine of ["Scunthorpe", "Hitchcock", "a cockatoo", "assassin", "classic", "Dickens", "snigger", "titmouse"]) {
      expect(maskProfanity(fine), fine).toBe(fine);
    }
  });

  it("leaves titles and authors alone, but not the same word in lower case", () => {
    for (const fine of ["Moby-Dick", "Philip K. Dick", "Gentleman Bastard", "Dick Van Dyke"]) expect(maskProfanity(fine), fine).toBe(fine);
    expect(maskProfanity("what a dick")).toBe("what a d•••");
  });

  it("does nothing when the reader turned the filter off", () => {
    expect(displayText("oh shit", false)).toBe("oh shit");
    expect(displayText("oh shit", true)).toBe("oh s•••");
  });

  it("is the same list on the iPhone", () => {
    const swift = readFileSync("ios/Aurora/Services/SocialAPI.swift", "utf8");
    const list = (name: string) => {
      const from = swift.indexOf(`static let ${name}`);
      expect(from, name).toBeGreaterThan(0);
      return [...swift.slice(swift.indexOf("= [", from), swift.indexOf("]", swift.indexOf("= [", from))).matchAll(/"([^"]+)"/g)].map((m) => m[1]);
    };
    expect(list("blocklist")).toEqual([...BLOCKLIST]);
    expect(list("alsoNames")).toEqual([...ALSO_NAMES]);
  });
});
