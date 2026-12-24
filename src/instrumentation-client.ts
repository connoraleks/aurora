import { reportBrowserError } from "@/lib/report-error";

/**
 * Next.js runs this before the page comes to life, so errors from the very start are caught.
 * Errors a page's own error screen handles are reported by `PageError`.
 */
window.addEventListener("error", (event) => reportBrowserError(event.error, { handled: false }));
window.addEventListener("unhandledrejection", (event) => reportBrowserError(event.reason, { handled: false }));
