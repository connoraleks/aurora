import "server-only";

import { notFound } from "next/navigation";
import type { Whose } from "@/components/book-numbers";
import { firstName } from "@/domain/words";
import { findPerson } from "@/lib/data";
import { getViewer } from "@/lib/supabase/server";

/** Whose page an address under /people/<username> is, and the way back to their profile. */
export interface PersonPlace {
  viewerId: string;
  readerId: string;
  whose: Whose;
  /** /people/<username> */
  href: string;
  back: { href: string; label: string };
}

/**
 * Finds who the name in the address is. Your own name leads to the same pages, said as yours.
 * Whether you may see what is on them is each page's own check.
 */
export async function personPlace(username: string): Promise<PersonPlace | null> {
  const [viewer, person] = await Promise.all([getViewer(), findPerson(username)]);
  if (!viewer) return null;
  if (!person) notFound();
  const mine = person.id === viewer.id;
  const href = `/people/${person.username}`;
  return {
    viewerId: viewer.id,
    readerId: person.id,
    whose: mine ? { mine: true } : { mine: false, name: firstName(person.display_name) },
    href,
    back: { href, label: mine ? "Your profile" : person.display_name },
  };
}
