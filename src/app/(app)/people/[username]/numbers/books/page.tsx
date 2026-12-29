import type { Metadata } from "next";
import { NumbersBooksPage } from "@/components/book-numbers-pages";
import { numbersPlace } from "../place";

export const metadata: Metadata = { title: "Books in numbers" };

/** The books behind one of a reader's numbers. */
export default async function PersonNumbersBooksPage({
  params,
  searchParams,
}: {
  params: Promise<{ username: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const [{ username }, query] = await Promise.all([params, searchParams]);
  const place = await numbersPlace(username);
  return place && <NumbersBooksPage place={place} query={query} />;
}
