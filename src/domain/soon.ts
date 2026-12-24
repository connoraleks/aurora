/**
 * Runs `work` shortly after it's asked for. A burst of asks (three cheers in a row) becomes one
 * run, and an ask that arrives while `work` is running gets one more run after it, so nothing
 * that happened in between is missed. The iPhone app's AchievementCenter works the same way.
 */
export function soon(work: () => Promise<void>, waitMs: number): () => void {
  let running = false;
  let askedAgain = false;

  async function run() {
    running = true;
    do {
      await new Promise((resolve) => setTimeout(resolve, waitMs));
      askedAgain = false;
      // A failed run is quiet: the next ask tries again.
      await work().catch(() => {});
    } while (askedAgain);
    running = false;
  }

  return () => {
    askedAgain = true;
    if (!running) void run();
  };
}
