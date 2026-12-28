import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { PICTURE_COLORS, PROFILE_PICTURES } from "./profile-picture";
import { HEARD_FROM } from "./signup-answers";

/** Fixed words Android's rules repeat from the iPhone app: the two say the same, letter for letter. */
const read = (path: string) => readFileSync(join(process.cwd(), path), "utf8");
const kotlin = (file: string) => read(`android/rules/src/main/kotlin/live/bookworms/rules/${file}.kt`);
const strings = (code: string) => [...code.replace(/^\s*(\/\/|\*|\/\*).*$/gm, "").matchAll(/"((?:[^"\\\n]|\\.)*)"/g)].map((m) => m[1]);
/** What is a sentence, not a code or a pattern. */
const sentences = (code: string) => strings(code).filter((s) => /^[A-Z0-9].* .*\.$/.test(s));

describe("words Android shares with the iPhone app", () => {
  it("explains a sign-in error in the same words", () => {
    const iphone = sentences(read("ios/Aurora/Auth/SignInErrors.swift"));
    const android = sentences(kotlin("SignInWords"));
    expect(android.length).toBeGreaterThanOrEqual(7);
    expect(iphone).toEqual(expect.arrayContaining(android));
  });

  it("says the same about a name and username", () => {
    const swift = read("ios/Aurora/Auth/WelcomeView.swift");
    const rules = swift.slice(swift.indexOf("enum WelcomeRules"));
    expect(sentences(kotlin("Usernames")).sort()).toEqual(sentences(rules).sort());
  });

  it("asks where somebody heard of it with the same choices, in the same order", () => {
    const choices = [...kotlin("HeardFrom").matchAll(/^ {4}\w+\("([a-z_]+)", "([^"]+)"\)/gm)].map(([, key, label]) => ({ key, label }));
    expect(choices).toEqual([...HEARD_FROM]);
  });

  it("has every ready-made picture and color, in the same order", () => {
    // The order decides which one a new reader starts with.
    expect(strings(kotlin("StarterPicture")).filter((s) => /^[a-z]+$/.test(s))).toEqual([...PROFILE_PICTURES, ...PICTURE_COLORS]);
  });
});
