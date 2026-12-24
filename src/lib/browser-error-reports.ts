import { REPORTS_PER_PAGE, browserReport, envelope, reportGate, reportSettings } from "@/domain/error-reports";
import { USAGE_STATS_OPT_OUT, usageCookieOff } from "@/domain/usage-stats";

/**
 * Sends a browser error to Sentry. Loaded only once something has broken
 * (src/instrumentation-client.ts), so it costs a working page nothing. What a report holds is
 * decided in src/domain/error-reports.ts. Saves nothing in the browser; the usage-stats switch
 * (its cookie) turns this off too.
 */
const gate = reportGate(REPORTS_PER_PAGE);
const seen = new WeakSet<object>();

function switchedOff(): boolean {
  const cookie = document.cookie.split("; ").find((part) => part.startsWith(`${USAGE_STATS_OPT_OUT}=`));
  return usageCookieOff(cookie?.slice(USAGE_STATS_OPT_OUT.length + 1));
}

export function sendBrowserError(error: unknown, pathname: string, handled: boolean) {
  const settings = reportSettings();
  if (!settings.environment || switchedOff()) return;
  // The same error can reach both the page's error screen and the window.
  if (typeof error === "object" && error !== null) {
    if (seen.has(error)) return;
    seen.add(error);
  }
  const page = { origin: window.location.origin, pathname, width: window.innerWidth, handled, userAgent: navigator.userAgent };
  const report = browserReport(error, page, settings);
  if (!report || !gate(report)) return;
  const { url, body } = envelope(report);
  // No cookies and no page address go with it.
  fetch(url, { method: "POST", body, keepalive: true, credentials: "omit", referrerPolicy: "no-referrer" }).catch(() => {});
}
