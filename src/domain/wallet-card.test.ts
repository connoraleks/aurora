import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { WALLET_CARD, walletPass } from "./wallet-card";

const card = { name: "Sam Whitlock", username: "sam", since: 2025, headline: "Night-owl fantasy reader", books: 1204, favorites: [{ title: "Hyperion", coverUrl: null }] };
const options = { passType: "pass.com.example.card", teamId: "TEAM123456", serial: "0f6b", pageUrl: "https://bookworms.live/people/sam", madeOn: "2026-12-24" };

describe("the library card in Apple Wallet", () => {
  it("shows the reader, their count and a code for their page", () => {
    const pass = walletPass(card, options);
    expect(pass.storeCard.headerFields[0].value).toBe("1,204");
    expect(pass.storeCard.secondaryFields.map((f) => f.value)).toEqual(["Sam Whitlock", "2025"]);
    expect(pass.storeCard.auxiliaryFields.map((f) => f.value)).toEqual(["Night-owl fantasy reader"]);
    expect(pass.barcodes).toEqual([{ format: "PKBarcodeFormatQR", message: "https://bookworms.live/people/sam", messageEncoding: "iso-8859-1", altText: "bookworms.live/people/sam" }]);
    expect(pass.backgroundColor).toBe("rgb(107, 42, 34)");
    expect(walletPass({ ...card, headline: null }, options).storeCard.auxiliaryFields).toEqual([]);
  });

  it("says when it was made, since it doesn't change by itself", () => {
    expect(walletPass(card, options).storeCard.backFields.find((f) => f.key === "made")!.value).toMatch(/^December 24, 2026\. .*add it again/);
  });

  it("gives every field its own key, as Wallet asks", () => {
    const { headerFields, secondaryFields, auxiliaryFields, backFields } = walletPass(card, options).storeCard;
    const keys = [headerFields, secondaryFields, auxiliaryFields, backFields].flat().map((f) => f.key);
    expect(new Set(keys).size).toBe(keys.length);
  });

  it("is worded the same in the iPhone app", () => {
    const swift = readFileSync(join(__dirname, "../../ios/Aurora/Domain/WalletCard.swift"), "utf8");
    for (const line of Object.values(WALLET_CARD)) expect(swift).toContain(JSON.stringify(line));
  });
});
