import "server-only";

import { notFound } from "next/navigation";
import type { NumbersPlace } from "@/components/book-numbers-pages";
import { firstName } from "@/domain/words";
import { findPerson } from "@/lib/data";
import { getViewer } from "@/lib/supabase/server";

/**
 * Whose numbers a /people/<username>/numbers address shows. Your own name leads to the same
 * page as Your reading does, said as yours. Somebody you can't see has no such page: the
 * numbers' own check answers that, so this only finds who the name is.
 */
export async function numbersPlace(username: string): Promise<NumbersPlace | null> {
  const [viewer, person] = await Promise.all([getViewer(), findPerson(username)]);
  if (!viewer) return null;
  if (!person) notFound();
  const mine = person.id === viewer.id;
  return {
    viewerId: viewer.id,
    readerId: person.id,
    whose: mine ? { mine: true } : { mine: false, name: firstName(person.display_name) },
    base: `/people/${person.username}/numbers`,
    back: { href: `/people/${person.username}`, label: mine ? "Your profile" : person.display_name },
  };
}
