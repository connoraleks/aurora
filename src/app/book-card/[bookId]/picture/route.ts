import { drawAppCard } from "@/lib/app-card";
import { getLinkedBook } from "@/lib/book-link";

/**
 * GET /book-card/<book id>/picture → image/jpeg: the app card a chat shows for a book's link.
 * Only the catalog's cover and the app, the same for everyone, so it is kept for a day.
 */
export async function GET(_request: Request, { params }: RouteContext<"/book-card/[bookId]/picture">) {
  try {
    const book = await getLinkedBook((await params).bookId);
    if (!book) return new Response("Not found", { status: 404, headers: { "Cache-Control": "no-store" } });
    return new Response(await drawAppCard(book), { headers: { "Content-Type": "image/jpeg", "Cache-Control": "public, max-age=0, s-maxage=86400" } });
  } catch {
    return new Response("The picture couldn't be drawn.", { status: 500, headers: { "Cache-Control": "no-store" } });
  }
}
