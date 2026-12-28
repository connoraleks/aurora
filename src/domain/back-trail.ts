/**
 * The way back: a page's "← Library" leads to the page you came from, not to the one page it
 * was written for. Stats opens from Home, your profile and Search; a cover picker from a book's
 * page and from its menu in the Library. The iPhone app gets this from its navigation stack;
 * the website keeps this short trail of the pages you walked through in this browser tab.
 */
export interface TrailPage {
  /** Without the query: what makes it the same page. */
  path: string;
  /** With the query, so the Library comes back on the same shelf and filter. */
  url: string;
  /** What to call it, noted as you leave it. */
  label: string | null;
}

/** The pages that start a trail: each tab's own, and Search. They have no way back. */
const ROOTS: Record<string, string> = {
  "/home": "Home",
  "/shelf": "Library",
  "/shelf/discover": "Discover",
  "/friends": "Friends",
  "/clubs": "Clubs",
  "/messages": "Messages",
  "/search": "Search",
};

/**
 * Pages you pass through to do one thing. Once it's done they're no place to go back to: from
 * a meeting you just made, back is the club, not the empty form.
 */
const STEP =
  /^\/(clubs\/new|clubs\/[^/]+\/meetings\/new|clubs\/[^/]+\/meetings\/[^/]+\/edit|books\/add|books\/[^/]+\/(share|cover)|shelf\/import|shelf\/discover\/tune|home\/arrange|profile\/customize(\/(bookcase|theme))?|messages\/new)$/;

const LONGEST = 20;

/** The trail after opening a page: forward adds it, going back to the last one takes a step off. */
export function visit(trail: readonly TrailPage[], page: { path: string; url: string }): TrailPage[] {
  const last = trail.at(-1);
  if (last?.path === page.path) return [...trail.slice(0, -1), { ...last, url: page.url }];
  if (page.path in ROOTS) return [{ ...page, label: ROOTS[page.path] }];
  const step = !!last && STEP.test(last.path);
  let rest = step ? trail.slice(0, -1) : trail;
  // Editing something and landing anywhere but on it: it was deleted, so there's no going back to it.
  if (step && last.path.endsWith("/edit") && last.path !== `${page.path}/edit`) rest = rest.filter((p) => last.path !== `${p.path}/edit`);
  // Done with a form: anywhere it leads that you'd been already is a way back too.
  const at = step ? rest.findLastIndex((p) => p.path === page.path) : trail.at(-2)?.path === page.path ? trail.length - 2 : -1;
  if (at >= 0) return [...rest.slice(0, at), { ...rest[at], url: page.url }];
  return [...rest, { ...page, label: null }].slice(-LONGEST);
}

/**
 * The trail as a whole new page loads. A link tapped before a page's scripts ran left that page
 * unnoted, and back led to the one before it. So the page the browser says you came `from`, and
 * the one it loaded, are noted first. Neither has a name yet: until one does, `wayBack` keeps a
 * page's own link.
 */
export function arrive(trail: readonly TrailPage[], from: string | null, landed: string): TrailPage[] {
  return [from, landed].reduce<TrailPage[]>((so, url) => (url ? visit(so, { path: url.split("?")[0], url }) : so), [...trail]);
}

/** The page before `path`, or null when it's a tab's own page or you arrived straight on it. */
export function pageBefore(trail: readonly TrailPage[], path: string): TrailPage | null {
  if (path in ROOTS) return null;
  return visit(trail, { path, url: path }).at(-2) ?? null;
}

/** Where a page's back link leads: the page before it, or `fixed` when there isn't one. */
export function wayBack(before: TrailPage | null, fixed: { href: string; label: string }): { href: string; label: string } {
  if (!before) return fixed;
  const [address, hash] = fixed.href.split("#");
  // The page it was written for: its own words, and the spot on it, but the query you left.
  if (before.path === address.split("?")[0]) return { href: hash ? `${before.url}#${hash}` : before.url, label: fixed.label };
  return before.label ? { href: before.url, label: before.label } : fixed;
}

/** Pages about one thing, whose tab title only says what kind ("Book"): their heading has its name. */
const NAMED = /^\/(books|clubs|people|buddy-reads|messages)\/[^/]+$|^\/clubs\/[^/]+\/(books|meetings)\/[^/]+$/;

/** What to call a page in a back link. */
export function pageLabel(path: string, title: string, heading: string | null | undefined, me?: string): string | null {
  if (path in ROOTS) return ROOTS[path];
  if (me && path.toLowerCase() === `/people/${me}`.toLowerCase()) return "Your profile";
  const named = NAMED.test(path) ? heading?.replace(/\s+/g, " ").trim() : null;
  return named || title.replace(/ · Book Worms$/, "").trim() || null;
}
