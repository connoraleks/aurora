"use client";

import { useActionState, useId, useState } from "react";
import { AskFirst } from "@/components/ui/ask-first";
import { Button } from "@/components/ui/button";
import { Card, CardBody } from "@/components/ui/card";
import { ErrorText } from "@/components/ui/error-text";
import { MoreMenu, MoreMenuItem } from "@/components/ui/more-menu";
import { BOOK_LENDING_COPY, borrowerText, formatName, MAX_COPIES, myCopiesText, theirCopyText } from "@/domain/book-lending";
import type { ClubFile } from "@/domain/book-lending-answers";
import { lendingAction, stopSharingAction, type LendingOp, type LendingState } from "./actions";

/**
 * "Borrow it", on a book of the club's library: each member's copies, with a button to borrow one or
 * return it. Your own says who has yours, and how many you share. The same as BorrowCard on iPhone,
 * which also opens them: the website has no reader.
 */
export function BorrowCard({
  clubId,
  viewerId,
  isAdmin,
  files,
  owners,
  timeZone,
}: {
  clubId: string;
  viewerId: string;
  isAdmin: boolean;
  files: readonly ClubFile[];
  /** Members' names, by id. */
  owners: Record<string, string>;
  timeZone: string;
}) {
  const allMine = files.every((f) => f.owner_id === viewerId);
  return (
    <Card>
      <CardBody className="flex flex-col gap-2">
        <h3 className="font-display text-lg font-semibold">{allMine ? "Shared with the club" : "Borrow it"}</h3>
        <ul className="flex flex-col divide-y divide-line">
          {files.map((file) => (
            <li key={file.id} className="flex flex-col gap-3 py-3">
              <Copy file={file} clubId={clubId} isMine={file.owner_id === viewerId} isAdmin={isAdmin} owner={owners[file.owner_id] ?? "A member"} timeZone={timeZone} />
            </li>
          ))}
        </ul>
        <p className="text-sm text-ink-muted">
          {BOOK_LENDING_COPY.note}
          {!allMine && ` ${BOOK_LENDING_COPY.openIt}`}
        </p>
      </CardBody>
    </Card>
  );
}

function Copy({ file, clubId, isMine, isAdmin, owner, timeZone }: { file: ClubFile; clubId: string; isMine: boolean; isAdmin: boolean; owner: string; timeZone: string }) {
  const [stopping, setStopping] = useState(false);
  const name = formatName(file.format);
  return (
    <>
      <div className="flex flex-wrap items-center gap-x-3 gap-y-2">
        <div className="flex min-w-0 flex-1 basis-40 flex-col">
          <span className="font-medium text-ink">{name}</span>
          <span className="text-sm text-ink-muted">{isMine ? `Yours · ${myCopiesText(file, timeZone)}` : `From ${owner} · ${theirCopyText(file, timeZone)}`}</span>
        </div>
        <div className="flex items-center gap-2">
          {!isMine && !file.my_loan && file.free > 0 && (
            <Do op="borrow" id={file.id} clubId={clubId} bookId={file.book.id} label="Borrow" about={`the ${name.toLowerCase()} from ${owner}`} variant="primary" />
          )}
          {!isMine && file.my_loan?.open && <Do op="return" id={file.my_loan.id} clubId={clubId} bookId={file.book.id} label="Return" about={`the ${name.toLowerCase()} to ${owner}`} />}
          {(isMine || isAdmin) && (
            <MoreMenu label={isMine ? `More for your ${name.toLowerCase()}` : `More for ${owner}'s copy`}>
              <MoreMenuItem danger onSelect={() => setStopping(true)}>
                {isMine ? "Stop sharing" : "Stop sharing it here"}
              </MoreMenuItem>
            </MoreMenu>
          )}
        </div>
      </div>
      {stopping && (
        <AskFirst
          question="Stop sharing this with the club?"
          detail={BOOK_LENDING_COPY.stopDetail}
          confirmLabel="Stop sharing"
          danger
          action={stopSharingAction}
          fields={{ clubId, file: file.id, bookId: file.book.id }}
          onCancel={() => setStopping(false)}
        />
      )}
      {isMine && <Copies file={file} clubId={clubId} />}
      {isMine && !!file.loans?.length && (
        <ul className="flex flex-col gap-2">
          {file.loans.map((b) => (
            <li key={b.id} className="flex flex-wrap items-center gap-x-3 gap-y-1">
              <span className="min-w-0 flex-1 basis-40 text-sm text-ink">
                {b.name} <span className="text-ink-muted">· {borrowerText(b, timeZone)}</span>
              </span>
              {!b.recalled && <Do op="ask_back" id={b.id} clubId={clubId} bookId={file.book.id} label="Ask for it back" about={`from ${b.name}`} />}
            </li>
          ))}
        </ul>
      )}
    </>
  );
}

/** A button that does one thing with a copy, and says below itself when it couldn't. */
function Do({ op, id, clubId, bookId, label, about, variant = "secondary" }: { op: LendingOp; id: string; clubId: string; bookId: string; label: string; about: string; variant?: "primary" | "secondary" }) {
  const [state, act] = useActionState<LendingState, FormData>(lendingAction, {});
  return (
    <form action={act} className="flex flex-col items-end gap-1">
      <input type="hidden" name="op" value={op} />
      <input type="hidden" name="id" value={id} />
      <input type="hidden" name="clubId" value={clubId} />
      <input type="hidden" name="bookId" value={bookId} />
      <Button type="submit" size="sm" variant={variant} aria-label={`${label} ${about}`}>
        {label}
      </Button>
      {state.error && <ErrorText>{state.error}</ErrorText>}
    </form>
  );
}

/** How many copies you own, saved as you pick. */
function Copies({ file, clubId }: { file: ClubFile; clubId: string }) {
  const id = useId();
  const [state, act, pending] = useActionState<LendingState, FormData>(lendingAction, {});
  return (
    <form action={act} className="flex flex-wrap items-center justify-between gap-2">
      <input type="hidden" name="op" value="copies" />
      <input type="hidden" name="id" value={file.id} />
      <input type="hidden" name="clubId" value={clubId} />
      <input type="hidden" name="bookId" value={file.book.id} />
      <label htmlFor={id} className="text-sm text-ink">
        Copies you own
      </label>
      <select
        id={id}
        name="copies"
        // The database's answer, once it's back.
        key={file.copies}
        defaultValue={String(file.copies)}
        disabled={pending}
        onChange={(e) => e.currentTarget.form?.requestSubmit()}
        className="h-9 w-20 rounded-xl border border-field-edge bg-surface-sunken px-3 text-[15px] text-ink"
      >
        {Array.from({ length: MAX_COPIES }, (_, i) => (
          <option key={i} value={i + 1}>
            {i + 1}
          </option>
        ))}
      </select>
      {state.error && <ErrorText className="basis-full">{state.error}</ErrorText>}
    </form>
  );
}
