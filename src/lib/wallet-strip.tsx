import "server-only";

import { ImageResponse } from "next/og";
import sharp from "sharp";
import type { StackCardData } from "@/domain/reading-pictures";
import { WALLET_SPINES, WALLET_STRIP } from "@/domain/wallet-card";

/**
 * The picture across the library card in Apple Wallet: the reader's latest finishes standing on
 * a shelf, spines out, each as thick as the book and in its cover's colors. Too small for
 * titles. A picture, not a page: its colors are fixed here, but for the wall, which is the
 * reader's own shelf back on a card in their colors.
 */

const [width, height] = [WALLET_STRIP.width * 3, WALLET_STRIP.height * 3];
const BOARD = 36;
const PER_INCH = 78;

export async function renderWalletStrip(stack: StackCardData | null, wall?: string): Promise<[string, Uint8Array][]> {
  const room = width - 90;
  let used = 0;
  const books = (stack?.books ?? []).slice(0, WALLET_SPINES).flatMap((book) => {
    const thickness = Math.round(Math.max(34, book.inches * PER_INCH));
    used += thickness + 3;
    return used <= room ? [{ ...book, thickness, tall: Math.round((height - BOARD - 40) * book.length) }] : [];
  });
  const image = new ImageResponse(
    (
      <div style={{ display: "flex", flexDirection: "column", width, height, backgroundImage: wall ? `linear-gradient(180deg, ${wall}, ${wall})` : "linear-gradient(180deg, #f3e4c8, #e6d0a8)" }}>
        <div style={{ display: "flex", height: height - BOARD, alignItems: "flex-end", justifyContent: "center" }}>
          {books.map((book, i) => (
            <div
              key={i}
              style={{
                display: "flex",
                position: "relative",
                width: book.thickness,
                height: book.tall,
                marginRight: 3,
                borderTopLeftRadius: 5,
                borderTopRightRadius: 5,
                backgroundColor: book.palette.base,
                backgroundImage: "linear-gradient(90deg, rgba(0,0,0,0.3), rgba(255,255,255,0.2) 24%, rgba(255,255,255,0.02) 55%, rgba(0,0,0,0.34))",
              }}
            >
              <div style={{ position: "absolute", left: 0, top: 34, width: book.thickness, height: 9, backgroundColor: book.palette.accent, opacity: 0.9 }} />
              <div style={{ position: "absolute", left: 0, top: book.tall - 52, width: book.thickness, height: 6, backgroundColor: book.palette.accent, opacity: 0.7 }} />
            </div>
          ))}
        </div>
        <div style={{ width, height: BOARD, backgroundImage: "linear-gradient(180deg, #d9a066, #d9a066 26%, #a86c39 26%, #8a5528)" }} />
      </div>
    ),
    { width, height },
  );
  const large = Buffer.from(await image.arrayBuffer());
  const half = await sharp(large).resize(WALLET_STRIP.width * 2, WALLET_STRIP.height * 2).png().toBuffer();
  return [
    ["strip@3x.png", large],
    ["strip@2x.png", half],
  ];
}
