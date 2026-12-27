"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { CLUB_GOAL_LIMITS, clubGoalPath } from "@/domain/club-goals";
import { formatCount } from "@/domain/words";
import { createClient } from "@/lib/supabase/server";

export interface ClubGoalState {
  error?: string;
  ok?: boolean;
}

const schema = z
  .object({
    clubId: z.string().uuid(),
    year: z.coerce.number().int().min(2000).max(2100),
    kind: z.enum(["books", "pages"]),
    target: z.union([z.literal(""), z.coerce.number().int("Use a whole number.")]),
  })
  .superRefine((v, ctx) => {
    if (v.target === "") return;
    const { min, max } = CLUB_GOAL_LIMITS[v.kind];
    if (v.target < min || v.target > max) {
      ctx.addIssue({
        code: "custom",
        path: ["target"],
        message: `Pick between ${formatCount(min)} and ${formatCount(max)} ${v.kind}.`,
      });
    }
  });

/** Set, change or (with an empty target) take down a club's goal. Owner and admins only (checked by the database). */
export async function setClubGoalAction(_prev: ClubGoalState, form: FormData): Promise<ClubGoalState> {
  const parsed = schema.safeParse({
    clubId: form.get("clubId"),
    year: form.get("year"),
    kind: form.get("kind"),
    target: form.get("target") ?? "",
  });
  if (!parsed.success) return { error: parsed.error.issues[0]?.message ?? "Enter a number." };
  const { clubId, year, kind, target } = parsed.data;
  const supabase = await createClient();
  const { error } = await supabase.rpc("set_club_goal", {
    p_club: clubId,
    p_year: year,
    p_kind: kind,
    p_target: target === "" ? null : target,
  });
  if (error) {
    return { error: error.code === "42501" ? "Only the club's owner or an admin can set its goal." : "Couldn't save the goal. Try again." };
  }
  revalidatePath(`/clubs/${clubId}`);
  revalidatePath(clubGoalPath(clubId));
  return { ok: true };
}
