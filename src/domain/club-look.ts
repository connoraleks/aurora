import {
  DEFAULT_BOOKPLATE,
  INK_COLORS,
  MOTIF_LABELS,
  bookplateToStore,
  initialsFromName,
  parseBookplate,
  type Bookplate,
  type BookplateInk,
} from "./bookplate";
import { normalizeHex } from "./profile-space";
import { possessive } from "./words";

/**
 * A club's look: a color, an emblem and a motto. The color is the club's page and its club card's
 * (clubTheme in club-room.ts); until one is picked it matches the emblem. The emblem is a
 * bookplate (the same frames, inks, drawings and initials a reader picks from), so nothing is
 * uploaded; the motto is one short line, printed on the plate's paper in the emblem's ink,
 * whatever the club's color is. Stored on clubs.color, clubs.emblem and clubs.motto (the database
 * checks them); the owner and admins set them. The emblem and motto show on the club's page, its
 * card on the Clubs list, the page an invite link opens and the club's share pictures. The iPhone
 * app mirrors this file (ios/Aurora/Domain/ClubLook.swift).
 */

export const CLUB_MOTTO_MAX = 60;

export interface ClubLook {
  emblem: Bookplate | null;
  /** "" for none. */
  motto: string;
  /** "#rrggbb", or null to match the emblem's ink. */
  color: string | null;
}

export const NO_CLUB_LOOK: ClubLook = { emblem: null, motto: "", color: null };

/** Club settings' words for the color, the same on the iPhone (club-look.test.ts checks). */
export const CLUB_COLOR_WORDS = {
  title: "Club color",
  match: "Match the emblem",
  /** The same choice while the club has no emblem to match. */
  none: "No color",
  any: "Any color",
  hint: "The club's page and its club card are in this color. The emblem and motto keep their own ink.",
} as const;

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
export function parseClubLook(raw: { emblem?: unknown; motto?: unknown; color?: unknown } | null | undefined): ClubLook {
  if (!raw) return NO_CLUB_LOOK;
  return { emblem: parseBookplate(raw.emblem), motto: typeof raw.motto === "string" ? cleanMotto(raw.motto) : "", color: normalizeHex(raw.color) };
}

/** What to save: nulls for the parts the club doesn't have. */
export function clubLookToStore(look: ClubLook): { emblem: ReturnType<typeof bookplateToStore>; motto: string | null; color: string | null } {
  return { emblem: bookplateToStore(look.emblem), motto: cleanMotto(look.motto) || null, color: normalizeHex(look.color) };
}

/** Whether there is an emblem or a motto to show. */
export function hasClubLook(look: ClubLook | null | undefined): look is ClubLook {
  return !!look && (look.emblem != null || look.motto !== "");
}

/** The ink the emblem and motto print in. */
export function clubInk(look: ClubLook): BookplateInk {
  return look.emblem?.ink ?? CLUB_MOTTO_INK;
}

/** The club's color: the one it picked, else its emblem's ink. Null for a club with neither. */
export function clubColor(look: ClubLook): string | null {
  return look.color ?? (look.emblem ? INK_COLORS[look.emblem.ink] : null);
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
