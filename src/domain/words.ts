/**
 * The small wording that turns up all over the app: numbers with their commas, "3 books", a
 * first name, "Ana, Leo and 2 more". The iPhone app's is ios/Shared/Words.swift.
 */

/** "1,234", the same for every reader (the app is in US English), so the server and the browser agree. */
export const formatCount = (n: number): string => Math.round(n).toLocaleString("en-US");

/** "1 book", "1,234 books", "2 finishes". */
export const counted = (n: number, one: string, many = `${one}s`): string => `${formatCount(n)} ${n === 1 ? one : many}`;

/** "Ana" for "Ana de la Cruz". */
export const firstName = (name: string): string => name.trim().split(/\s+/)[0] || name;

/** "Ana's", and "The Night Owls'" for a name that ends in s. */
export const possessive = (name: string): string => `${name}${name.endsWith("s") ? "'" : "'s"}`;

/** "Piranesi", "Piranesi and Circe", "Piranesi, Circe and Emma": all of them. */
export const listed = (items: readonly string[], word: "and" | "or" = "and"): string =>
  items.length < 2 ? (items[0] ?? "") : `${items.slice(0, -1).join(", ")} ${word} ${items[items.length - 1]}`;

/**
 * "Ana, Leo and 3 more": up to `most` are all named, a longer list only by its first two.
 * People can be "others" ("Ana, Leo and 1 other").
 */
export function listedShort(items: readonly string[], { most = 3, rest = "more" }: { most?: 2 | 3; rest?: "more" | "others" } = {}): string {
  if (items.length <= most) return listed(items);
  const left = items.length - 2;
  return `${items[0]}, ${items[1]} and ${left} ${rest === "others" && left === 1 ? "other" : rest}`;
}
