/** The words around the club card, a picture of the club to share (what is on it: clubCard in club-room.ts). */

import { possessive } from "./words";

export const CLUB_CARD = {
  note: "The picture has the club's name, what it has read, and books you have in common. It names nobody.",
  invitePrompt: "Want someone to join?",
  inviteButton: "Invite people",
} as const;

export function clubCardAlt(clubName: string): string {
  return `${possessive(clubName)} club card, on a picture to share`;
}
