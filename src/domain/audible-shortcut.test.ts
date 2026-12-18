import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import {
  AUTOMATION_STEPS,
  BUILD_STEPS,
  TAP_STEPS,
  TROUBLESHOOTING,
  audibleShortcutLink,
  isShortcutLink,
} from "./audible-shortcut";

describe("Audible shortcut link", () => {
  it("only hands out links Shortcuts shares", () => {
    expect(isShortcutLink("https://www.icloud.com/shortcuts/0123abcd")).toBe(true);
    expect(isShortcutLink("http://www.icloud.com/shortcuts/0123abcd")).toBe(false);
    expect(isShortcutLink("https://evil.example/shortcuts/0123abcd")).toBe(false);
    expect(isShortcutLink("not a url")).toBe(false);
    expect(isShortcutLink(null)).toBe(false);
  });

  it("is either unset or a Shortcuts link", () => {
    const link = audibleShortcutLink();
    expect(link === null || isShortcutLink(link)).toBe(true);
  });
});

describe("Audible setup steps", () => {
  // The website page and the iPhone screen give the same steps (web + iPhone parity).
  const swift = readFileSync("ios/Aurora/Settings/AudibleAutoLogView.swift", "utf8").replace(/\\"/g, '"');
  const plain = (s: string) => s.replace(/[“”]/g, '"');

  it("match the iPhone screen word for word", () => {
    for (const step of [...BUILD_STEPS, ...AUTOMATION_STEPS, ...TAP_STEPS]) expect(swift).toContain(`"${step}"`);
    for (const tip of TROUBLESHOOTING) {
      expect(swift).toContain(plain(tip.title));
      expect(swift).toContain(tip.text);
    }
  });
});
