"use client";

import { useState, type FormEvent } from "react";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Field, Input } from "@/components/ui/field";
import { HARDCOVER_KEYS_URL } from "@/domain/hardcover";
import { importHardcoverAction } from "./actions";

/** Paste a Hardcover API key once to bring in your shelves, ratings, finish dates and series. */
export function HardcoverImport() {
  const [pending, setPending] = useState(false);
  const [status, setStatus] = useState<{ tone: "success" | "danger"; text: string } | null>(null);

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const form = event.currentTarget;
    const token = String(new FormData(form).get("hardcover-key") ?? "");
    setPending(true);
    setStatus(null);
    const result = await importHardcoverAction(token).catch(() => ({ ok: false as const, error: "Couldn't reach Book Worms. Try again." }));
    setPending(false);
    form.reset();
    if (!result.ok) return setStatus({ tone: "danger", text: result.error });
    const extra = [result.skipped && `${result.skipped} skipped`, result.failed && `${result.failed} couldn't be added`].filter(Boolean).join(", ");
    setStatus({
      tone: "success",
      text: `Brought in ${result.added} book${result.added === 1 ? "" : "s"}${result.username ? ` from @${result.username}` : ""}${extra ? ` (${extra})` : ""}. Books already on your shelf kept their status and progress.`,
    });
  }

  return (
    <form onSubmit={submit} className="flex flex-col gap-4">
      <p className="text-sm text-ink-muted">
        Bring in your shelves, ratings, finish dates and series from{" "}
        <a href="https://hardcover.app" className="underline hover:text-ink" target="_blank" rel="noreferrer">
          Hardcover
        </a>
        . On Goodreads or StoryGraph? Import your export into Hardcover first, then bring it here.
      </p>
      {status && <Alert tone={status.tone}>{status.text}</Alert>}
      <Field
        label="Hardcover API key"
        hint={
          <>
            Make one at{" "}
            <a href={HARDCOVER_KEYS_URL} className="underline hover:text-ink" target="_blank" rel="noreferrer">
              hardcover.app/account/api
            </a>
            . It&apos;s used once for this import and never saved.
          </>
        }
      >
        {(props) => <Input {...props} name="hardcover-key" type="password" autoComplete="off" spellCheck={false} required />}
      </Field>
      <div>
        <Button type="submit" disabled={pending}>
          {pending ? "Importing… (big libraries take a minute)" : "Import from Hardcover"}
        </Button>
      </div>
    </form>
  );
}
