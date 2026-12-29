import { describe, expect, it } from "vitest";
import { GITHUBS, OURS, macJob, neverRan, pick, startsAgain, tend } from "./iphone-line.mjs";

const now = Date.parse("2026-12-27T04:00:00Z");
const ago = (minutes) => new Date(now - minutes * 60_000).toISOString();

const job = (label, extra) => ({
  labels: [label],
  runner_id: 0,
  status: "queued",
  conclusion: null,
  created_at: ago(10),
  steps: [],
  ...extra,
});
const noMac = job(GITHUBS, { status: "completed", conclusion: "cancelled" });
const stopped = job(OURS, { status: "completed", conclusion: "cancelled" });
const ran = (label, ...steps) =>
  job(label, {
    status: "completed",
    conclusion: "failure",
    runner_id: 7,
    steps: steps.map(([name, conclusion]) => ({ name, conclusion })),
  });

const aurora = { full_name: "connoraleks/aurora" };
const run = (id, extra) => ({
  id,
  status: "queued",
  conclusion: null,
  run_attempt: 1,
  created_at: ago(12),
  workflow_id: 1,
  event: "pull_request",
  head_branch: `branch-${id}`,
  repository: aurora,
  head_repository: aurora,
  ...extra,
});
const failed = (id, extra) => run(id, { status: "completed", conclusion: "failure", ...extra });
const todo = (checks, wasBusy = false) =>
  tend(checks, { now, wasBusy }).actions.map(({ run: { id }, how }) => `${how} ${id}`);

describe("which Mac a check asks for", () => {
  it("is ours, unless the line there is long", () => {
    expect(pick({ trusted: true, waiting: 0 })).toBe(OURS);
    expect(pick({ trusted: true, waiting: 3 })).toBe(GITHUBS);
  });
  it("is never ours for a fork's code, whatever happened before", () => {
    expect(pick({ trusted: false, waiting: 0 })).toBe(GITHUBS);
    expect(pick({ trusted: false, waiting: 0, before: noMac })).toBe(GITHUBS);
  });
  it("is GitHub's for pictures that move the pointer", () => {
    expect(pick({ trusted: true, pointer: true, waiting: 0, before: noMac })).toBe(GITHUBS);
  });
  it("is the other kind when the last one never came", () => {
    expect(pick({ trusted: true, waiting: 0, before: stopped })).toBe(GITHUBS);
    expect(pick({ trusted: true, waiting: 5, before: noMac })).toBe(OURS);
  });
  it("is ours again after a real failure there", () => {
    expect(pick({ trusted: true, waiting: 0, before: ran(OURS, ["Tests", "failure"]) })).toBe(OURS);
  });
});

describe("a check that never ran", () => {
  it("got no Mac, was turned down, or lost it halfway", () => {
    expect(neverRan(noMac)).toBe(true);
    expect(neverRan(ran(OURS, ["Set up job", "success"], ["Set up runner", "failure"], ["Build", "skipped"]))).toBe(
      true,
    );
    expect(neverRan(ran(OURS, ["Set up runner", "success"], ["Build", "success"], ["Tests", null]))).toBe(true);
  });
  it("isn't one that failed, passed, or was replaced while running", () => {
    expect(neverRan(ran(OURS, ["Set up runner", "success"], ["Tests", "failure"]))).toBe(false);
    expect(neverRan({ ...ran(OURS), conclusion: "success" })).toBe(false);
    expect(neverRan({ ...ran(OURS), conclusion: "cancelled" })).toBe(false);
    expect(neverRan(ran(GITHUBS, ["Tests", null]))).toBe(false);
  });
});

describe("the job that needs a Mac", () => {
  const linux = job("ubuntu-latest", { status: "completed", conclusion: "success" });
  const passed = job(OURS, { status: "completed", conclusion: "success", runner_id: 7 });
  const working = job(OURS, { status: "in_progress", runner_id: 7 });
  it("is the part of a click-through that is on one, or the next in line", () => {
    expect(macJob([linux, passed, job(OURS), working])).toBe(working);
    const next = job(OURS);
    expect(macJob([linux, passed, next])).toBe(next);
  });
  it("is the part no Mac took, once all have ended", () => {
    expect(macJob([linux, passed, noMac])).toBe(noMac);
    expect(macJob([linux, passed])).toBe(passed);
  });
  it("isn't there when the app wasn't touched", () => {
    expect(macJob([linux])).toBeUndefined();
  });
});

describe("keeping the line moving", () => {
  it("moves what waits for our Mac when it isn't there", () => {
    expect(todo([{ run: run(1), job: job(OURS) }])).toEqual(["move 1"]);
  });
  it("gives it a moment, and time between two jobs", () => {
    expect(todo([{ run: run(1), job: job(OURS, { created_at: ago(2) }) }])).toEqual([]);
    expect(todo([{ run: run(1), job: job(OURS) }], true)).toEqual([]);
  });
  it("lets them wait while it works", () => {
    const working = { run: run(1, { status: "in_progress" }), job: job(OURS, { status: "in_progress", runner_id: 7 }) };
    expect(todo([working, { run: run(2), job: job(OURS) }])).toEqual([]);
  });
  it("leaves GitHub's own line alone", () => {
    expect(todo([{ run: run(1), job: job(GITHUBS) }])).toEqual([]);
  });
  it("starts one again that got no Mac, but not an old or a real failure", () => {
    expect(todo([{ run: failed(1), job: noMac }])).toEqual(["again 1"]);
    expect(todo([{ run: failed(1), job: ran(OURS, ["Tests", "failure"]) }])).toEqual([]);
    expect(todo([{ run: failed(1, { created_at: ago(200) }), job: noMac }])).toEqual([]);
    expect(todo([{ run: failed(1, { run_attempt: 12 }), job: noMac }])).toEqual([]);
  });
  it("doesn't start one again that a newer one replaced", () => {
    const old = { run: failed(1, { head_branch: "same" }), job: noMac };
    expect(todo([old, { run: run(2, { head_branch: "same" }), job: job(GITHUBS) }])).toEqual([]);
  });
  it("doesn't start a fork's code again that our Mac turned down", () => {
    const fork = failed(1, { head_repository: { full_name: "someone/aurora" } });
    expect(todo([{ run: fork, job: ran(OURS, ["Set up runner", null]) }])).toEqual([]);
    expect(todo([{ run: fork, job: noMac }])).toEqual(["again 1"]);
  });
});

describe("starting again", () => {
  const passed = (label) => ({ ...ran(label), conclusion: "success" });
  it("keeps the parts that passed on GitHub's Macs", () => {
    expect(startsAgain([passed(GITHUBS), noMac])).toBe("rerun-failed-jobs");
  });
  it("starts all of it when the Mac has to change", () => {
    expect(startsAgain([passed("ubuntu-latest"), noMac])).toBe("rerun");
    expect(startsAgain([passed(OURS), stopped])).toBe("rerun");
  });
});
