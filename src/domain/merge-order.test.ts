import { describe, expect, it } from "vitest";
import { problems } from "../../scripts/merge-order.mjs";

const now = Date.parse("2026-12-30T18:00:00Z");
const main = ["supabase/migrations/20270408000200_shelves.sql", "supabase/migrations/20270409000100_times.sql", "src/domain/whats-new/2026-12-20.ts"];
const found = (added: string[], liveAt?: string) => problems({ main, here: [...main, ...added], read: () => `export default {\n  ${liveAt ? `liveAt: "${liveAt}",` : ""}\n};`, now });

describe("what a pull request needs of main as it is now", () => {
  it("lets through a change with nothing that has an order", () => {
    expect(found([])).toEqual([]);
  });
  it("wants a new migration above the newest on main", () => {
    expect(found(["supabase/migrations/20270409000200_votes.sql"])).toEqual([]);
    expect(found(["supabase/migrations/20270408000300_votes.sql"])).toEqual([expect.stringContaining("20270408000300_votes.sql: main already has 20270409000100")]);
    expect(found(["supabase/migrations/20270409000100_votes.sql"])).toHaveLength(1);
  });
  it("wants a new What's new entry to go live about now", () => {
    const entry = ["src/domain/whats-new/2026-12-30-votes.ts"];
    expect(found(entry, "2026-12-30T16:30:00Z")).toEqual([]);
    expect(found(entry, "2026-12-30T19:00:00Z")).toEqual([]);
    expect(found(entry, "2026-12-29T16:30:00Z")).toEqual([expect.stringContaining('"2026-12-30T18:00:00Z"')]);
    expect(found(entry, "2027-01-02T00:00:00Z")).toHaveLength(1);
    expect(found(entry, undefined)).toHaveLength(1);
  });
  it("leaves an entry from before the files were split up alone, wherever it came from", () => {
    const moved = '  id: "2026-12-24u",\n  liveAt: "2026-12-24T19:00:00Z",';
    expect(problems({ main, here: [...main, "src/domain/whats-new/2026-12-24u.ts"], read: () => moved, now })).toEqual([]);
  });
  it("leaves what is on main already alone, however old", () => {
    expect(problems({ main, here: main, read: () => '  liveAt: "2026-12-01T00:00:00Z",', now })).toEqual([]);
  });
});
