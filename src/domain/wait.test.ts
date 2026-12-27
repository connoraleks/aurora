import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { inTime, pause } from "./wait";

beforeEach(() => void vi.useFakeTimers());
afterEach(() => void vi.useRealTimers());

describe("inTime", () => {
  it("gives the answer when it comes in time, and leaves no timer behind", async () => {
    await expect(inTime(Promise.resolve("answer"), 100, null)).resolves.toBe("answer");
    expect(vi.getTimerCount()).toBe(0);
  });

  it("gives the fallback when it doesn't", async () => {
    const slow = inTime(pause(500).then(() => "answer"), 100, null);
    await vi.advanceTimersByTimeAsync(100);
    await expect(slow).resolves.toBeNull();
  });

  it("passes a failure on", async () => {
    await expect(inTime(Promise.reject(new Error("down")), 100, null)).rejects.toThrow("down");
    expect(vi.getTimerCount()).toBe(0);
  });
});
