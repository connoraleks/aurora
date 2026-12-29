import "server-only";

import type { NumbersPlace } from "@/components/book-numbers-pages";
import { personPlace } from "../person-place";

/**
 * Whose numbers a /people/<username>/numbers address shows. Your own name leads to the same
 * page as Your reading does, said as yours. Somebody you can't see has no such page: the
 * numbers' own check answers that, so this only finds who the name is.
 */
export async function numbersPlace(username: string): Promise<NumbersPlace | null> {
  const place = await personPlace(username);
  return place && { viewerId: place.viewerId, readerId: place.readerId, whose: place.whose, base: `${place.href}/numbers`, back: place.back };
}
