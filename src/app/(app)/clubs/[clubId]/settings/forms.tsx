"use client";

import { cn } from "@/lib/cn";
import { KeepsakeMark, ShelfSample } from "@/components/shelf-look";
import { ShelfStyleTiles, Spines } from "@/components/shelf-style-tiles";
import { ROOM_SHELVES, ROOM_WORDS, clubTheme, toggleRoomKeepsake, type RoomLook } from "@/domain/club-room";
import { KEEPSAKE_INFO, type Keepsake } from "@/domain/shelf-look";
import { useActionState, useState, useTransition, type ReactNode } from "react";
import { ClubEmblem, ClubMotto } from "@/components/club-look";
import { themeClasses, themeStyle } from "@/components/profile-space";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Field, Input, Textarea } from "@/components/ui/field";
import { BOOKPLATE_INKS, DEFAULT_BOOKPLATE, INK_COLORS, INK_LABELS, bookplateProblem } from "@/domain/bookplate";
import { CLUB_COLOR_WORDS, CLUB_MOTTO_MAX, cleanMotto, clubColor, clubLookToStore, type ClubLook } from "@/domain/club-look";
import { MEMBERS_SHARE } from "@/domain/club-showing";
import { SUPERLATIVE_DAYS, SUPERLATIVE_KEYS, SUPERLATIVE_MEMBERS, SUPERLATIVE_TITLES } from "@/domain/club-superlatives";
import { BookplatePicker, InkDab, Pick } from "../../../profile/customize/bookplate-editor";
import { ColorField } from "../../../profile/customize/theme-picker";
import {
  deleteClubAction,
  leaveClubAction,
  saveClubChatAction,
  saveClubDetailsAction,
  saveClubLookAction,
  saveClubRoomAction,
  saveClubSuperlativesAction,
  saveMembersShareAction,
  transferOwnershipAction,
  type ClubSettingsState,
} from "./actions";

/** The color of the club's page: the emblem's, one of the inks, or any other. */
function ClubColorPicker({ look, onChange }: { look: ClubLook; onChange: (color: string | null) => void }) {
  return (
    <fieldset className="flex flex-col gap-3">
      <legend className="pb-3 text-sm font-semibold text-ink">{CLUB_COLOR_WORDS.title}</legend>
      <div className="flex flex-wrap items-center gap-2">
        <Pick selected={look.color == null} label={look.emblem ? CLUB_COLOR_WORDS.match : CLUB_COLOR_WORDS.none} onClick={() => onChange(null)}>
          <span className="flex items-center gap-2 px-1.5 text-sm text-ink">
            {look.emblem && <InkDab color={INK_COLORS[look.emblem.ink]} />}
            {look.emblem ? CLUB_COLOR_WORDS.match : CLUB_COLOR_WORDS.none}
          </span>
        </Pick>
        <div className="grid w-fit grid-cols-4 gap-2 sm:grid-cols-8">
          {BOOKPLATE_INKS.map((ink) => (
            <Pick key={ink} selected={look.color === INK_COLORS[ink]} label={INK_LABELS[ink]} onClick={() => onChange(INK_COLORS[ink])}>
              <InkDab color={INK_COLORS[ink]} />
            </Pick>
          ))}
        </div>
      </div>
      <div className="flex flex-wrap items-center gap-3">
        <span aria-hidden className="text-sm text-ink">{CLUB_COLOR_WORDS.any}</span>
        <ColorField label={CLUB_COLOR_WORDS.any} value={clubColor(look)} start={INK_COLORS[DEFAULT_BOOKPLATE.ink]} onChange={onChange} />
      </div>
      <p className="text-sm text-ink-muted">{CLUB_COLOR_WORDS.hint}</p>
    </fieldset>
  );
}

/**
 * The club's color, emblem and motto. The emblem is made from the same shapes, inks and drawings as
 * a reader's bookplate; the motto prints in the emblem's ink.
 */
