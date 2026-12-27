/** Waits `ms` milliseconds. */
export const pause = (ms: number) => new Promise<void>((resolve) => setTimeout(resolve, ms));

/**
 * What `work` answers, or `fallback` when it takes longer than `ms`, for extras a page mustn't
 * wait on. The work itself carries on, and a failure of it is still a failure. A single request
 * that should be given up is better stopped: `AbortSignal.timeout`, or `call`'s `timeoutMs` for
 * Hardcover.
 */
export async function inTime<T, F>(work: Promise<T>, ms: number, fallback: F): Promise<T | F> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  const late = new Promise<F>((resolve) => {
    timer = setTimeout(() => resolve(fallback), ms);
  });
  try {
    return await Promise.race([work, late]);
  } finally {
    clearTimeout(timer);
  }
}
