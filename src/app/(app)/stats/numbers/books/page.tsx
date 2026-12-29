import type { Metadata } from "next";
import { NumbersBooksPage } from "@/components/book-numbers-pages";
import { getViewer } from "@/lib/supabase/server";

export const metadata: Metadata = { title: "Your books in numbers" };

/** The books behind one of your numbers: a genre, a rating, a decade. */
export default async function MyNumbersBooksPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const [viewer, query] = await Promise.all([getViewer(), searchParams]);
  if (!viewer) return null;
  return (
    <NumbersBooksPage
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
