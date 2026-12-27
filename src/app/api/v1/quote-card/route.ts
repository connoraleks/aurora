import { NextResponse } from "next/server";
import { z } from "zod";
import { QUOTE_CARD_SHAPES, QUOTE_CARD_THEMES, quoteCardFileName, quoteCardProblem } from "@/domain/quote-card";
import { QUOTE_MAX, cleanQuote } from "@/domain/quotes";
import { formatCount } from "@/domain/words";
import { renderQuoteCard } from "@/lib/quote-card";
import { loadCardBookplate } from "@/lib/share-cards";
import { authenticateRequest } from "@/lib/supabase/request";

const Body = z.object({
  body: z.string().min(1).max(QUOTE_MAX * 2),
  title: z.string().max(500).default(""),
  author: z.string().max(300).nullish(),
  coverUrl: z.string().max(1000).nullish(),
  shape: z.enum(QUOTE_CARD_SHAPES).default("square"),
  theme: z.enum(QUOTE_CARD_THEMES).default("night"),
});

/**
 * POST /api/v1/quote-card { body, title, author?, coverUrl?, shape?, theme? } → image/png
 *
 * Draws a quote as a picture to share: square (1080 x 1080) or tall (1080 x 1920), in the
 * Night or Paper look. Used by the website and the iPhone app, for a saved quote or for a
 * passage just selected in the reader, so it takes the words themselves and stores nothing.
 * The sharer's bookplate, when they made one, is stamped beside the address.
 * 422 with a message when the passage is too long for the shape.
 */
export async function POST(request: Request) {
  const auth = await authenticateRequest(request);
  if (!auth) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const parsed = Body.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return NextResponse.json({ error: "bad request" }, { status: 400 });
  const input = parsed.data;

  const body = cleanQuote(input.body);
  if ([...body].length > QUOTE_MAX) {
    return NextResponse.json({ error: "too_long", message: `Quotes can be ${formatCount(QUOTE_MAX)} characters at most.` }, { status: 422 });
  }
  const problem = quoteCardProblem(body, input.shape);
  if (problem) return NextResponse.json({ error: "too_long", message: problem }, { status: 422 });

  try {
    const image = await renderQuoteCard({
      body,
      title: input.title,
      author: input.author?.trim() || null,
      coverUrl: input.coverUrl ?? null,
      shape: input.shape,
      theme: input.theme,
      plate: await loadCardBookplate(auth.supabase, auth.userId),
    });
    if (!image) return NextResponse.json({ error: "too_long", message: "That's too long for a card." }, { status: 422 });
    // Read it through, so a drawing failure is answered here instead of as a broken picture.
    const png = await image.arrayBuffer();
    return new Response(png, {
      headers: {
        "Content-Type": "image/png",
        "Content-Disposition": `inline; filename="${quoteCardFileName(input.title)}"`,
        "Cache-Control": "private, no-store",
      },
    });
  } catch {
    return NextResponse.json({ error: "failed", message: "The card couldn't be drawn. Try again." }, { status: 500 });
  }
}
