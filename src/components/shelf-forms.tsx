"use client";

import { useActionState, useEffect, useRef } from "react";
import { createShelfAction, renameShelfAction, type ShelfFormState } from "@/app/(app)/shelf/actions";
import { Button } from "@/components/ui/button";
import { ErrorText } from "@/components/ui/error-text";
import { Input, Textarea } from "@/components/ui/field";

/**
 * "New shelf" as a small disclosure. On a book page pass entryId and bookId and the book goes
 * straight onto the new shelf.
 */
export function NewShelfForm({ entryId, bookId }: { entryId?: string; bookId?: string }) {
  const [state, action, pending] = useActionState<ShelfFormState, FormData>(createShelfAction, {});
  const form = useRef<HTMLFormElement>(null);
  useEffect(() => {
    if (state.ok) form.current?.reset();
  }, [state]);
  return (
    <details className="group shrink-0">
      <summary className="flex h-9 cursor-pointer list-none items-center rounded-xl px-3 text-sm font-medium text-ink hover:bg-surface-sunken">
        + New shelf
      </summary>
      <form ref={form} action={action} className="mt-2 flex w-64 max-w-full flex-col gap-2">
        {entryId && <input type="hidden" name="entryId" value={entryId} />}
        {bookId && <input type="hidden" name="bookId" value={bookId} />}
        <Input name="name" placeholder="Favorites, Cozy fantasy…" maxLength={60} required aria-label="Shelf name" className="h-10" />
        {state.error && <ErrorText>{state.error}</ErrorText>}
        {state.ok && <p className="text-sm text-success">{state.ok}</p>}
        <Button type="submit" size="sm" disabled={pending}>
          {pending ? "Making…" : "Make shelf"}
        </Button>
      </form>
    </details>
  );
}

/**
 * A new shelf's name, in a ShelfDialog: from the Library's shelf menu, a book's menu (with
 * entryId and bookId the book goes straight onto it) or the bar for picked books.
 */
export function MakeShelfForm({
  entryId,
  bookId,
  onSaved,
  onCancel,
}: {
  entryId?: string;
  bookId?: string;
  onSaved: (made: ShelfFormState) => void;
  onCancel: () => void;
}) {
  const [state, action, pending] = useActionState<ShelfFormState, FormData>(async (previous, data) => {
    const next = await createShelfAction(previous, data);
    if (next.ok) onSaved(next);
    return next;
  }, {});
  return (
    <form action={action} className="flex flex-col gap-2">
      {entryId && <input type="hidden" name="entryId" value={entryId} />}
      {bookId && <input type="hidden" name="bookId" value={bookId} />}
      <Input name="name" placeholder="Favorites, Cozy fantasy…" maxLength={60} required aria-label="Shelf name" data-autofocus className="h-10" />
      {state.error && <ErrorText>{state.error}</ErrorText>}
      <div className="mt-2 flex justify-end gap-2">
        <Button type="button" size="sm" variant="ghost" onClick={onCancel}>
          Cancel
        </Button>
        <Button type="submit" size="sm" disabled={pending}>
          {pending ? "Making…" : "Make shelf"}
        </Button>
      </div>
    </form>
  );
}

/** Your shelf's name and description, in the dialog the Library's shelf menu opens. */
export function RenameShelfForm({
  shelfId,
  name,
  description,
  onSaved,
  onCancel,
}: {
  shelfId: string;
  name: string;
  description: string | null;
  onSaved: () => void;
  onCancel: () => void;
}) {
  const [state, action, pending] = useActionState<ShelfFormState, FormData>(async (previous, data) => {
    const next = await renameShelfAction(previous, data);
    if (next.ok) onSaved();
    return next;
  }, {});
  return (
    <form action={action} className="flex flex-col gap-2">
      <input type="hidden" name="shelfId" value={shelfId} />
      <label className="flex flex-col gap-1 text-sm font-medium">
        Name
        <Input name="name" defaultValue={name} maxLength={60} required data-autofocus className="h-10" />
      </label>
      <label className="flex flex-col gap-1 text-sm font-medium">
        Description <span className="font-normal text-ink-faint">(optional, friends see it)</span>
        <Textarea name="description" defaultValue={description ?? ""} maxLength={300} className="min-h-16" />
      </label>
      {state.error && <ErrorText>{state.error}</ErrorText>}
      <div className="mt-2 flex justify-end gap-2">
        <Button type="button" size="sm" variant="ghost" onClick={onCancel}>
          Cancel
        </Button>
        <Button type="submit" size="sm" disabled={pending}>
          {pending ? "Saving…" : "Save"}
        </Button>
      </div>
    </form>
  );
}
