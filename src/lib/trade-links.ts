import "server-only";

import { collectsLabel } from "@/domain/comics";
import { gcdOriginName } from "@/domain/gcd";
import { GcdError, gcdIssueForIsbn, gcdReprintOrigins, gcdSignedIn } from "@/lib/gcd";
import { metronIdsForGcdIssues } from "@/lib/metron";
import { createAdminClient } from "@/lib/supabase/admin";

/**
 * Linking trades from the Books tab to the single issues they collect (PR 305 did it only for
 * trades added from comic search). The book's ISBN is looked up at the Grand Comics Database,
 * which lists the issues a trade reprints; Metron then gives those issues' ids, the ids comic
 * search saves, so "Collects World War Hulk #1–5" and "You've read all 5 of these as single
 * issues" work the same for both kinds of trade.
 *
 * Two ways in: the book page asks after it has loaded (linkTradeIfDue), and an hourly job
 * works through trades already on people's shelves (catchUpTradeLinks). The database decides
 * which books are due (comics with an ISBN, never asked, or nothing found 90+ days ago).
 */

interface DueBook {
  id: string;
  isbn13: string;
}

export type TradeLinkResult = "linked" | "not_found" | "no_issues";

/** Looks one book up and saves the answer. Throws when a database couldn't be reached (try later). */
async function linkTrade(admin: NonNullable<ReturnType<typeof createAdminClient>>, book: DueBook): Promise<TradeLinkResult> {
  const save = async (gcdId: string | null, metronIds: string[] | null, label: string | null) => {
    const { error } = await admin.rpc("set_trade_collects", {
      p_book: book.id,
      p_gcd_id: gcdId,
      p_metron_ids: metronIds,
      p_label: label,
    });
    if (error) throw new Error(`set_trade_collects failed: ${error.message}`);
  };

  const gcdId = await gcdIssueForIsbn(book.isbn13);
  if (!gcdId) {
    await save(null, null, null);
    return "not_found";
  }
  const origins = await gcdReprintOrigins(gcdId);
  if (origins.length === 0) {
    await save(gcdId, null, null);
    return "no_issues";
  }
  const label = collectsLabel(origins.map(gcdOriginName));
  const metronIds = await metronIdsForGcdIssues(origins);
  await save(gcdId, metronIds, label);
  return "linked";
}

/** For the book page, after it has loaded: links this book if it's a trade nobody asked about yet. */
export async function linkTradeIfDue(bookId: string): Promise<void> {
  const admin = createAdminClient();
  if (!admin) return;
  const { data, error } = await admin.rpc("trade_link_due", { p_book: bookId });
  // Before the migration is live there is no such function: nothing to do.
  const book = !error && Array.isArray(data) ? (data[0] as DueBook | undefined) : undefined;
  if (!book?.isbn13) return;
  try {
    await linkTrade(admin, book);
  } catch (e) {
    console.warn("Trade links: lookup failed", e instanceof Error ? e.message : e);
  }
}

export interface TradeLinkCatchUp {
  configured: boolean;
  checked: number;
  linked: number;
  failed: number;
}

/**
 * The hourly job: works through shelved trades one at a time until `budgetMs` runs out,
 * nothing is left, or a database keeps failing (the next run picks up where this one stopped).
 */
export async function catchUpTradeLinks({ budgetMs = 45_000 } = {}): Promise<TradeLinkCatchUp> {
  const admin = createAdminClient();
  const report: TradeLinkCatchUp = { configured: !!admin, checked: 0, linked: 0, failed: 0 };
  if (!admin) return report;

  // Without an account the database allows 30 requests an hour, and a book it doesn't have
  // costs three: leave room for readers opening trades' pages.
  const { data, error } = await admin.rpc("trade_link_batch", { p_limit: gcdSignedIn() ? 20 : 5 });
  if (error) {
    console.error("trade_link_batch failed", error.message);
    return report;
  }
  const started = Date.now();
  let failuresInARow = 0;
  for (const book of (data ?? []) as DueBook[]) {
    if (Date.now() - started >= budgetMs || failuresInARow >= 3) break;
    try {
      const result = await linkTrade(admin, book);
      report.checked += 1;
      if (result === "linked") report.linked += 1;
      failuresInARow = 0;
    } catch (e) {
      report.failed += 1;
      failuresInARow += 1;
      console.warn("Trade links: lookup failed", e instanceof Error ? e.message : e);
      // Asked to slow down: stop for this hour.
      if (e instanceof GcdError && e.kind === "rate_limited") break;
    }
  }
  return report;
}
