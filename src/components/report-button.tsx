"use client";

import { useActionState, useState } from "react";
import { reportAction, type ReportState } from "@/app/(app)/friends/actions";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Textarea } from "@/components/ui/field";

const REASONS = [
  { value: "spoilers", label: "Unmarked spoilers" },
  { value: "harassment", label: "Harassment or bullying" },
  { value: "hate", label: "Hate speech" },
  { value: "sexual", label: "Sexual content" },
  { value: "spam", label: "Spam" },
  { value: "piracy", label: "Sharing book files or piracy" },
  { value: "other", label: "Something else" },
];

type Subject = "user" | "comment" | "club" | "meeting" | "quote" | "guestbook" | "friend_note" | "message" | "review_reply" | "shelf" | "shelf_reply";

/**
 * The report form by itself, for a "Report" row in a three-dot menu: the menu row opens it
 * where there is room, and `onCancel` puts it away. Comment and meeting reports, and those
 * about a message in a club's chat, go to the club's admins.
 */
export function ReportForm({ subjectType, subjectId, onCancel }: { subjectType: Subject; subjectId: string; onCancel: () => void }) {
  const [state, action, pending] = useActionState<ReportState, FormData>(reportAction, {});
  if (state.done) return <span className="py-1.5 text-xs text-ink-faint">Reported. Thanks.</span>;
  return (
    <form action={action} className="mt-2 flex w-full max-w-md flex-col gap-2 glass rounded-xl p-3">
      <input type="hidden" name="subjectType" value={subjectType} />
      <input type="hidden" name="subjectId" value={subjectId} />
      <fieldset className="flex flex-col gap-1.5">
        <legend className="mb-1 text-sm font-medium">What&apos;s wrong?</legend>
        {REASONS.map((r) => (
          <label key={r.value} className="flex items-center gap-2 text-sm">
            <input type="radio" name="reason" value={r.value} required className="accent-accent" />
            {r.label}
          </label>
        ))}
      </fieldset>
      <Textarea name="details" maxLength={2000} placeholder="Anything else we should know? (optional)" className="min-h-16" aria-label="Details" />
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      <div className="flex gap-2">
        <Button type="submit" size="sm" variant="danger" disabled={pending}>
          {pending ? "Sending…" : "Send report"}
        </Button>
        <Button size="sm" variant="ghost" onClick={onCancel}>
          Cancel
        </Button>
      </div>
    </form>
  );
}

/** Report a comment, message, person, meeting, club, quote or guestbook note, as a button that opens the form in place. */
export function ReportButton({
  subjectType,
  subjectId,
  label = "Report",
}: {
  subjectType: Subject;
  subjectId: string;
  label?: string;
}) {
  const [open, setOpen] = useState(false);
  if (!open) {
    return (
      <Button size="sm" variant="ghost" onClick={() => setOpen(true)}>
        {label}
      </Button>
    );
  }
  return <ReportForm subjectType={subjectType} subjectId={subjectId} onCancel={() => setOpen(false)} />;
}
