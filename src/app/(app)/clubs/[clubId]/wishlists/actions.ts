"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { createClient } from "@/lib/supabase/server";

export interface WishlistFormState {
  error?: string;
  ok?: string;
}

function refresh(clubId: string) {
  revalidatePath(`/clubs/${clubId}/wishlists`);
  revalidatePath(`/clubs/${clubId}/vote`);
  revalidatePath(`/clubs/${clubId}`);
}

const bringSchema = z.object({
  clubId: z.uuid(),
  // "want" = the Want to read list, otherwise a custom shelf id.
  source: z.union([z.literal("want"), z.uuid()]),
});

export async function bringWishlistAction(_prev: WishlistFormState, formData: FormData): Promise<WishlistFormState> {
  const parsed = bringSchema.safeParse({ clubId: formData.get("clubId"), source: formData.get("source") });
  if (!parsed.success) return { error: "Pick a list to bring." };
  const supabase = await createClient();
  const { data: claims } = await supabase.auth.getClaims();
  const userId = claims?.claims.sub;
  if (!userId) return { error: "Sign in first." };
  const { error } = await supabase.from("club_wishlists").upsert(
    {
      club_id: parsed.data.clubId,
      user_id: userId,
      collection_id: parsed.data.source === "want" ? null : parsed.data.source,
    },
    { onConflict: "club_id,user_id" },
  );
  if (error) return { error: "Couldn't share that list with the club." };
  refresh(parsed.data.clubId);
  return { ok: "Your wishlist is in." };
}

export async function stopSharingWishlistAction(formData: FormData) {
  const clubId = z.uuid().parse(formData.get("clubId"));
  const supabase = await createClient();
  const { data: claims } = await supabase.auth.getClaims();
  const userId = claims?.claims.sub;
  if (!userId) return;
  await supabase.from("club_wishlists").delete().eq("club_id", clubId).eq("user_id", userId);
  refresh(clubId);
}

const nominateSchema = z.object({
  clubId: z.uuid(),
  roundId: z.uuid(),
  bookId: z.uuid(),
  count: z.coerce.number().int().min(1).max(500),
  returns: z.literal("vote").optional(),
});

/** A member nominates a book from the wishlists with their own nomination. */
export async function nominateOverlapAction(_prev: WishlistFormState, formData: FormData): Promise<WishlistFormState> {
  const parsed = nominateSchema.safeParse(Object.fromEntries(formData));
  if (!parsed.success) return { error: "Couldn't nominate that book." };
  const supabase = await createClient();
  const { error } = await supabase
    .from("round_nominations")
    .insert({
      round_id: parsed.data.roundId,
      book_id: parsed.data.bookId,
      // On one list, their name says enough.
      pitch: parsed.data.count > 1 ? `On ${parsed.data.count} wishlists` : null,
    });
  if (error) {
    return {
      error:
        error.code === "23505"
          ? "That book is already nominated."
          : error.message.includes("all your nominations")
            ? "You've used all your nominations for this round."
            : "Nominations are closed for this round.",
    };
  }
  refresh(parsed.data.clubId);
  if (parsed.data.returns) redirect(`/clubs/${parsed.data.clubId}/vote`);
  return { ok: "Nominated." };
}

const seedSchema = z.object({
  clubId: z.uuid(),
  count: z.coerce.number().int().min(1).max(10),
});

/** Admins put the top overlaps up for a vote (open round, or a new one). */
export async function nominateTopOverlapsAction(_prev: WishlistFormState, formData: FormData): Promise<WishlistFormState> {
  const parsed = seedSchema.safeParse({ clubId: formData.get("clubId"), count: formData.get("count") ?? 5 });
  if (!parsed.success) return { error: "Pick between 1 and 10 books." };
  const supabase = await createClient();
  const { error } = await supabase.rpc("nominate_wishlist_overlaps", { p_club: parsed.data.clubId, p_count: parsed.data.count });
  if (error) {
    return {
      error: error.message.includes("voting is already open")
        ? "Voting is already open. Close that round first."
        : error.message.includes("no overlaps")
          ? "Every overlap is already nominated or a club book."
          : "Only club admins can start a vote.",
    };
  }
  refresh(parsed.data.clubId);
  return { ok: "Added to the vote." };
}
