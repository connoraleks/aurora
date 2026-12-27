"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { getOperatorReports } from "@/lib/data";
import { createAdminClient } from "@/lib/supabase/admin";
import { createClient } from "@/lib/supabase/server";

const schema = z.object({
  reportId: z.uuid(),
  action: z.enum(["dismiss", "handled", "remove", "suspend"]),
  targetId: z.uuid().optional(),
});

// Supabase bans take a duration; this is a century.
const FOREVER = "876000h";

/**
 * Close a report as one of the people who run Book Worms: dismiss it, mark it handled, take
 * the content down, or suspend the account behind it. The database checks the operator
 * (operator_resolve_report); suspending also needs the service role, so it's checked here first.
 */
export async function resolveOperatorReportAction(formData: FormData) {
  const { reportId, action, targetId } = schema.parse(Object.fromEntries(formData));
  const supabase = await createClient();

  if (action === "suspend") {
    // Only operators get a list back, and the account to suspend comes from the report
    // itself, never from the form. The form names the account the operator was shown: if
    // the report now points at someone else, nobody is suspended.
    const reports = await getOperatorReports();
    const report = reports?.find((r) => r.id === reportId);
    if (!report?.target_user_id) return;
    if (report.target_user_id !== targetId) {
      throw new Error("That report changed since the page loaded. Reload and check it again.");
    }
    const { data: claims } = await supabase.auth.getClaims();
    if (report.target_user_id === claims?.claims?.sub) return;
    const admin = createAdminClient();
    if (!admin) throw new Error("Suspending needs SUPABASE_SECRET_KEY on the server.");
    const { error } = await admin.auth.admin.updateUserById(report.target_user_id, { ban_duration: FOREVER });
    if (error) throw new Error("Couldn't suspend that account.");
    const { error: noted } = await supabase.rpc("operator_resolve_report", { p_report: reportId, p_action: "suspended" });
    if (noted) throw new Error("The account is suspended, but the report couldn't be closed. Mark it handled.");
  } else {
    const { error } = await supabase.rpc("operator_resolve_report", { p_report: reportId, p_action: action });
    if (error) throw new Error("Couldn't update that report.");
  }
  revalidatePath("/reports");
}

/** Mark a feedback note handled, or open again. The database checks the operator. */
export async function markFeedbackAction(formData: FormData) {
  const { feedbackId, handled } = z
    .object({ feedbackId: z.uuid(), handled: z.enum(["yes", "no"]) })
    .parse(Object.fromEntries(formData));
  const supabase = await createClient();
  const { error } = await supabase.rpc("operator_mark_feedback", { p_feedback: feedbackId, p_handled: handled === "yes" });
  if (error) throw new Error("Couldn't update that note.");
  revalidatePath("/reports");
}

const yesNo = z.enum(["yes", "no"]).transform((v) => v === "yes");

/** The switch for lending book files: everyone, every club, or chosen ones. The database checks the operator. */
export async function switchLendingAction(formData: FormData) {
  const { on, everyClub } = z.object({ on: yesNo, everyClub: yesNo }).parse(Object.fromEntries(formData));
  const supabase = await createClient();
  const { error } = await supabase.rpc("operator_set_book_lending", { p_on: on, p_every_club: everyClub });
  if (error) throw new Error("Couldn't change that. Nothing was switched.");
  revalidatePath("/reports");
}

/** One club of the chosen ones. */
export async function switchClubLendingAction(formData: FormData) {
  const { club, allowed } = z.object({ club: z.uuid(), allowed: yesNo }).parse(Object.fromEntries(formData));
  const supabase = await createClient();
  const { error } = await supabase.rpc("operator_set_club_lending", { p_club: club, p_allowed: allowed });
  if (error) throw new Error("Couldn't change that. Nothing was switched.");
  revalidatePath("/reports");
}
