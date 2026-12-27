"use client";

import { useActionState, useId, useState } from "react";
import { AskFirst } from "@/components/ui/ask-first";
import { Button } from "@/components/ui/button";
import { Card, CardBody } from "@/components/ui/card";
import { ErrorText } from "@/components/ui/error-text";
import { MoreMenu, MoreMenuItem } from "@/components/ui/more-menu";
import {
  BOOK_LENDING_COPY,
  copiesText,
  daysText,
  formatName,
  MAX_COPIES,
  myRequestText,
  OFFLINE_DAYS,
  otherReaders,
  readerText,
  requestText,
  yesMeans,
} from "@/domain/book-lending";
import type { ClubFile, OfflineRequest } from "@/domain/book-lending-answers";
import { lendingAction, stopSharingAction, type LendingOp, type LendingState } from "./actions";

/**
 * "Borrow it", on a book of the club's library: each member's copies and who has them open, and
 * asking to take one offline. On your own: how many you share, and your answer when somebody asks.
 * The same as BorrowCard on iPhone, which also opens them: the website has no reader.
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
        {!allMine && <p className="text-sm text-ink">{BOOK_LENDING_COPY.openIt}</p>}
        <ul className="flex flex-col divide-y divide-line">
          {files.map((file) => (
            <li key={file.id} className="flex flex-col gap-3 py-3">
              <Copy file={file} clubId={clubId} viewerId={viewerId} isAdmin={isAdmin} owner={owners[file.owner_id] ?? "A member"} timeZone={timeZone} />
            </li>
          ))}
        </ul>
        <p className="text-sm text-ink-muted">{allMine ? BOOK_LENDING_COPY.myNote : BOOK_LENDING_COPY.note}</p>
      </CardBody>
    </Card>
  );
}

function Copy({ file, clubId, viewerId, isAdmin, owner, timeZone }: { file: ClubFile; clubId: string; viewerId: string; isAdmin: boolean; owner: string; timeZone: string }) {
  const [stopping, setStopping] = useState(false);
  const isMine = file.owner_id === viewerId;
  const name = formatName(file.format);
  const status = copiesText(file, viewerId, timeZone);
  // The line under the name says it already when there is one copy.
  const readers = otherReaders(file, viewerId).filter((r) => readerText(r, viewerId, timeZone) !== status || (isMine && r.offline_until));
  return (
    <>
      <div className="flex flex-wrap items-center gap-x-3 gap-y-2">
        <div className="flex min-w-0 flex-1 basis-40 flex-col">
          <span className="font-medium text-ink">{name}</span>
          <span className="text-sm text-ink-muted">
            {isMine ? "Yours" : `From ${owner}`} · {status}
          </span>
        </div>
        {(isMine || isAdmin) && (
          <MoreMenu label={isMine ? `More for your ${name.toLowerCase()}` : `More for ${owner}'s copy`}>
            <MoreMenuItem danger onSelect={() => setStopping(true)}>
              {isMine ? "Stop sharing" : "Stop sharing it here"}
            </MoreMenuItem>
          </MoreMenu>
        )}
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
      {readers.length > 0 && (
        <ul className="flex flex-col gap-2">
          {readers.map((r, i) => (
            <li key={r.user_id ?? i} className="flex flex-wrap items-center gap-x-3 gap-y-1">
              <span className="min-w-0 flex-1 basis-40 text-sm text-ink">{readerText(r, viewerId, timeZone)}</span>
              {isMine && r.user_id && r.offline_until && !r.wanted && (
                <Do op="ask_back" id={file.id} clubId={clubId} fields={{ reader: r.user_id }} label="Ask for it back" about={`from ${r.name}`} />
              )}
            </li>
          ))}
        </ul>
      )}
      {file.requests?.map((q) => <Question key={q.id} question={q} copies={file.copies} clubId={clubId} />)}
      {isMine ? <Copies file={file} clubId={clubId} /> : <Offline file={file} clubId={clubId} owner={owner} />}
    </>
  );
}

/** "Leo asks to borrow this for 3 days", with your answer. A no isn't announced. */
function Question({ question: { id, name, days }, copies, clubId }: { question: OfflineRequest; copies: number; clubId: string }) {
  return (
    <div className="flex flex-col gap-2 rounded-2xl bg-surface-sunken p-3">
      <p className="text-sm font-medium text-ink">{requestText(name, days)}</p>
      <p className="text-sm text-ink-muted">{yesMeans(copies, name)}</p>
      <div className="flex flex-wrap gap-2">
        <Do op="yes" id={id} clubId={clubId} label={`Yes, ${daysText(days)}`} about={`for ${name}`} variant="primary" />
        <Do op="no" id={id} clubId={clubId} label="Not this time" about={`for ${name}`} />
      </div>
    </div>
  );
}

/** Asking its owner to let you save it for some days, and where that stands. */
function Offline({ file, clubId, owner }: { file: ClubFile; clubId: string; owner: string }) {
  const id = useId();
  const [state, act, pending] = useActionState<LendingState, FormData>(lendingAction, {});
  if (file.my_request)
    return (
      <div className="flex flex-wrap items-center gap-x-3 gap-y-2">
        <p className="min-w-0 flex-1 basis-40 text-sm text-ink">{myRequestText(file.my_request, owner)}</p>
        {file.my_request.status !== "declined" && <Do op="cancel" id={file.id} clubId={clubId} label="Never mind" about="about taking it offline" />}
      </div>
    );
  return (
    <form action={act} className="flex flex-wrap items-center gap-2">
      <input type="hidden" name="op" value="ask" />
      <input type="hidden" name="id" value={file.id} />
      <input type="hidden" name="clubId" value={clubId} />
      <label htmlFor={id} className="min-w-0 flex-1 basis-40 text-sm text-ink">
        {BOOK_LENDING_COPY.offlineNote}
      </label>
      <select id={id} name="days" defaultValue="3" className="h-9 rounded-xl border border-field-edge bg-surface-sunken px-3 text-[15px] text-ink">
        {OFFLINE_DAYS.map((n) => (
          <option key={n} value={n}>
            {daysText(n)}
          </option>
        ))}
      </select>
      <Button type="submit" size="sm" variant="secondary" disabled={pending} aria-label={`Ask ${owner} to take it offline`}>
        Ask
      </Button>
      {state.error && <ErrorText className="basis-full">{state.error}</ErrorText>}
    </form>
  );
}

/** A button that does one thing with a copy, and says below itself when it couldn't. */
function Do({ op, id, clubId, fields = {}, label, about, variant = "secondary" }: { op: LendingOp; id: string; clubId: string; fields?: Record<string, string>; label: string; about: string; variant?: "primary" | "secondary" }) {
  const [state, act] = useActionState<LendingState, FormData>(lendingAction, {});
  return (
    <form action={act} className="flex flex-col items-start gap-1">
      {Object.entries({ op, id, clubId, ...fields }).map(([name, value]) => (
        <input key={name} type="hidden" name={name} value={value} />
      ))}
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
