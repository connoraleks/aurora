/** The name in a page's address (/authors/Frank%20Herbert), or as it came when it isn't written right. */
export function nameFrom(raw: string): string {
  try {
    return decodeURIComponent(raw).trim().slice(0, 200);
  } catch {
    return raw.trim().slice(0, 200);
  }
}
