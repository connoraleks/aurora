"use client";

import { useActionState, useState } from "react";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Field, Input } from "@/components/ui/field";
import { deleteAccountAction, type FormState } from "./actions";

export function DeleteAccount({ username }: { username: string }) {
  const [open, setOpen] = useState(false);
  const [state, action, pending] = useActionState<FormState, FormData>(deleteAccountAction, {});

  if (!open) {
    return (
      <div className="flex flex-col gap-1.5 border-t border-line pt-5">
        <p className="text-sm font-medium text-ink">Delete account</p>
        <p className="text-sm text-ink-muted">Permanently removes your profile, library, progress, goals and settings.</p>
        <Button type="button" variant="ghost" edge="start" size="sm" className="self-start text-danger" onClick={() => setOpen(true)}>
          Delete my account…
        </Button>
      </div>
    );
  }

  return (
    <form action={action} className="flex flex-col gap-4 rounded-2xl border border-danger/40 bg-danger-soft p-5">
      <p className="font-medium text-ink">Delete your account for good?</p>
      <ul className="list-disc space-y-1 pl-5 text-sm text-ink-muted">
        <li>Your profile, library, progress, reviews, goals and settings are erased. This can&apos;t be undone.</li>
        <li>Clubs you own pass to the longest-standing admin (or member). Clubs with nobody else in them are deleted.</li>
        <li>Your discussion comments stay in their clubs, shown as from a deleted account.</li>
        <li>Book files on your devices, in your iCloud, in Dropbox and on a home server aren&apos;t touched. Download your data first if you want a copy.</li>
        <li>
          Signed in with Apple? Deleting from the iPhone app also removes Book Worms from your Apple Account. From here, remove it
          yourself under{" "}
          <a className="underline" href="https://account.apple.com/account/manage" target="_blank" rel="noreferrer">
            Apple Account → Sign in with Apple
          </a>
          .
        </li>
      </ul>
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      <Field label={`Type ${username} to confirm`} error={state.fieldErrors?.confirm}>
        {(props) => <Input {...props} name="confirm" autoCapitalize="none" autoComplete="off" spellCheck={false} required />}
      </Field>
      <div className="flex flex-wrap gap-2">
        <Button type="submit" variant="danger" disabled={pending}>
          {pending ? "Deleting…" : "Delete my account"}
        </Button>
        <Button type="button" variant="ghost" onClick={() => setOpen(false)}>
          Cancel
        </Button>
      </div>
    </form>
  );
}
