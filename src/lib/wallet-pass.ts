import "server-only";

import { createHash, X509Certificate } from "node:crypto";
import { readFile } from "node:fs/promises";
import { join } from "node:path";
import type { LibraryCardData } from "@/domain/share-card";
import type { StackCardData } from "@/domain/reading-pictures";
import { walletPass, type WalletCardOptions } from "@/domain/wallet-card";
import { writeZip } from "@/domain/zip";
import { signDetached } from "@/lib/pkcs7";
import { renderWalletStrip } from "@/lib/wallet-strip";

/**
 * Makes the library card for Apple Wallet: pass.json (src/domain/wallet-card.ts), its pictures,
 * a list of their checksums, and Apple's signature over that list, zipped into a .pkpass.
 *
 * Needs a Pass Type ID certificate from the Apple Developer account (docs/wallet-card.md):
 *   WALLET_PASS_CERTIFICATES  the certificate, then Apple's WWDR G4 one that issued it (PEM)
 *   WALLET_PASS_KEY           its private key (PEM)
 * Without them the card isn't offered.
 */

// Vercel keeps newlines, but a pasted one-liner with literal \n is common too.
const pem = (name: string) => process.env[name]?.trim().replaceAll("\\n", "\n") || null;

export const walletPassConfigured = () => pem("WALLET_PASS_CERTIFICATES") != null && pem("WALLET_PASS_KEY") != null;

interface Signer {
  certificate: X509Certificate;
  chain: X509Certificate[];
  key: string;
  passType: string;
  teamId: string;
}

/** Whose card it is comes from the certificate itself, so the two can't disagree. */
export function walletSigner(certificates: string, key: string): Signer {
  const [certificate, ...chain] = (certificates.match(/-----BEGIN CERTIFICATE-----[\s\S]+?-----END CERTIFICATE-----/g) ?? []).map((c) => new X509Certificate(c));
  const subject = new Map((certificate?.subject ?? "").split("\n").map((line): [string, string] => [line.slice(0, line.indexOf("=")), line.slice(line.indexOf("=") + 1)]));
  const [passType, teamId] = [subject.get("UID"), subject.get("OU")];
  if (!passType || !teamId || !chain.length) throw new Error("WALLET_PASS_CERTIFICATES needs a Pass Type ID certificate, then the one that issued it");
  return { certificate, chain, key, passType, teamId };
}

const PICTURES = {
  "icon.png": () => readFile(join(process.cwd(), "src/assets/wallet/icon.png")),
  "icon@2x.png": () => readFile(join(process.cwd(), "src/assets/wallet/icon@2x.png")),
  "icon@3x.png": () => readFile(join(process.cwd(), "src/assets/wallet/icon@3x.png")),
  "logo.png": () => readFile(join(process.cwd(), "src/assets/wallet/logo.png")),
  "logo@2x.png": () => readFile(join(process.cwd(), "src/assets/wallet/logo@2x.png")),
  "logo@3x.png": () => readFile(join(process.cwd(), "src/assets/wallet/logo@3x.png")),
};

/** The files of a pass, signed and packed. */
export function packPass(files: ReadonlyMap<string, Uint8Array>, signer: Pick<Signer, "certificate" | "chain" | "key">, at = new Date()): Uint8Array {
  // Apple's format says SHA-1 here; the signature over this list is SHA-256.
  const manifest = Buffer.from(JSON.stringify(Object.fromEntries([...files].map(([name, bytes]) => [name, createHash("sha1").update(bytes).digest("hex")]))));
  return writeZip([
    ...[...files].map(([name, bytes]) => ({ name, bytes })),
    { name: "manifest.json", bytes: manifest },
    { name: "signature", bytes: signDetached(manifest, { ...signer, at }) },
  ]);
}

export async function makeWalletCard(card: LibraryCardData, stack: StackCardData | null, options: Omit<WalletCardOptions, "passType" | "teamId">): Promise<Uint8Array> {
  const [certificates, key] = [pem("WALLET_PASS_CERTIFICATES"), pem("WALLET_PASS_KEY")];
  if (!certificates || !key) throw new Error("Wallet cards aren't set up");
  const signer = walletSigner(certificates, key);
  const [strips, pictures] = await Promise.all([renderWalletStrip(stack, options.colors?.wall), Promise.all(Object.entries(PICTURES).map(async ([name, read]): Promise<[string, Uint8Array]> => [name, await read()]))]);
  const pass = Buffer.from(JSON.stringify(walletPass(card, { ...options, passType: signer.passType, teamId: signer.teamId })));
  return packPass(new Map<string, Uint8Array>([["pass.json", pass], ...pictures, ...strips]), signer);
}
