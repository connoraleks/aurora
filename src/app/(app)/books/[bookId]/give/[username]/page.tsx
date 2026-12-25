import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { z } from "zod";
import { loadGift } from "@/lib/give-a-book";
import { createClient, getViewer } from "@/lib/supabase/server";
import { GiftView } from "./gift-view";

export const metadata: Metadata = { title: "Give a book" };

/** The ways to buy a friend a book from their want-to-read list. Opened from the menu on their bookcase. */
export default async function GiveBookPage({ params }: PageProps<"/books/[bookId]/give/[username]">) {
  const [{ bookId, username }, viewer, supabase] = await Promise.all([params, getViewer(), createClient()]);
  if (!viewer || !z.uuid().safeParse(bookId).success) notFound();
  const gift = await loadGift(supabase, viewer.id, bookId, username);
  if (!gift) notFound();
  return <GiftView gift={gift} />;
}
