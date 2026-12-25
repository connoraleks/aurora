import { publicLibraryCard } from "@/domain/public-page";
import { getPublicPage } from "@/lib/public-page";
import { renderShareCard } from "@/lib/share-card";

/**
 * GET /card/<name>/picture → image/png: the library card of a reader whose page is public, for
 * the preview a chat shows beside their link. The same drawing as the picture they share, in their theme's colors; 404
 * while the page is closed. Held for ten minutes at most, so switching the page off is felt soon.
 */
export async function GET(_request: Request, { params }: RouteContext<"/card/[username]/picture">) {
  const page = await getPublicPage((await params).username);
  if (!page) return new Response("Not found", { status: 404, headers: { "Cache-Control": "no-store" } });
  try {
    const image = await renderShareCard({ kind: "library_card", data: publicLibraryCard(page), named: true, theme: page.space.theme }, "square", "night", page.bookplate);
    const png = await image.arrayBuffer();
    return new Response(png, { headers: { "Content-Type": "image/png", "Cache-Control": "public, max-age=0, s-maxage=600" } });
  } catch {
    return new Response("The picture couldn't be drawn.", { status: 500, headers: { "Cache-Control": "no-store" } });
  }
}
