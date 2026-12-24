/**
 * Hands an error to the reporter, fetching the reporter the first time. Small on purpose: this
 * is the only part of error reports that loads with every page. The screen is read now,
 * because the reader may have moved on by the time the reporter arrives.
 */
export function reportBrowserError(error: unknown, { handled }: { handled: boolean }) {
  if (!process.env.AURORA_ERROR_REPORTS) return;
  const { pathname } = window.location;
  import("./browser-error-reports").then(
    ({ sendBrowserError }) => sendBrowserError(error, pathname, handled),
    () => {},
  );
}
