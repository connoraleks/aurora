import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { z } from "zod";
import { PageHeader } from "@/components/ui/page-header";
import { ADD_NOTE } from "@/domain/club-shelf";
import { findFreeBooks } from "@/lib/club-shelf";
import { getClub } from "@/lib/data";
import { createClient } from "@/lib/supabase/server";
import { FreeBookSearch } from "./free-book-search";

export const metadata: Metadata = { title: "Add a free book" };

export default async function AddFreeBookPage({ params }: PageProps<"/clubs/[clubId]/shelf/add">) {
  const { clubId } = await params;
  if (!z.uuid().safeParse(clubId).success) notFound();
  const [club, suggestions] = await Promise.all([getClub(clubId), createClient().then((supabase) => findFreeBooks(supabase, clubId, "", "eng"))]);
  if (!club) notFound();
  return (
    <div className="mx-auto w-full max-w-2xl">
      <PageHeader back={{ href: `/clubs/${club.id}/shelf`, label: "Club shelf" }} title="Add a free book" description={ADD_NOTE} />
      <FreeBookSearch clubId={club.id} suggestions={suggestions} />
    </div>
  );
}
