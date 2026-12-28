"use client";

import { useActionState, useId, useState, useTransition } from "react";
import { askToBorrowAction, loanAction, setLendingAction, undoNotNowAction, type LoanState } from "@/app/(app)/friends/lending/actions";
import { AskFirst } from "@/components/ui/ask-first";
import { Button } from "@/components/ui/button";
import { ErrorText } from "@/components/ui/error-text";
import { Field, Input, Textarea } from "@/components/ui/field";
import { SwitchKnob } from "@/components/ui/menu-icons";
import { showNote } from "@/components/ui/note";
import { save } from "@/components/ui/save-form";
import { LENDING_COPY, LEND_NOTE_MAX, LOAN_MESSAGE_MAX, REMIND_CHOICES } from "@/domain/lending";

function Problem({ text }: { text?: string }) {
  if (!text) return null;
  return <ErrorText className="basis-full">{text}</ErrorText>;
}

export type LoanOp = "lend" | "not_now" | "return" | "more_time" | "cancel" | "ready";

/** The buttons under a loan or a request. What the database refuses is said below them. */
export function LoanButtons({
  loan,
  bookId,
  buttons,
  label,
  inline = false,
}: {
  loan: string;
  bookId: string;
  buttons: { op: LoanOp; label: string; variant?: "primary" | "secondary" | "ghost" }[];
  /** What they're about, for a screen reader in a list of several. */
  label?: string;
  /** In a row with other buttons: these wrap with them. */
  inline?: boolean;
}) {
  const [state, act, pending] = useActionState<LoanState, FormData>(async (prev, form) => {
    const next = await loanAction(prev, form);
    // The request leaves the page with this form, so the note says it.
    if (!next.error && form.get("op") === "not_now") {
      showNote({ text: LENDING_COPY.saidNotNow, act: { label: "Undo", run: () => save(() => undoNotNowAction(loan, bookId)) } });
    }
    return next;
  }, {});
  return (
    <form action={act} className={inline ? "contents" : "flex flex-wrap items-center gap-2"}>
      <input type="hidden" name="loan" value={loan} />
      <input type="hidden" name="bookId" value={bookId} />
      {buttons.map((b) => (
        <Button key={b.op} type="submit" name="op" value={b.op} size="sm" variant={b.variant ?? "secondary"} disabled={pending} aria-label={label ? `${b.label}: ${label}` : undefined}>
          {b.label}
        </Button>
      ))}
      <Problem text={state.error} />
    </form>
  );
}

/** "Ask for it back", with room for a word to go with it. */
export function AskForItBack({ loan, bookId, name }: { loan: string; bookId: string; name: string }) {
  const [open, setOpen] = useState(false);
  const [state, act, pending] = useActionState<LoanState, FormData>(loanAction, {});
  if (!open)
    return (
      <Button size="sm" variant="secondary" onClick={() => setOpen(true)}>
        Ask for it back
      </Button>
    );
  return (
    <form action={act} className="flex basis-full animate-settle-in flex-col gap-3 rounded-xl border border-line bg-surface-sunken p-4">
      <input type="hidden" name="loan" value={loan} />
      <input type="hidden" name="bookId" value={bookId} />
      <input type="hidden" name="op" value="ask_back" />
      <Field label={`A word for ${name}`} hint={`Optional. ${name} gets one friendly message, and the book is yours until you lend it again.`}>
        {(props) => <Input {...props} name="note" maxLength={LOAN_MESSAGE_MAX} autoFocus placeholder="No rush, finish it first" />}
      </Field>
      <div className="flex flex-wrap items-center gap-2">
        <Button type="submit" size="sm" disabled={pending}>
          Send
        </Button>
        <Button size="sm" variant="ghost" onClick={() => setOpen(false)}>
          Cancel
        </Button>
      </div>
      <Problem text={state.error} />
    </form>
  );
}

