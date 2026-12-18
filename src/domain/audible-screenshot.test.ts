import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { SHARE_STEPS, TROUBLESHOOTING } from "./audible-screenshot";

describe("Audible screenshot steps", () => {
  // The website page and the iPhone screen give the same steps (web + iPhone parity).
  const swift = readFileSync("ios/Aurora/Settings/AudibleAutoLogView.swift", "utf8").replace(/\\"/g, '"');
  const plain = (s: string) => s.replace(/[“”]/g, '"');

  it("match the iPhone screen word for word", () => {
    for (const step of SHARE_STEPS) expect(swift).toContain(`"${step}"`);
    for (const tip of TROUBLESHOOTING) {
      expect(swift).toContain(plain(tip.title));
      expect(swift).toContain(tip.text);
    }
  });

  it("match what the share sheet says", () => {
    // The tips quote the share sheet's own titles (ios/Shared/AudibleShare.swift).
    const share = readFileSync("ios/Shared/AudibleShare.swift", "utf8");
    for (const tip of TROUBLESHOOTING.filter((t) => t.title.startsWith("“"))) {
      const title = tip.title.slice(1, -1);
      expect(share).toContain(title);
    }
  });
});
