"use client";

import { useActionState, useState, useTransition } from "react";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Textarea } from "@/components/ui/field";
import { FEEDBACK_MAX } from "@/domain/limits";
import { storeUsageOptOut } from "@/lib/usage-client";
import { saveSettingsAction, sendFeedbackAction, type FormState } from "./actions";

/** "Send feedback": a note straight to the people who make Book Worms. */
export function FeedbackForm() {
  const [body, setBody] = useState("");
  const [state, action, pending] = useActionState<FormState, FormData>(async (prev, form) => {
    const result = await sendFeedbackAction(prev, form);
    // Clear the box once the note is in, so a second one starts fresh.
    if (result.ok) setBody("");
    return result;
  }, {});

  return (
    <form action={action} className="flex flex-col gap-3">
      <p className="text-sm text-ink-muted">
        Something confusing, broken, or missing? Tell us in your own words. It goes straight to the people who make Book Worms.
      </p>
      <Textarea
        name="body"
        value={body}
        onChange={(e) => setBody(e.target.value)}
        maxLength={FEEDBACK_MAX}
        required
        placeholder="What were you trying to do, and what happened?"
        aria-label="Your feedback"
        className="min-h-28"
      />
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      {state.ok && !body && <Alert tone="success">Thanks! We read every note.</Alert>}
      <div>
        <Button type="submit" disabled={pending || !body.trim()}>
          {pending ? "Sending…" : "Send feedback"}
        </Button>
      </div>
    </form>
  );
}

/**
 * Anonymous usage stats and crash reports on or off. Saved on the account, so one switch covers the website and
 * the iPhone app; the cookie is this browser's copy, set at once so the very next action obeys.
 */
export function UsageStatsSetting({ initialOn }: { initialOn: boolean }) {
  const [on, setOn] = useState(initialOn);
  const [failed, setFailed] = useState(false);
  const [, startSaving] = useTransition();
  const change = (next: boolean) => {
    setOn(next);
    setFailed(false);
    storeUsageOptOut(!next);
    startSaving(async () => {
      const result = await saveSettingsAction({ share_usage_stats: next });
      if (result.error) {
        setOn(!next);
        storeUsageOptOut(next);
        setFailed(true);
      }
    });
  };
  return (
    <div className="flex flex-col gap-2">
      <label className="flex items-start gap-3 text-sm">
        <input type="checkbox" checked={on} onChange={(e) => change(e.target.checked)} className="mt-0.5 size-5 shrink-0 accent-accent" />
        <span className="flex flex-col gap-0.5">
          <span className="font-medium text-ink">Share anonymous usage stats and crash reports</span>
          <span className="text-ink-muted">
            Counts like &ldquo;someone opened Library&rdquo; help us see what&apos;s hard to use, and crash reports help us fix what breaks. Never
            your name, books, clubs or anything you type. This switch covers the website and the iPhone app.
          </span>
        </span>
      </label>
      {failed && <Alert tone="danger">Couldn&apos;t save that. Try again.</Alert>}
    </div>
  );
}
