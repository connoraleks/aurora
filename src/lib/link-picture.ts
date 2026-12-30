import { renderShareCard, type ShareCardInput } from "./share-card";

const NOT_KEPT = { "Cache-Control": "no-store" };

/**
 * The picture a chat shows beside a link that works without an account: the same drawing as the
 * one shared by hand, square, at Night. Null when there's nothing behind the link. Held for ten
 * minutes at most, so what was taken down is soon gone here too.
 */
export async function linkPicture(input: ShareCardInput | null): Promise<Response> {
  if (!input) return new Response("Not found", { status: 404, headers: NOT_KEPT });
  try {
    const image = await renderShareCard(input, "square", "night");
    return new Response(await image.arrayBuffer(), { headers: { "Content-Type": "image/png", "Cache-Control": "public, max-age=0, s-maxage=600" } });
  } catch {
    return new Response("The picture couldn't be drawn.", { status: 500, headers: NOT_KEPT });
  }
}