export function ClubLookForm({ clubId, clubName, saved }: { clubId: string; clubName: string; saved: ClubLook }) {
  const [look, setLook] = useState<ClubLook>(saved);
  const [state, setState] = useState<ClubSettingsState>({});
  const [pending, start] = useTransition();
  const problem = bookplateProblem(look.emblem);
  const shown: ClubLook = { ...look, motto: cleanMotto(look.motto) };
  const theme = clubTheme(shown);
  const change = (next: ClubLook) => {
    setLook(next);
    setState({});
  };

  function save() {
    start(async () => {
      const stored = clubLookToStore(look);
      setState(await saveClubLookAction(clubId, { ...stored, motto: stored.motto ?? "" }));
    });
  }

  return (
    <div className="flex flex-col gap-5">
      <p className="text-sm text-ink-muted">
        A color, an emblem and a motto for the club. Members see them on the club&apos;s page. The emblem and motto are also on its card, on the page an
        invite link opens and on the club&apos;s share pictures.
      </p>
      {(theme || shown.motto) && (
        <div
          role="group"
          aria-label="How it looks on the club's page"
          className={cn("relative isolate flex flex-wrap items-center gap-3 overflow-hidden rounded-2xl border border-line p-4", theme && themeClasses(theme, "sample"))}
          style={theme ? themeStyle(theme) : undefined}
        >
          {theme && <div aria-hidden className="bg-page-wash absolute inset-0 -z-10" />}
          <ClubEmblem look={shown} clubName={clubName} size={56} />
          <div className="flex min-w-0 flex-col gap-1.5">
            <span className="font-display text-2xl font-semibold tracking-tight text-ink">{clubName}</span>
            <ClubMotto look={shown} />
          </div>
        </div>
      )}
      <ClubColorPicker look={look} onChange={(color) => change({ ...look, color })} />
      <div className="flex flex-col gap-4">
        <h3 className="text-sm font-semibold text-ink">Emblem</h3>
        <BookplatePicker value={look.emblem} name={clubName} onChange={(emblem) => change({ ...look, emblem })} make="Make an emblem" remove="Remove emblem" />
      </div>
      <Field label="Motto" hint={`Optional. One short line, up to ${CLUB_MOTTO_MAX} characters. It prints in the emblem's ink.`}>
        {(props) => (
          <Input {...props} value={look.motto} onChange={(e) => change({ ...look, motto: e.target.value })} maxLength={CLUB_MOTTO_MAX} placeholder="One more chapter" autoComplete="off" />
        )}
      </Field>
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      {state.ok && !pending && <Alert tone="success">{state.ok}</Alert>}
      <div>
        <Button type="button" onClick={save} disabled={pending || problem != null}>
          {pending ? "Saving…" : "Save look"}
        </Button>
      </div>
    </div>
  );
}

/** The shelf this week's book stands on at the top of the club's page, and the keepsake at each end of it. */
export function ClubRoomForm({ clubId, saved, keepsakes }: { clubId: string; saved: RoomLook; keepsakes: Keepsake[] }) {
  const [room, setRoom] = useState<RoomLook>(saved);
  const [state, setState] = useState<ClubSettingsState>({});
  const [pending, start] = useTransition();
  const [left, right] = room.keepsakes;
  const decorate = (next: RoomLook) => {
    setRoom(next);
    setState({});
  };

  return (
    <div className="flex flex-col gap-5">
      <p className="text-sm text-ink-muted">{ROOM_WORDS.decorateIntro}</p>
      <ShelfSample shelf={room.shelf} className="min-h-24 rounded-2xl border border-line px-6 pt-4">
        {left && <KeepsakeMark keepsake={left} className="w-12" />}
        <span className="flex items-end gap-1 px-2">
          <Spines />
        </span>
        {right && <KeepsakeMark keepsake={right} className="w-12" />}
      </ShelfSample>
      <fieldset className="flex flex-col gap-3">
        <legend className="pb-3 text-sm font-semibold text-ink">{ROOM_WORDS.shelf}</legend>
        <ShelfStyleTiles styles={ROOM_SHELVES} value={room.shelf} onPick={(shelf) => decorate({ ...room, shelf })} />
      </fieldset>
      <fieldset className="flex flex-col gap-3">
        <legend className="pb-3 text-sm font-semibold text-ink">{ROOM_WORDS.keepsakes}</legend>
        <div className="grid grid-cols-3 gap-2 sm:grid-cols-5">
          {keepsakes.map((keepsake) => {
            const out = room.keepsakes.includes(keepsake);
            return (
              <button
                key={keepsake}
                type="button"
                aria-pressed={out}
                onClick={() => decorate({ ...room, keepsakes: toggleRoomKeepsake(room.keepsakes, keepsake) })}
                className={cn("flex min-h-11 flex-col items-center gap-1 rounded-xl border px-2 pt-1 pb-2 text-xs transition-colors", out ? "border-ink bg-surface text-ink" : "border-line text-ink-muted hover:border-line-strong")}
              >
                <KeepsakeMark keepsake={keepsake} className="w-12" />
                {KEEPSAKE_INFO[keepsake].name}
              </button>
            );
          })}
        </div>
        <p className="text-xs text-ink-faint">{ROOM_WORDS.keepsakesHint}</p>
      </fieldset>
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      {state.ok && !pending && <Alert tone="success">{state.ok}</Alert>}
      <div>
        <Button type="button" onClick={() => start(async () => setState(await saveClubRoomAction(clubId, room)))} disabled={pending}>
          {pending ? "Saving…" : ROOM_WORDS.save}
        </Button>
      </div>
    </div>
  );
}

