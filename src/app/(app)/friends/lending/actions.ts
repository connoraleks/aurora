"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { LEND_NOTE_MAX, LOAN_MESSAGE_MAX, loanError } from "@/domain/lending";
import { createClient, getViewer } from "@/lib/supabase/server";

export interface LoanState {
  error?: string;
  /** Changes on every success, so a form can say so. */
  done?: number;
}

function refresh(bookId: string | null) {
  revalidatePath("/friends");
  revalidatePath("/friends/lending", "layout");
  revalidatePath("/shelf");
  if (bookId) revalidatePath(`/books/${bookId}`);
}

const bookOf = (form: FormData) => {
  const id = z.uuid().safeParse(form.get("bookId"));
  return id.success ? id.data : null;
};

const lendSchema = z.object({
  copy: z.uuid(),
  on: z.boolean(),
  days: z.union([z.literal(14), z.literal(28), z.null()]),
  note: z.string().trim().max(LEND_NOTE_MAX, `The note can be ${LEND_NOTE_MAX} characters at most.`),
});

/** Put a copy of yours on the lending shelf, change how you lend it, or take it off. */
export async function setLendingAction(form: FormData): Promise<LoanState> {
  if (!(await getViewer())) return { error: "Sign in first." };
  const days = form.get("days");
  const parsed = lendSchema.safeParse({
    copy: form.get("copy"),
    on: form.get("on") === "true",
    days: days ? Number(days) : null,
    note: form.get("note") ?? "",
  });
  if (!parsed.success) return { error: parsed.error.issues[0]?.message ?? "Check the form and try again." };
  const p = parsed.data;
  const supabase = await createClient();
  const { error } = await supabase.rpc("set_lending", { p_user_book: p.copy, p_on: p.on, p_remind_days: p.days, p_note: p.note || null });
  if (error) return { error: loanError(error) };
  refresh(bookOf(form));
  return { done: Date.now() };
}

/** Ask a friend for their copy; when someone has it, this joins the waitlist. */
export async function askToBorrowAction(_prev: LoanState, form: FormData): Promise<LoanState> {
  if (!(await getViewer())) return { error: "Sign in first." };
  const copy = z.uuid().safeParse(form.get("copy"));
  const message = z.string().trim().max(LOAN_MESSAGE_MAX).safeParse(form.get("message") ?? "");
  if (!copy.success) return { error: "That book isn't here anymore." };
  if (!message.success) return { error: `Messages can be ${LOAN_MESSAGE_MAX} characters at most.` };
  const supabase = await createClient();
  const { error } = await supabase.rpc("ask_to_borrow", { p_user_book: copy.data, p_message: message.data || null });
  if (error) return { error: loanError(error) };
  refresh(bookOf(form));
  return { done: Date.now() };
}

/** Undo after "Not now": the request is back where it was in line. */
export async function undoNotNowAction(loan: string, bookId: string): Promise<{ error?: string }> {
  const id = z.uuid().safeParse(loan);
  if (!id.success) return { error: "That request is no longer open." };
  const supabase = await createClient();
  const { error } = await supabase.rpc("undo_loan_not_now", { p_loan: id.data });
  if (error) return { error: loanError(error) };
  refresh(z.uuid().safeParse(bookId).data ?? null);
  return {};
}

/** Everything else that happens to a loan or a request, by the button that was pressed (`op`). */
export async function loanAction(_prev: LoanState, form: FormData): Promise<LoanState> {
  if (!(await getViewer())) return { error: "Sign in first." };
  const id = z.uuid().safeParse(form.get("loan"));
  if (!id.success) return { error: "That one isn't here anymore." };
  const note = z.string().trim().max(LOAN_MESSAGE_MAX).safeParse(form.get("note") ?? "");
  if (!note.success) return { error: `Messages can be ${LOAN_MESSAGE_MAX} characters at most.` };
  const supabase = await createClient();
  const run = async () => {
    switch (form.get("op")) {
      case "lend":
        return supabase.rpc("answer_loan_request", { p_loan: id.data, p_lend: true });
      case "not_now":
        return supabase.rpc("answer_loan_request", { p_loan: id.data, p_lend: false });
      case "ask_back":
        return supabase.rpc("ask_for_book_back", { p_loan: id.data, p_note: note.data || null });
      case "return":
        return supabase.rpc("return_loan", { p_loan: id.data });
      case "more_time":
        return supabase.rpc("keep_loan_longer", { p_loan: id.data });
      case "cancel":
        return supabase.rpc("cancel_loan_request", { p_loan: id.data });
      // `loan` is the copy here: it's home, and yours until you say this.
      case "ready":
        return supabase.rpc("ready_to_lend", { p_user_book: id.data });
      default:
        return { error: { message: "unknown", hint: null } };
    }
  };
  const { error } = await run();
  if (error) return { error: loanError(error) };
  refresh(bookOf(form));
  return { done: Date.now() };
}
