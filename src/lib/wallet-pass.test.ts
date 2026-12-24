import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import sharp from "sharp";
import { afterEach, beforeAll, describe, expect, it, vi } from "vitest";
import { stackCardData } from "@/domain/reading-pictures";
import { readZip } from "@/domain/zip";
import { makeWalletCard, walletPassConfigured, walletSigner } from "./wallet-pass";

vi.mock("server-only", () => ({}));

/** A stand-in for Apple: a root, the certificate it gives out passes with, and ours. */
const folder = mkdtempSync(join(tmpdir(), "wallet-"));
const at = (name: string) => join(folder, name);
const openssl = (...args: string[]) => execFileSync("openssl", args, { cwd: folder, encoding: "utf8", stdio: "pipe" });
let certificates = "";
let key = "";

beforeAll(() => {
  writeFileSync(at("ca.cnf"), "basicConstraints=critical,CA:TRUE\n");
  openssl("req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", "root.key", "-out", "root.pem", "-subj", "/CN=Test Root", "-days", "30");
  openssl("req", "-newkey", "rsa:2048", "-nodes", "-keyout", "mid.key", "-out", "mid.csr", "-subj", "/CN=Test Issuer/OU=G4");
  openssl("x509", "-req", "-in", "mid.csr", "-CA", "root.pem", "-CAkey", "root.key", "-CAcreateserial", "-extfile", "ca.cnf", "-out", "mid.pem", "-days", "30");
  openssl("req", "-newkey", "rsa:2048", "-nodes", "-keyout", "pass.key", "-out", "pass.csr", "-subj", "/UID=pass.com.example.card/CN=Pass Type ID: pass.com.example.card/OU=TEAM123456/O=Example");
  openssl("x509", "-req", "-in", "pass.csr", "-CA", "mid.pem", "-CAkey", "mid.key", "-CAcreateserial", "-out", "pass.pem", "-days", "30");
  certificates = readFileSync(at("pass.pem"), "utf8") + readFileSync(at("mid.pem"), "utf8");
  key = readFileSync(at("pass.key"), "utf8");
});
afterEach(() => vi.unstubAllEnvs());

const card = { name: "Sam Whitlock", username: "sam", since: 2025, headline: "Night-owl fantasy reader", books: 1204, favorites: [] };
const options = { serial: "0f6b", pageUrl: "https://bookworms.live/people/sam", madeOn: "2026-12-24" };

describe("a library card for Apple Wallet", () => {
  it("isn't offered without its certificate", () => {
    vi.stubEnv("WALLET_PASS_CERTIFICATES", "");
    expect(walletPassConfigured()).toBe(false);
  });

  it("takes whose card it is from the certificate", () => {
    expect(walletSigner(certificates, key)).toMatchObject({ passType: "pass.com.example.card", teamId: "TEAM123456" });
    expect(() => walletSigner(readFileSync(at("pass.pem"), "utf8"), key)).toThrow(/issued it/);
  });

  it("packs files that match their checksums, under a signature openssl accepts", async () => {
    // As pasted into one line, which has to work too.
    vi.stubEnv("WALLET_PASS_CERTIFICATES", certificates.replaceAll("\n", "\\n"));
    vi.stubEnv("WALLET_PASS_KEY", key);
    const stack = stackCardData([
      { bookId: "a", title: "Hyperion", author: "Dan Simmons", genre: null, hidden: false, coverUrl: null, status: "finished", format: "physical", finishedOn: "2026-12-01", rating: 9, pages: 482, seconds: null, isIssue: false },
      { bookId: "b", title: "It", author: "Stephen King", genre: null, hidden: false, coverUrl: null, status: "finished", format: "physical", finishedOn: "2026-11-01", rating: 7, pages: 1138, seconds: null, isIssue: false },
    ]);
    const files = new Map((await readZip(await makeWalletCard(card, stack, options))).map((f) => [f.name, f.bytes]));

    const pass = JSON.parse(new TextDecoder().decode(files.get("pass.json")));
    expect(pass).toMatchObject({ formatVersion: 1, passTypeIdentifier: "pass.com.example.card", teamIdentifier: "TEAM123456", serialNumber: "0f6b" });

    const manifest = JSON.parse(new TextDecoder().decode(files.get("manifest.json")));
    const listed = [...files.keys()].filter((name) => name !== "manifest.json" && name !== "signature");
    expect(Object.keys(manifest).sort()).toEqual(listed.sort());
    expect(listed).toEqual(expect.arrayContaining(["pass.json", "icon.png", "icon@2x.png", "logo@2x.png", "strip@2x.png", "strip@3x.png"]));
    for (const name of listed) expect(createHash("sha1").update(files.get(name)!).digest("hex")).toBe(manifest[name]);
    expect(await sharp(files.get("strip@3x.png")).metadata()).toMatchObject({ width: 1125, height: 432 });

    writeFileSync(at("manifest.json"), files.get("manifest.json")!);
    writeFileSync(at("signature"), files.get("signature")!);
    const verify = (content: string) => openssl("cms", "-verify", "-binary", "-inform", "DER", "-in", "signature", "-content", content, "-CAfile", "root.pem", "-purpose", "any", "-out", "checked");
    expect(() => verify("manifest.json")).not.toThrow();
    writeFileSync(at("changed.json"), "{}");
    expect(() => verify("changed.json")).toThrow();
    // With the time it was signed, which Apple checks against the certificate's dates.
    expect(openssl("cms", "-cmsout", "-print", "-inform", "DER", "-in", "signature")).toMatch(/signingTime/);
  });

  it("makes a card for a reader with nothing finished yet", async () => {
    vi.stubEnv("WALLET_PASS_CERTIFICATES", certificates);
    vi.stubEnv("WALLET_PASS_KEY", key);
    await expect(makeWalletCard({ ...card, books: 0, headline: null }, null, options)).resolves.toBeInstanceOf(Uint8Array);
  });
});
