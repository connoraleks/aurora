import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { HEARD_FROM, inviteClubTarget, parseHeardFrom, showsInvitePrompt } from "./signup-answers";

const root = process.cwd();

describe("How did you hear about Book Worms?", () => {
  it("accepts only the listed choices", () => {
    expect(parseHeardFrom("friend")).toBe("friend");
    expect(parseHeardFrom("other")).toBe("other");
    expect(parseHeardFrom("")).toBeNull();
    expect(parseHeardFrom("tiktok")).toBeNull();
    expect(parseHeardFrom(null)).toBeNull();
  });

  it("matches the database's allowed answers", () => {
    const sql = readFileSync(join(root, "supabase", "migrations", "20270205000700_signup_answers.sql"), "utf8");
    const allowed = /heard_from in \(([^)]*)\)/.exec(sql)?.[1].match(/'([a-z_]+)'/g)?.map((s) => s.slice(1, -1));
    expect(allowed).toEqual(HEARD_FROM.map((c) => c.key));
  });

  it("matches the iPhone app's choices, in the same order", () => {
    const swift = readFileSync(join(root, "ios", "Aurora", "Auth", "HeardFrom.swift"), "utf8");
    const cases = [...swift.matchAll(/case (\w+) = "([a-z_]+)"/g)].map((m) => m[2]);
    expect(cases).toEqual(HEARD_FROM.map((c) => c.key));
    const labels = [...swift.matchAll(/case \.(\w+): "([^"]+)"/g)].map((m) => m[2]);
    expect(labels).toEqual(HEARD_FROM.map((c) => c.label));
  });
});

describe("Invite a friend or your club", () => {
  const base = { hasLogged: true, done: false, hasFriend: false, hasClub: false };

  it("waits for the first log and stays away once put away", () => {
    expect(showsInvitePrompt(base)).toBe(true);
    expect(showsInvitePrompt({ ...base, hasLogged: false })).toBe(false);
    expect(showsInvitePrompt({ ...base, done: true })).toBe(false);
  });

  it("isn't shown to readers who already have a friend and a club", () => {
    expect(showsInvitePrompt({ ...base, hasFriend: true })).toBe(true);
    expect(showsInvitePrompt({ ...base, hasClub: true })).toBe(true);
    expect(showsInvitePrompt({ ...base, hasFriend: true, hasClub: true })).toBe(false);
  });

  it("points the club button at the smallest club you run, or at starting one", () => {
    expect(inviteClubTarget([])).toEqual({ kind: "start" });
    expect(inviteClubTarget([{ id: "a", role: "member", memberCount: 5 }])).toBeNull();
    expect(
      inviteClubTarget([
        { id: "big", role: "owner", memberCount: 6 },
        { id: "member", role: "member", memberCount: 1 },
        { id: "small", role: "admin", memberCount: 2 },
      ]),
    ).toEqual({ kind: "invite", clubId: "small" });
  });
});
