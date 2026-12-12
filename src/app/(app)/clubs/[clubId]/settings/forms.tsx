"use client";

import { useActionState, useState } from "react";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Field, Input, Textarea } from "@/components/ui/field";
import {
  deleteClubAction,
  leaveClubAction,
  saveClubDetailsAction,
  transferOwnershipAction,
  type ClubSettingsState,
} from "./actions";

export function ClubDetailsForm({ clubId, name, description }: { clubId: string; name: string; description: string | null }) {
  const [state, action, pending] = useActionState<ClubSettingsState, FormData>(saveClubDetailsAction, {});
  return (
    <form action={action} className="flex flex-col gap-4">
      <input type="hidden" name="clubId" value={clubId} />
      <Field label="Club name" error={state.fieldErrors?.name}>
        {(props) => <Input {...props} name="name" defaultValue={name} maxLength={80} required />}
      </Field>
      <Field label="Description" hint="Optional. What you read, when you meet." error={state.fieldErrors?.description}>
        {(props) => <Textarea {...props} name="description" defaultValue={description ?? ""} maxLength={1000} />}
      </Field>
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      {state.ok && !pending && <Alert tone="success">{state.ok}</Alert>}
      <div>
        <Button type="submit" disabled={pending}>
          {pending ? "Saving…" : "Save"}
        </Button>
      </div>
    </form>
  );
}

export function TransferOwnership({ clubId, members }: { clubId: string; members: { id: string; name: string }[] }) {
  const [state, action, pending] = useActionState<ClubSettingsState, FormData>(transferOwnershipAction, {});
  return (
    <form action={action} className="flex flex-col gap-3">
      <input type="hidden" name="clubId" value={clubId} />
      <p className="text-sm text-ink-muted">The new owner can do everything you can. You stay on as an admin.</p>
      <div className="flex flex-wrap items-center gap-2">
        <select
          name="userId"
          required
          defaultValue=""
          aria-label="New owner"
          className="h-10 min-w-0 flex-1 rounded-xl border border-line bg-surface px-3 text-base text-ink sm:text-sm"
        >
          <option value="" disabled>
            Choose a member
          </option>
          {members.map((m) => (
            <option key={m.id} value={m.id}>
              {m.name}
            </option>
          ))}
        </select>
        <Button type="submit" variant="secondary" disabled={pending}>
          {pending ? "Handing over…" : "Make owner"}
        </Button>
      </div>
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      {state.ok && !pending && <Alert tone="success">{state.ok}</Alert>}
    </form>
  );
}

export function LeaveClub({ clubId, clubName }: { clubId: string; clubName: string }) {
  const [open, setOpen] = useState(false);
  const [state, action, pending] = useActionState<ClubSettingsState, FormData>(leaveClubAction, {});
  if (!open) {
    return (
      <div className="flex flex-col gap-2">
        <p className="text-sm text-ink-muted">You can join again with a new invite. Your comments stay in the discussion.</p>
        <Button type="button" variant="ghost" size="sm" className="self-start text-danger" onClick={() => setOpen(true)}>
          Leave {clubName}…
        </Button>
      </div>
    );
  }
  return (
    <form action={action} className="flex flex-col gap-3 rounded-2xl border border-danger/40 bg-danger-soft p-5">
      <input type="hidden" name="clubId" value={clubId} />
      <p className="font-medium text-ink">Leave {clubName}?</p>
      <p className="text-sm text-ink-muted">You&apos;ll need a new invite to come back.</p>
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      <div className="flex flex-wrap gap-2">
        <Button type="submit" variant="danger" disabled={pending}>
          {pending ? "Leaving…" : "Leave the club"}
        </Button>
        <Button type="button" variant="ghost" onClick={() => setOpen(false)}>
          Cancel
        </Button>
      </div>
    </form>
  );
}

export function DeleteClub({ clubId, clubName }: { clubId: string; clubName: string }) {
  const [open, setOpen] = useState(false);
  const [state, action, pending] = useActionState<ClubSettingsState, FormData>(deleteClubAction, {});
  if (!open) {
    return (
      <div className="flex flex-col gap-2">
        <p className="text-sm text-ink-muted">
          As the owner you can&apos;t leave; hand the club to someone else first. Or delete it for everyone.
        </p>
        <Button type="button" variant="ghost" size="sm" className="self-start text-danger" onClick={() => setOpen(true)}>
          Delete {clubName}…
        </Button>
      </div>
    );
  }
  return (
    <form action={action} className="flex flex-col gap-4 rounded-2xl border border-danger/40 bg-danger-soft p-5">
      <input type="hidden" name="clubId" value={clubId} />
      <p className="font-medium text-ink">Delete {clubName} for everyone?</p>
      <p className="text-sm text-ink-muted">
        Its discussion, meetings, votes, polls and invites are erased. Members keep their own books and progress. This can&apos;t be undone.
      </p>
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      <Field label={`Type ${clubName} to confirm`} error={state.fieldErrors?.confirm}>
        {(props) => <Input {...props} name="confirm" autoComplete="off" spellCheck={false} required />}
      </Field>
      <div className="flex flex-wrap gap-2">
        <Button type="submit" variant="danger" disabled={pending}>
          {pending ? "Deleting…" : "Delete the club"}
        </Button>
        <Button type="button" variant="ghost" onClick={() => setOpen(false)}>
          Cancel
        </Button>
      </div>
    </form>
  );
}