/**
 * A club setting that is on or off, under what it does (`children`). It saves as it's flipped and
 * goes back if the save fails.
 */
function SavedSwitch({ label, saved, save, note, children }: { label: string; saved: boolean; save: (on: boolean) => Promise<ClubSettingsState>; note?: ReactNode; children: ReactNode }) {
  const [on, setOn] = useState(saved);
  const [state, setState] = useState<ClubSettingsState>({});
  const [pending, start] = useTransition();

  function flip(next: boolean) {
    setOn(next);
    setState({});
    start(async () => {
      const result = await save(next);
      if (result.error) setOn(!next);
      setState(result);
    });
  }

  return (
    <div className="flex flex-col gap-4">
      <p className="text-sm text-ink-muted">{children}</p>
      <label className="flex min-h-11 items-center gap-3 text-[15px] text-ink">
        <input type="checkbox" role="switch" checked={on} disabled={pending} onChange={(e) => flip(e.target.checked)} className="size-5 shrink-0 accent-accent" />
        <span className="min-w-0">{label}</span>
      </label>
      {note && <p className="text-xs text-ink-faint">{note}</p>}
      <div aria-live="polite">
        {state.error && <Alert tone="danger">{state.error}</Alert>}
        {state.ok && !pending && <Alert tone="success">{state.ok}</Alert>}
      </div>
    </div>
  );
}

/** The switch for the club's superlatives. */
export function ClubSuperlativesSwitch({ clubId, saved, members }: { clubId: string; saved: boolean; members: number }) {
  return (
    <SavedSwitch
      label="Hand out superlatives"
      saved={saved}
      save={(on) => saveClubSuperlativesAction(clubId, on)}
      note={
        <>
          Reading titles only count members who share their reading with the club.
          {members < SUPERLATIVE_MEMBERS ? ` Titles start once the club has ${SUPERLATIVE_MEMBERS} members.` : ""}
        </>
      }
    >
      A few friendly titles for the club&apos;s last {SUPERLATIVE_DAYS} days, on the club&apos;s page for members: {SUPERLATIVE_KEYS.map((key) => SUPERLATIVE_TITLES[key]).join(", ")}.
      Only firsts are named, two members can share a title, and there is never one for reading or talking least.
    </SavedSwitch>
  );
}

/** The club's chat, on for every club until an admin switches it off. */
export function ClubChatSwitch({ clubId, saved }: { clubId: string; saved: boolean }) {
  return (
    <SavedSwitch label="Club chat" saved={saved} save={(on) => saveClubChatAction(clubId, on)}>
      One chat for everyone in the club. A message about a book stays covered until each member gets there. Switched off, nobody can read or write in it, and what
      was said comes back when you switch it on.
    </SavedSwitch>
  );
}

/** Who may share the club's vote and Up next: admins, until one lets every member. */
export function MembersShareSwitch({ clubId, saved }: { clubId: string; saved: boolean }) {
  return (
    <SavedSwitch label={MEMBERS_SHARE.label} saved={saved} save={(on) => saveMembersShareAction(clubId, on)}>
      {MEMBERS_SHARE.body}
    </SavedSwitch>
  );
}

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
        <Button type="button" variant="ghost" edge="start" size="sm" className="self-start text-danger" onClick={() => setOpen(true)}>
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
        <Button type="button" variant="ghost" edge="start" size="sm" className="self-start text-danger" onClick={() => setOpen(true)}>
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
