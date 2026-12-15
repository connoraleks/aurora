import { generateKeyPairSync, sign } from "node:crypto";
import { afterAll, beforeAll, describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

const { publicKey, privateKey } = generateKeyPairSync("rsa", { modulusLength: 2048 });
const other = generateKeyPairSync("rsa", { modulusLength: 2048 });
const KID = "test-key";
const b64url = (data: string | Buffer) => Buffer.from(data).toString("base64url");

beforeAll(() => {
  vi.stubGlobal(
    "fetch",
    vi.fn(async () => Response.json({ keys: [{ ...publicKey.export({ format: "jwk" }), kid: KID, alg: "RS256", use: "sig" }] })),
  );
});
afterAll(() => vi.unstubAllGlobals());

const { isOurWorkflow } = await import("./github-oidc");

const NOW = 1_800_000_000;
const good = {
  iss: "https://token.actions.githubusercontent.com",
  aud: "https://bookworms.live",
  exp: NOW + 300,
  nbf: NOW - 10,
  repository: "connoraleks/aurora",
  ref: "refs/heads/main",
  workflow_ref: "connoraleks/aurora/.github/workflows/store-updates-secrets.yml@refs/heads/main",
};

function token(claims: Record<string, unknown>, { key = privateKey, kid = KID, alg = "RS256" } = {}) {
  const head = b64url(JSON.stringify({ alg, kid, typ: "JWT" }));
  const body = b64url(JSON.stringify(claims));
  return `${head}.${body}.${b64url(sign("RSA-SHA256", Buffer.from(`${head}.${body}`), key))}`;
}

const check = (t: string) => isOurWorkflow(t, "store-updates-secrets.yml", NOW);

describe("isOurWorkflow", () => {
  it("lets in GitHub's token for that workflow on main", async () => {
    expect(await check(token(good))).toBe(true);
  });

  it("turns away tokens not signed by GitHub, or not tokens at all", async () => {
    expect(await check(token(good, { key: other.privateKey }))).toBe(false);
    expect(await check(token(good, { kid: "unknown" }))).toBe(false);
    expect(await check(token(good, { alg: "none" }))).toBe(false);
    expect(await check("not.a.token")).toBe(false);
    expect(await check("nope")).toBe(false);
  });

  it("turns away other repositories, branches, workflows, audiences and expired tokens", async () => {
    for (const change of [
      { repository: "someone/aurora" },
      { ref: "refs/heads/claude/branch" },
      { workflow_ref: "connoraleks/aurora/.github/workflows/ci.yml@refs/heads/main" },
      { workflow_ref: "connoraleks/aurora/.github/workflows/store-updates-secrets.yml@refs/heads/other" },
      { aud: "https://example.com" },
      { iss: "https://example.com" },
      { exp: NOW - 1 },
      { exp: undefined },
      { nbf: NOW + 600 },
    ]) {
      expect(await check(token({ ...good, ...change })), JSON.stringify(change)).toBe(false);
    }
  });
});
