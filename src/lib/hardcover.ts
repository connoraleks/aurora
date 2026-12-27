import "server-only";

import { HARDCOVER_API } from "@/domain/hardcover";
import { catalogUserAgent } from "@/lib/open-library";

// Hardcover's GraphQL API, called server-side with Book Worms' own key only (their rules:
// keys never reach a browser, and apps don't ask readers for theirs). Readers bring their
// libraries with Hardcover's CSV export instead: src/domain/imports.ts.

export class HardcoverError extends Error {}

/** `timeoutMs`: when to stop asking. A reader waiting on the answer gets a short one. */
export async function call<T>(token: string, query: string, variables: Record<string, unknown> = {}, { timeoutMs = 30_000 } = {}): Promise<T> {
  const key = token.trim().replace(/^bearer\s+/i, "");
  const signal = AbortSignal.timeout(timeoutMs);
  let response: Response;
  try {
    response = await fetch(HARDCOVER_API, {
      method: "POST",
      headers: { "content-type": "application/json", authorization: `Bearer ${key}`, "user-agent": catalogUserAgent() },
      body: JSON.stringify({ query, variables }),
      cache: "no-store",
      signal,
    });
  } catch {
    if (signal.aborted) throw new HardcoverError(`Hardcover took longer than ${timeoutMs / 1000} s.`);
    throw new HardcoverError("Couldn't reach Hardcover. Try again in a minute.");
  }
  if (response.status === 401 || response.status === 403) {
    throw new HardcoverError("Hardcover didn't accept the key.");
  }
  if (response.status === 429) throw new HardcoverError("Hardcover is busy (rate limit). Try again in a minute.");
  if (!response.ok) throw new HardcoverError(`Hardcover answered ${response.status}. Try again later.`);
  const body = (await response.json()) as { data?: T; errors?: { message: string }[] };
  if (body.errors?.length || !body.data) {
    const message = body.errors?.[0]?.message ?? "no data";
    if (/jwt|auth|permission|scope/i.test(message)) {
      throw new HardcoverError("Hardcover didn't accept the key.");
    }
    throw new HardcoverError(`Hardcover answered with an error (${message.slice(0, 120)}).`);
  }
  return body.data;
}
