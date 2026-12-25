/**
 * The library card in Apple Wallet: the reader's name, their latest finishes as spines on a
 * shelf, how many books they've finished, and a code that opens their page when someone scans
 * it. This says what is on it; src/lib/wallet-pass.ts draws, signs and packs it. Its words on
 * the iPhone are in ios/Aurora/Domain/WalletCard.swift.
 *
 * It is a store card, the kind of pass with a picture across it. It is a copy, made the moment
 * it is added: nothing on it changes later, so it says when it was made, and it leaves off what
 * goes out of date in a day (what they're reading, their streak). Adding it again replaces it.
 */

import type { WalletTheme } from "./card-theme";
import type { LibraryCardData } from "./share-card";
import { formatCount } from "./stats";

export interface WalletCardOptions {
  /** "pass.com.…", from the signing certificate. */
  passType: string;
  teamId: string;
  /** Says which card this is, so adding it again replaces it: the reader's id. */
  serial: string;
  /** The reader's page. */
  pageUrl: string;
  /** The reader's day, "2026-12-24". */
  madeOn: string;
  /** The reader's own colors; without them the card is the app's red. */
  colors?: WalletTheme | null;
}

/** The strip across a store card, in points. */
export const WALLET_STRIP = { width: 375, height: 144 } as const;
/** Spines on it. */
export const WALLET_SPINES = 16;

export const WALLET_COLORS = { card: "#6b2a22", ink: "#ffffff", label: "#e7c79a" } as const;

/** Wallet wants colors as "rgb(107, 42, 34)". */
function rgb(hex: string): string {
  return `rgb(${[1, 3, 5].map((at) => parseInt(hex.slice(at, at + 2), 16)).join(", ")})`;
}

const longDay = (date: string) => new Date(`${date}T00:00:00Z`).toLocaleDateString("en-US", { month: "long", day: "numeric", year: "numeric", timeZone: "UTC" });

/** The card's pass.json. */
export function walletPass(d: LibraryCardData, { passType, teamId, serial, pageUrl, madeOn, colors }: WalletCardOptions) {
  const { card, ink, label } = colors ?? WALLET_COLORS;
  const address = pageUrl.replace(/^https?:\/\//, "");
  return {
    formatVersion: 1,
    passTypeIdentifier: passType,
    teamIdentifier: teamId,
    serialNumber: serial,
    organizationName: "Book Worms",
    description: `${d.name}'s library card`,
    logoText: "Library card",
    backgroundColor: rgb(card),
    foregroundColor: rgb(ink),
    labelColor: rgb(label),
    storeCard: {
      headerFields: [{ key: "books", label: "BOOKS READ", value: formatCount(d.books) }],
      secondaryFields: [
        { key: "reader", label: "READER", value: d.name },
        { key: "since", label: "SINCE", value: String(d.since), textAlignment: "PKTextAlignmentRight" },
      ],
      auxiliaryFields: d.headline ? [{ key: "portrait", label: "READS LIKE", value: d.headline }] : [],
      backFields: [
        { key: "page", label: "Your page", value: pageUrl, attributedValue: `<a href="${pageUrl}">${address}</a>` },
        { key: "made", label: "Made on", value: `${longDay(madeOn)}. To bring it up to date, open your library card in Book Worms and add it again.` },
        { key: "scan", label: "The code", value: "Opens your page. Someone without an account sees it only while \"Let anyone open my page\" is on." },
      ],
    },
    barcodes: [{ format: "PKBarcodeFormatQR", message: pageUrl, messageEncoding: "iso-8859-1", altText: address }],
  };
}

export const WALLET_CARD = {
  /** Under the button. */
  note: "Adds a copy of your card to Apple Wallet: your name, your books read, your latest finishes as spines, and a code friends can scan to open your page. Private books stay off. Add it again to bring it up to date.",
  failed: "Your card couldn't be made. Try again.",
} as const;
