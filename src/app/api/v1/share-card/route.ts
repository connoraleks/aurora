import { NextResponse } from "next/server";
import { z } from "zod";
import { isValidTimeZone } from "@/domain/meetings";
import { WRAP_STATS, isWrapMonth, pickWrapStats, wrapMonthTitle } from "@/domain/month-wrap";
import { QUOTE_CARD_SHAPES, QUOTE_CARD_THEMES } from "@/domain/quote-card";
import { SHARE_CARD_EMPTY, SHARE_CARD_PRIVATE } from "@/domain/share-card";
import { shareCardFileName } from "@/domain/share-card-files";
import { loadPrivateBookIds } from "@/lib/private-books";
import {
  loadBookmarkCard,
  loadCardBookplate,
  loadCardTheme,
  loadCheckoutCard,
  loadClubCard,
  loadClubFinishCard,
  loadClubPickCard,
  loadClubShowingCard,
  loadFinishedCard,
  loadLibraryCard,
  loadMonthCard,
  loadPickVoteCard,
  loadPortraitCard,
  loadReadingMatchCard,
  loadStackCard,
  loadStreakCard,
  loadTopShelfCard,
  loadYearCard,
  loadYearColorCard,
} from "@/lib/share-cards";
import { renderShareCard, type ShareCardInput } from "@/lib/share-card";
import { authenticateRequest } from "@/lib/supabase/request";

const Look = {
  shape: z.enum(QUOTE_CARD_SHAPES).default("square"),
  theme: z.enum(QUOTE_CARD_THEMES).default("night"),
};
const Body = z.discriminatedUnion("kind", [
  z.object({ kind: z.literal("finished"), bookId: z.uuid(), ...Look }),
  z.object({ kind: z.literal("streak"), tz: z.string().max(64).default("UTC"), ...Look }),
  z.object({ kind: z.literal("club_pick"), clubBookId: z.uuid(), ...Look }),
  z.object({ kind: z.literal("club_finish"), clubBookId: z.uuid(), ...Look }),
  z.object({ kind: z.literal("club_showing"), clubId: z.uuid(), ...Look }),
  z.object({ kind: z.literal("club_card"), clubId: z.uuid(), tz: z.string().max(64).default("UTC"), ...Look }),
  z.object({ kind: z.literal("year"), year: z.number().int().min(1900).max(2200), ...Look }),
  z.object({
    kind: z.literal("month"),
    month: z.string().refine(isWrapMonth),
    tz: z.string().max(64).default("UTC"),
    show: z.array(z.enum(WRAP_STATS)).max(WRAP_STATS.length).default([]),
    covers: z.boolean().default(true),
    ...Look,
  }),
  z.object({ kind: z.literal("portrait"), tz: z.string().max(64).default("UTC"), ...Look }),
  z.object({ kind: z.literal("library_card"), tz: z.string().max(64).default("UTC"), named: z.boolean().default(true), ...Look }),
  z.object({ kind: z.literal("checkout_card"), tz: z.string().max(64).default("UTC"), named: z.boolean().default(true), ...Look }),
  z.object({ kind: z.literal("bookmark"), tz: z.string().max(64).default("UTC"), ...Look }),
  z.object({ kind: z.literal("stack"), ...Look }),
  z.object({ kind: z.literal("top_shelf"), tz: z.string().max(64).default("UTC"), ...Look }),
  z.object({ kind: z.literal("year_color"), year: z.number().int().min(1900).max(2200), tz: z.string().max(64).default("UTC"), ...Look }),
  z.object({ kind: z.literal("reading_match"), friendId: z.uuid(), named: z.boolean().default(false), ...Look }),
  z.object({ kind: z.literal("pick_vote"), ...Look }),
]);

