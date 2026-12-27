import "server-only";

import { readFile } from "node:fs/promises";
import { join } from "node:path";
import { ImageResponse } from "next/og";
import sharp from "sharp";
import { CARD_LOOKS, CoverTile, cardFonts, loadCover, toArrayBuffer } from "@/lib/card-art";

/**
 * The app card: what a chat shows for a book's link (/books/<id>), the one that goes out with a
 * shared quote. The app's icon and name beside the book's cover, wide as chats draw link cards.
 */

export const APP_CARD_SIZE = { width: 1200, height: 630 } as const;

const icon = readFile(join(process.cwd(), "public/icons/icon-192.png")).then((png) => `data:image/png;base64,${png.toString("base64")}`);

/** The card as a JPEG: a cover's photo makes a PNG too heavy for WhatsApp, which then shows no picture. */
export async function drawAppCard(book: { title: string; coverUrl: string | null }): Promise<ArrayBuffer> {
  const look = CARD_LOOKS.night;
  const [fonts, cover, appIcon] = await Promise.all([cardFonts(), loadCover(book.coverUrl), icon]);
  const image = new ImageResponse(
    (
      <div
        style={{
          width: "100%",
          height: "100%",
          display: "flex",
          alignItems: "center",
          padding: "0 84px",
          backgroundColor: look.base,
          backgroundImage: look.glow,
          color: look.ink,
          fontFamily: "Fraunces",
        }}
      >
        <CoverTile look={look} src={cover} title={book.title} width={312} shadow="0 28px 70px rgba(0,0,0,0.55)" />
        <div style={{ display: "flex", flexDirection: "column", flex: 1, marginLeft: 76 }}>
          <div style={{ display: "flex", alignItems: "center" }}>
            {/* eslint-disable-next-line @next/next/no-img-element -- drawn into a picture, not a page */}
            <img src={appIcon} alt="" width={104} height={104} style={{ borderRadius: 24, border: `1px solid ${look.edge}` }} />
            <div style={{ display: "flex", marginLeft: 26, fontSize: 66, fontWeight: 600, letterSpacing: "-0.02em" }}>Book Worms</div>
          </div>
          <div style={{ display: "flex", marginTop: 34, fontSize: 40, lineHeight: 1.3, color: look.soft }}>Track your books, save lines you love and read with friends.</div>
          <div style={{ display: "flex", marginTop: 42 }}>
            <div style={{ display: "flex", padding: "18px 40px 20px", borderRadius: 999, backgroundColor: look.ink, color: look.base, fontSize: 36, fontWeight: 600 }}>Join Book Worms</div>
          </div>
        </div>
      </div>
    ),
    { ...APP_CARD_SIZE, fonts },
  );
  return toArrayBuffer(await sharp(Buffer.from(await image.arrayBuffer())).jpeg({ quality: 86 }).toBuffer());
}
