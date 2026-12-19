import { parseStoredCoverFile } from "@/domain/stored-covers";
import { serveCatalogCover } from "@/lib/stored-covers";

/**
 * GET /covers/ol/<id>-<S|M|L>.jpg — an Open Library cover, served from our own copy
 * (src/lib/stored-covers.ts). Public like the covers themselves: no sign-in, so <img> tags,
 * share previews and the iPhone app's image loader can all use it.
 */
export async function GET(_request: Request, ctx: RouteContext<"/covers/ol/[file]">) {
  const { file } = await ctx.params;
  const cover = parseStoredCoverFile(file);
  if (!cover) return new Response("not found", { status: 404 });
  return serveCatalogCover(cover.id, cover.size);
}
