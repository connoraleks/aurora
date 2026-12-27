import {
  DEFAULT_BOOKPLATE,
  MOTIF_LABELS,
  bookplateToStore,
  initialsFromName,
  parseBookplate,
  type Bookplate,
  type BookplateInk,
} from "./bookplate";
import { possessive } from "./words";

/**
 * A club's look: an emblem and a motto. The emblem is a bookplate (the same frames, inks,
 * drawings and initials a reader picks from), so nothing is uploaded; the motto is one short
 * line, printed on the plate's paper in the emblem's ink, which is the club's color. Stored
 * on clubs.emblem and clubs.motto (the database checks both); the owner and admins set them.
 * They show on the club's page, its card on the Clubs list, the page an invite link opens and
 * the club's share pictures. The iPhone app mirrors this file (ios/Aurora/Domain/ClubLook.swift).
 */

export const CLUB_MOTTO_MAX = 60;

export interface ClubLook {
  emblem: Bookplate | null;
  /** "" for none. */
  motto: string;
}

export const NO_CLUB_LOOK: ClubLook = { emblem: null, motto: "" };

/** The ink a motto prints in when the club has no emblem to take it from. */
export const CLUB_MOTTO_INK: BookplateInk = "charcoal";

/**
 * A motto as it's stored: one line (line breaks and runs of spaces become one space), trimmed,
 * at most 60 characters, counted the way the database counts them.
 */
export function cleanMotto(text: string): string {
  const line = text.replace(/\s+/g, " ").trim();
  return Array.from(line).slice(0, CLUB_MOTTO_MAX).join("").trimEnd();
}

/** A club's stored look, with anything this app can't draw left out. */
export function parseClubLook(raw: { emblem?: unknown; motto?: unknown } | null | undefined): ClubLook {
  if (!raw) return NO_CLUB_LOOK;
  return { emblem: parseBookplate(raw.emblem), motto: typeof raw.motto === "string" ? cleanMotto(raw.motto) : "" };
}

/** What to save: nulls for the parts the club doesn't have. */
export function clubLookToStore(look: ClubLook): { emblem: ReturnType<typeof bookplateToStore>; motto: string | null } {
  return { emblem: bookplateToStore(look.emblem), motto: cleanMotto(look.motto) || null };
}

export function hasClubLook(look: ClubLook | null | undefined): look is ClubLook {
  return !!look && (look.emblem != null || look.motto !== "");
}

/** The club's color: its emblem's ink. */
export function clubInk(look: ClubLook): BookplateInk {
  return look.emblem?.ink ?? CLUB_MOTTO_INK;
}

/** A new emblem to start from: the open book in a round frame, with the club's initials. */
export function sampleEmblem(clubName: string): Bookplate {
  return { ...DEFAULT_BOOKPLATE, initials: initialsFromName(clubName) };
}

/** What a screen reader says for a club's emblem: "Tuesday Readers' emblem: bookworm, initials T R". */
export function emblemLabel(emblem: Bookplate, clubName?: string): string {
  const parts = [emblem.motif ? MOTIF_LABELS[emblem.motif].toLowerCase() : null, emblem.initials ? `initials ${emblem.initials.split("").join(" ")}` : null].filter(Boolean);
  const whose = clubName ? `${possessive(clubName)} emblem` : "Club emblem";
  return `${whose}: ${parts.join(", ")}`;
}