/**
 * POST /api/v1/share-card → image/png
 *   { kind: "finished", bookId }      a book you've finished
 *   { kind: "streak", tz }            your current reading streak (days start in `tz`)
 *   { kind: "club_pick", clubBookId } a club's current or next book (members only, by RLS)
 *   { kind: "club_finish", clubBookId }
 *                                     a book the club finished, with each rating you can see as a dot and
 *                                     nobody named (members only, by RLS)
 *   { kind: "club_showing", clubId }  the books a club is voting on or suggesting, or has up next: its
 *                                     name, emblem and the books, with no votes and nobody named (for
 *                                     whoever may share it: src/domain/club-showing.ts)
 *   { kind: "club_card", clubId, tz } the club: its emblem, name and motto, what it has read and books its
 *                                     members have in common, in the club's color, with nobody named
 *                                     (members only)
 *   { kind: "year", year }            the books you finished that year, imports included
 *   { kind: "month", month, tz, show, covers }
 *                                     the monthly wrap for "YYYY-MM": `show` picks up to four of its
 *                                     numbers (books, pages, hours, days, streak, best_day, top_rated;
 *                                     none means the first few it has), `covers` adds the month's covers
 *   { kind: "portrait", tz }          your reader portrait, as your profile shows it
 *   { kind: "library_card", tz, named }
 *                                     your library card: bookplate, Top 8, your portrait's headline and,
 *                                     unless `named` is false, your name, handle and page address
 *   { kind: "checkout_card", tz, named }
 *                                     the back of the library card: your latest finishes, stamped in with
 *                                     their dates and your stars
 *   { kind: "bookmark", tz }          what you read today, on a bookmark cut out of its background (one
 *                                     shape, whatever `shape` says)
 *   { kind: "stack" }                 your latest finishes as a stack of spines, measured in inches
 *   { kind: "top_shelf", tz }         your best-rated books on a bookcase
 *   { kind: "year_color", year, tz }  a square for every day of a year, in the color of the book read
 *   { kind: "reading_match", friendId, named }
 *                                     how well your ratings match a friend's (friends only, from ratings you
 *                                     can see); first names only when `named` is true
 *   { kind: "pick_vote" }             your latest "help me pick" vote: the books and its address, or the
 *                                     count once it's over
 * plus shape ("square" | "tall") and theme ("night" | "paper"). Both sides of the library card also
 * take the colors of the theme on the reader's page (src/domain/card-theme.ts).
 *
 * A reading moment drawn as a picture to share, for the website and the iPhone app. The
 * numbers come from the reader's own data, read under RLS; nothing is stored. The reader's
 * bookplate, when they made one, is stamped beside the address on their own moments. 422 with a
 * message when there's nothing to draw (a book not finished, no streak, an empty year or month, a
 * portrait before three books, a bookmark before today's reading is logged, a top shelf before
 * three ratings, a match before three books both have rated).
 */
