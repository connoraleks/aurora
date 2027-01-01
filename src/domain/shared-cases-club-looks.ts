import { clubLookToStore, sampleEmblem, type ClubLook } from "./club-look";
import { memberBadge, roomKeepsakeChoices, roomLookToStore, toggleRoomKeepsake, type RoomLook } from "./club-room";
import { parseClubSuperlatives, SUPERLATIVE_KEYS, superlativeReason, SUPERLATIVE_TITLES, superlativesNote } from "./club-superlatives";
import { ask, type SharedCases } from "./shared-cases-ask";
import { KEEPSAKES, type Keepsake } from "./shelf-look";

/** What a club hands out to its members, and how those who run it dress it. */

const title = (key: string, amount: unknown, ...holders: unknown[]) => ({ key, amount, holders });
const answer = (titles: unknown, over: object = {}) => ({ enabled: true, can_edit: false, members: 4, titles, ...over });

const ANSWERS: unknown[] = [
  null,
  "no",
  {},
  answer([], { enabled: false, can_edit: true }),
  answer([], { members: 2 }),
  answer([]),
  ...[1, 12, 12345].flatMap((amount) => [answer(SUPERLATIVE_KEYS.map((key) => title(key, amount, "ana"))), answer(SUPERLATIVE_KEYS.map((key) => title(key, amount, "ana", "leo")))]),
  // In another order, twice, of a newer version, for nothing and for nobody.
  answer([title("tastemaker", 2, "leo"), title("talker", 3, "ana"), title("talker", 9, "leo"), title("night_owl", 4, "ana"), title("regular", 0, "ana"), title("finisher", 2), title("page_turner", 300.7, "ana", "leo", "mei")]),
  answer([title("talker", "7", "ana", 3), title("finisher", "lots", "ana"), null, "talker"], { members: "3" }),
  answer("none", { members: -1 }),
];

const TITLED = answer([title("regular", 2, "ana", "me"), title("tastemaker", 2, "me")]);
const PLATE = { frame: "round", ink: "oxblood", motif: "book", initials: "TC" } as const;
const look = (over: object = {}) => ({ emblem: null, motto: "", color: null, ...over }) as ClubLook;

export const CLUB_LOOKS_CASES: Record<string, SharedCases> = {
  "club-superlatives": ask("src/domain/club-superlatives.ts", ANSWERS, (stored) => {
    const state = parseClubSuperlatives(stored);
    return { on: state.enabled, members: state.members, titles: state.titles.map((t) => ({ name: SUPERLATIVE_TITLES[t.key], amount: t.amount, holders: t.holders, reason: superlativeReason(t) })), note: superlativesNote(state) };
  }),
  "club-member-badge": ask(
    "src/domain/club-room.ts",
    (["owner", "admin", "member"] as const).flatMap((role) => ["me", "ana", null].flatMap((founder) => [null, TITLED, { ...TITLED, enabled: false }].map((titles) => ({ role, founder, titles })))),
    ({ role, founder, titles }) => memberBadge({ user_id: "me", role }, founder, parseClubSuperlatives(titles)),
  ),
  "room-keepsake-choices": ask(
    "src/domain/club-room.ts",
    [
      { earned: [], out: [] },
      { earned: ["cat", "bookends"], out: ["candle", "plant"] },
      { earned: [], out: ["tome", "cat"] },
      { earned: [...KEEPSAKES], out: [] },
    ] as { earned: Keepsake[]; out: Keepsake[] }[],
    ({ earned, out }) => roomKeepsakeChoices(earned, out) as string[],
  ),
  "room-keepsake-tap": ask(
    "src/domain/club-room.ts",
    [
      { out: [], tap: "cat" },
      { out: ["cat"], tap: "mug" },
      { out: ["cat", "mug"], tap: "plant" },
      { out: ["cat", "mug"], tap: "cat" },
      { out: ["cat", "mug"], tap: "mug" },
    ] as { out: Keepsake[]; tap: Keepsake }[],
    ({ out, tap }) => toggleRoomKeepsake(out, tap) as string[],
  ),
  "room-stored": ask(
    "src/domain/club-room.ts",
    [
      { shelf: "glass", keepsakes: [] },
      { shelf: "walnut", keepsakes: ["cat", "mug"] },
    ] as RoomLook[],
    (room) => roomLookToStore(room) as { room_shelf: string; room_keepsakes: string[] },
  ),
  "club-look-stored": ask(
    "src/domain/club-look.ts",
    [
      look(),
      look({ emblem: PLATE, motto: "One more chapter", color: "#33415c" }),
      look({ emblem: { frame: "seal", ink: "forest", motif: null, initials: "é b" }, color: "#AABBCC" }),
      look({ emblem: { frame: "seal", ink: "forest", motif: null, initials: "" }, motto: "  Two\nlines   and gaps  " }),
      look({ motto: "x".repeat(61) }),
      look({ motto: "📚".repeat(61) }),
      look({ motto: `${"x".repeat(59)} y` }),
      look({ motto: "   " }),
    ],
    (asked) => clubLookToStore(asked) as unknown as { emblem: object | null; motto: string | null; color: string | null },
  ),
  "club-emblem-sample": ask("src/domain/club-look.ts", ["Tuesday Readers", "The Night Owls", "Émile", "百", "", "3 Body Club"], (club) => sampleEmblem(club) as unknown as { frame: string; ink: string; motif: string; initials: string }),
};