/** Whether friends can borrow this copy, when whoever has it is reminded, and a note for them. Saves as you change it. */
export function LendForm({ copy, bookId, on, days, note, waiting }: { copy: string; bookId: string; on: boolean; days: number | null; note: string; waiting: number }) {
  const [value, setValue] = useState({ on, days, note });
  const [problem, setProblem] = useState<string>();
  const [asking, setAsking] = useState(false);
  const [pending, start] = useTransition();
  const labelId = useId();

  function save(next: typeof value) {
    const before = value;
    setValue(next);
    setProblem(undefined);
    start(async () => {
      const form = new FormData();
      form.set("copy", copy);
      form.set("bookId", bookId);
      form.set("on", String(next.on));
      form.set("days", next.days == null ? "" : String(next.days));
      form.set("note", next.note);
      const { error } = await setLendingAction(form);
      if (!error) return;
      setProblem(error);
      setValue(before);
    });
  }

  return (
    <div className="flex flex-col gap-4">
      <button
        type="button"
        role="switch"
        aria-checked={value.on}
        disabled={pending}
        onClick={() => (value.on && waiting > 0 ? setAsking(true) : save({ ...value, on: !value.on }))}
        className="flex min-h-11 items-center justify-between gap-3 text-left"
      >
        <span className="flex flex-col">
          <span className="text-sm font-medium text-ink">Friends can borrow it</span>
          <span className="text-xs text-ink-muted">They see it on the lending shelf and can ask</span>
        </span>
        <SwitchKnob on={value.on} />
      </button>
      {asking && (
        <AskFirst
          question="Take it off the lending shelf?"
          detail={waiting === 1 ? "One friend is waiting for it, and their request goes away." : `${waiting} friends are waiting for it, and their requests go away.`}
          confirmLabel="Take it off"
          action={() => {
            setAsking(false);
            save({ ...value, on: false });
          }}
          fields={{}}
          onCancel={() => setAsking(false)}
        />
      )}
      {value.on && (
        <>
          <div className="flex flex-col gap-2 border-t border-line pt-4">
            <p id={labelId} className="text-sm font-medium text-ink">
              Remind them after
            </p>
            <div role="group" aria-labelledby={labelId} className="flex flex-wrap gap-2">
              {REMIND_CHOICES.map((c) => (
                <Button
                  key={c.label}
                  size="sm"
                  variant={value.days === c.days ? "primary" : "secondary"}
                  aria-pressed={value.days === c.days}
                  disabled={pending}
                  onClick={() => value.days !== c.days && save({ ...value, days: c.days })}
                >
                  {c.label}
                </Button>
              ))}
            </div>
          </div>
          <NoteForm key={value.note} note={value.note} pending={pending} onSave={(next) => save({ ...value, note: next })} />
        </>
      )}
      <Problem text={problem} />
    </div>
  );
}

function NoteForm({ note, pending, onSave }: { note: string; pending: boolean; onSave: (note: string) => void }) {
  const [draft, setDraft] = useState(note);
  return (
    <form
      onSubmit={(e) => {
        e.preventDefault();
        onSave(draft.trim());
      }}
      className="flex flex-col gap-2 border-t border-line pt-4"
    >
      <Field label="Note for whoever has it">
        {(props) => <Input {...props} value={draft} maxLength={LEND_NOTE_MAX} onChange={(e) => setDraft(e.target.value)} placeholder="Signed, please keep the jacket on" />}
      </Field>
      {draft.trim() !== note && (
        <div>
          <Button type="submit" size="sm" disabled={pending}>
            Save note
          </Button>
        </div>
      )}
    </form>
  );
}

/** Ask for a friend's copy, or join its waitlist, with a message if you like. */
export function BorrowForm({ copy, bookId, owner, waitlist }: { copy: string; bookId: string; owner: string; waitlist: boolean }) {
  const [state, act, pending] = useActionState<LoanState, FormData>(askToBorrowAction, {});
  return (
    <form action={act} onReset={(e) => e.preventDefault()} className="flex flex-col gap-3">
      <input type="hidden" name="copy" value={copy} />
      <input type="hidden" name="bookId" value={bookId} />
      <Field label="Add a message" hint={waitlist ? `${owner} sees this. You can leave the waitlist at any time.` : `${owner} sees this, and says yes when they're ready to hand it over.`}>
        {(props) => <Textarea {...props} name="message" rows={2} maxLength={LOAN_MESSAGE_MAX} className="min-h-16" placeholder="No rush, any time after the holidays" />}
      </Field>
      <Button type="submit" disabled={pending}>
        {waitlist ? "Join the waitlist" : "Ask to borrow"}
      </Button>
      <Problem text={state.error} />
    </form>
  );
}