export async function POST(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const parsed = Body.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return NextResponse.json({ error: "bad request" }, { status: 400 });
  const input = parsed.data;
  if ("tz" in input && !isValidTimeZone(input.tz)) return NextResponse.json({ error: "invalid_time_zone" }, { status: 400 });

  let card: ShareCardInput | null = null;
  let fileName = "";
  // Your bookplate stamps your own moments. A club's pick or finish is the club's picture, so it carries
  // the club's emblem instead, when the club has one. A reading match is two readers' picture: neither's plate.
  const plate = input.kind === "club_pick" || input.kind === "club_finish" || input.kind === "club_showing" || input.kind === "club_card" || input.kind === "reading_match" ? Promise.resolve(null) : loadCardBookplate(auth.supabase, auth.userId);
  try {
    if (input.kind === "finished") {
      if ((await loadPrivateBookIds(auth.supabase, auth.userId)).has(input.bookId)) {
        return NextResponse.json({ error: "private", message: SHARE_CARD_PRIVATE }, { status: 422 });
      }
      const data = await loadFinishedCard(auth.supabase, auth.userId, input.bookId);
      card = data && { kind: "finished", data };
      fileName = shareCardFileName("finished", data?.title);
    } else if (input.kind === "streak") {
      const data = await loadStreakCard(auth.supabase, auth.userId, input.tz);
      card = data && { kind: "streak", data };
      fileName = shareCardFileName("streak");
    } else if (input.kind === "club_pick") {
      const data = await loadClubPickCard(auth.supabase, input.clubBookId);
      card = data && { kind: "club_pick", data };
      fileName = shareCardFileName("club_pick", data?.clubName);
    } else if (input.kind === "club_finish") {
      const data = await loadClubFinishCard(auth.supabase, auth.userId, input.clubBookId);
      card = data && { kind: "club_finish", data };
      fileName = shareCardFileName("club_finish", data?.clubName);
    } else if (input.kind === "club_showing") {
      const data = await loadClubShowingCard(auth.supabase, input.clubId);
      card = data && { kind: "club_showing", data };
      fileName = shareCardFileName("club_showing", data?.clubName);
    } else if (input.kind === "club_card") {
      const data = await loadClubCard(auth.supabase, input.clubId, input.tz);
      card = data && { kind: "club_card", data };
      fileName = shareCardFileName("club_card", data?.clubName);
    } else if (input.kind === "month") {
      const data = await loadMonthCard(auth.supabase, auth.userId, input.month, input.tz);
      card = data && { kind: "month", data, show: pickWrapStats(data, input.show), covers: input.covers };
      fileName = shareCardFileName("month", wrapMonthTitle(input.month));
    } else if (input.kind === "portrait") {
      const data = await loadPortraitCard(auth.supabase, auth.userId, input.tz);
      card = data && { kind: "portrait", data };
      fileName = shareCardFileName("portrait");
    } else if (input.kind === "library_card") {
      const [data, theme] = await Promise.all([loadLibraryCard(auth.supabase, auth.userId, input.tz), loadCardTheme(auth.supabase, auth.userId)]);
      card = data && { kind: "library_card", data, named: input.named, theme };
      fileName = shareCardFileName("library_card");
    } else if (input.kind === "checkout_card") {
      const [data, theme] = await Promise.all([loadCheckoutCard(auth.supabase, auth.userId, input.tz), loadCardTheme(auth.supabase, auth.userId)]);
      card = data && { kind: "checkout_card", data, named: input.named, theme };
      fileName = shareCardFileName("checkout_card");
    } else if (input.kind === "bookmark") {
      const data = await loadBookmarkCard(auth.supabase, auth.userId, input.tz);
      card = data && { kind: "bookmark", data };
      fileName = shareCardFileName("bookmark");
    } else if (input.kind === "stack") {
      const data = await loadStackCard(auth.supabase, auth.userId);
      card = data && { kind: "stack", data };
      fileName = shareCardFileName("stack");
    } else if (input.kind === "top_shelf") {
      const data = await loadTopShelfCard(auth.supabase, auth.userId, input.tz);
      card = data && { kind: "top_shelf", data };
      fileName = shareCardFileName("top_shelf");
    } else if (input.kind === "year_color") {
      const data = await loadYearColorCard(auth.supabase, auth.userId, input.year, input.tz);
      card = data && { kind: "year_color", data };
      fileName = shareCardFileName("year_color", input.year);
    } else if (input.kind === "reading_match") {
      const data = await loadReadingMatchCard(auth.supabase, auth.userId, input.friendId);
      card = data && { kind: "reading_match", data, named: input.named };
      fileName = shareCardFileName("reading_match");
    } else if (input.kind === "pick_vote") {
      const data = await loadPickVoteCard(auth.supabase);
      card = data && { kind: "pick_vote", data };
      fileName = shareCardFileName("pick_vote");
    } else {
      const data = await loadYearCard(auth.supabase, auth.userId, input.year);
      card = data && { kind: "year", data };
      fileName = shareCardFileName("year", input.year);
    }
  } catch {
    return NextResponse.json({ error: "failed", message: "The picture couldn't be made. Try again." }, { status: 500 });
  }
  if (!card) return NextResponse.json({ error: "empty", message: SHARE_CARD_EMPTY[input.kind] }, { status: 422 });

  try {
    const stamp = card.kind === "club_pick" || card.kind === "club_finish" ? (card.data.look?.emblem ?? null) : await plate;
    const image = await renderShareCard(card, input.shape, input.theme, stamp);
    // Read it through, so a drawing failure is answered here instead of as a broken picture.
    const png = await image.arrayBuffer();
    return new Response(png, {
      headers: {
        "Content-Type": "image/png",
        "Content-Disposition": `inline; filename="${fileName}"`,
        "Cache-Control": "private, no-store",
      },
    });
  } catch {
    return NextResponse.json({ error: "failed", message: "The picture couldn't be drawn. Try again." }, { status: 500 });
  }
}
