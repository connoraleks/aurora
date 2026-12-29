import type { Metadata } from "next";
import { NumbersPage } from "@/components/book-numbers-pages";
import { getViewer } from "@/lib/supabase/server";

export const metadata: Metadata = { title: "Your books in numbers" };

/** Your finished books by rating, genre, author, decade and length, for a year or all time. */
export default async function MyNumbersPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const [viewer, query] = await Promise.all([getViewer(), searchParams]);
  if (!viewer) return null;
  return (
    <NumbersPage
      place={{
        viewerId: viewer.id,
        readerId: viewer.id,
        whose: { mine: true },
        base: "/stats/numbers",
        back: { href: "/stats", label: "Your reading" },
      }}
      query={query}
    />
  );
}
