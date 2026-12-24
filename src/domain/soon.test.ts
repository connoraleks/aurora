import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { soon } from "./soon";

describe("soon", () => {
  beforeEach(() => void vi.useFakeTimers());
  afterEach(() => void vi.useRealTimers());

  it("runs a burst of asks once", async () => {
    const work = vi.fn(async () => {});
    const ask = soon(work, 250);
    ask();
    ask();
    ask();
    expect(work).not.toHaveBeenCalled();
    await vi.advanceTimersByTimeAsync(1000);
    expect(work).toHaveBeenCalledTimes(1);
  });

  it("runs once more for an ask that arrives mid-run", async () => {
    const work = vi.fn(() => new Promise<void>((resolve) => setTimeout(resolve, 500)));
    const ask = soon(work, 250);
    ask();
    await vi.advanceTimersByTimeAsync(400);
    expect(work).toHaveBeenCalledTimes(1);
    ask();
    ask();
    await vi.advanceTimersByTimeAsync(5000);
    expect(work).toHaveBeenCalledTimes(2);
  });

  it("keeps working after a run fails", async () => {
    const work = vi.fn(async () => {
      throw new Error("offline");
    });
    const ask = soon(work, 250);
    ask();
    await vi.advanceTimersByTimeAsync(1000);
    ask();
    await vi.advanceTimersByTimeAsync(1000);
    expect(work).toHaveBeenCalledTimes(2);
  });
});
