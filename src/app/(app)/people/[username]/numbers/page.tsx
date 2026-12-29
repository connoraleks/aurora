import type { Metadata } from "next";
import { NumbersPage } from "@/components/book-numbers-pages";
import { numbersPlace } from "./place";

export const metadata: Metadata = { title: "Books in numbers" };

/** A reader's books in numbers, for the people who can see their library. */
export default async function PersonNumbersPage({
  params,
  searchParams,
}: {
  params: Promise<{ username: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const [{ username }, query] = await Promise.all([params, searchParams]);
  const place = await numbersPlace(username);
  return place && <NumbersPage place={place} query={query} />;
}
