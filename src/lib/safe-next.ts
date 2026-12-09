/** Only allow same-site relative redirects after sign-in (no open redirects). */
export function safeNextPath(next: string | null | undefined, fallback = "/home"): string {
  if (!next || !next.startsWith("/")) return fallback;
  // Resolve the way browsers and `new URL` do: they drop tabs and newlines and treat "\" as
  // "/", so "/\t/evil.com" becomes "//evil.com". Anything that leaves the site is refused.
  const base = "https://same-site.invalid";
  let url: URL;
  try {
    url = new URL(next, base);
  } catch {
    return fallback;
  }
  if (url.origin !== base) return fallback;
  return url.pathname + url.search + url.hash;
}
