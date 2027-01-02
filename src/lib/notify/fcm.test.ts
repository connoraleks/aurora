import { createHash, generateKeyPairSync, verify } from "node:crypto";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import type { AndroidPush, FcmConfig } from "./fcm";

vi.mock("server-only", () => ({}));

const { fcmConfig, fcmResult, fitted, readerMark, sendAndroid } = await import("./fcm");

const { privateKey, publicKey } = generateKeyPairSync("rsa", { modulusLength: 2048 });
const PEM = privateKey.export({ type: "pkcs8", format: "pem" }).toString();

let accounts = 0;
/** Each test's own, because an access token is kept for its account. */
const account = (): FcmConfig => ({ project: "book-worms-test", email: `sender-${accounts++}@book-worms-test.iam.gserviceaccount.com`, pem: PEM });
const push = (fid: string, title = "Ana wrote"): AndroidPush => ({ fid, data: { title, href: "/messages" } });

interface Asked {
  url: string;
  headers: Record<string, string>;
  body: string;
}
let asked: Asked[] = [];
let answer: (one: Asked) => Response | Promise<Response>;
let expires = 3600;
const sends = () => asked.filter((one) => one.url.includes("messages:send"));
const logged: string[] = [];

beforeEach(() => {
  asked = [];
  logged.length = 0;
  expires = 3600;
  answer = () => Response.json({ name: "projects/x/messages/1" });
  vi.stubGlobal("fetch", async (url: string, init: RequestInit) => {
    const one = { url, headers: init.headers as Record<string, string>, body: String(init.body) };
    asked.push(one);
    if (url === "https://oauth2.googleapis.com/token") return Response.json({ access_token: `access-${asked.length}`, expires_in: expires });
    return answer(one);
  });
  for (const level of ["error", "warn", "log"] as const) vi.spyOn(console, level).mockImplementation((...words) => void logged.push(words.map(String).join(" ")));
});

afterEach(() => {
  vi.unstubAllGlobals();
  vi.restoreAllMocks();
  vi.useRealTimers();
  delete process.env.FIREBASE_SERVICE_ACCOUNT;
});

describe("the key", () => {
  it("is the service account's file, as Firebase gives it", () => {
    process.env.FIREBASE_SERVICE_ACCOUNT = `\n${JSON.stringify({ type: "service_account", project_id: "p", client_email: "e@p", private_key: PEM, private_key_id: "1" })}\n`;
    expect(fcmConfig()).toEqual({ project: "p", email: "e@p", pem: PEM });
  });

  it("is none without it, and says no more than that when it can't be read", () => {
    expect(fcmConfig()).toBeNull();
    for (const odd of ["a secret", "{}", '{"project_id":"p","client_email":"e@p","private_key":7}', "null", "[]"]) {
      process.env.FIREBASE_SERVICE_ACCOUNT = odd;
      expect(fcmConfig(), odd).toBeNull();
    }
    expect(logged).toHaveLength(5);
    expect(logged.join()).not.toMatch(/a secret|e@p/);
  });
});

describe("sendAndroid", () => {
  it("signs in as the account, to send and nothing else", async () => {
    const cfg = account();
    await sendAndroid(cfg, [push("phone-1")]);
    const form = new URLSearchParams(asked[0].body);
    expect(form.get("grant_type")).toBe("urn:ietf:params:oauth:grant-type:jwt-bearer");
    const [header, claim, signature] = form.get("assertion")!.split(".");
    expect(verify("sha256", Buffer.from(`${header}.${claim}`), publicKey, Buffer.from(signature, "base64url"))).toBe(true);
    const read = (part: string) => JSON.parse(Buffer.from(part, "base64url").toString());
    expect(read(header)).toEqual({ alg: "RS256", typ: "JWT" });
    const { iat, exp, ...rest } = read(claim);
    expect(rest).toEqual({ iss: cfg.email, scope: "https://www.googleapis.com/auth/firebase.messaging", aud: "https://oauth2.googleapis.com/token" });
    expect(exp - iat).toBe(3600);
  });

  it("sends each phone its data at once, for the app to show", async () => {
    expect(await sendAndroid(account(), [push("phone-1", "Zoë 🎉")])).toEqual(["sent"]);
    expect(sends()[0].url).toBe("https://fcm.googleapis.com/v1/projects/book-worms-test/messages:send");
    expect(sends()[0].headers.authorization).toBe("Bearer access-1");
    expect(JSON.parse(sends()[0].body)).toEqual({
      message: { fid: "phone-1", data: { title: "Zoë 🎉", href: "/messages" }, android: { priority: "HIGH", ttl: "172800s" } },
    });
  });

  it("keeps its access until five minutes before it ends", async () => {
    vi.useFakeTimers({ toFake: ["Date"], now: 1_000_000_000_000 });
    const cfg = account();
    const access = () => asked.filter((one) => one.url.includes("oauth2")).length;
    await sendAndroid(cfg, [push("a"), push("b")]);
    vi.setSystemTime(1_000_000_000_000 + 54 * 60_000);
    await sendAndroid(cfg, [push("a")]);
    expect(access()).toBe(1);
    vi.setSystemTime(1_000_000_000_000 + 55 * 60_000 + 1);
    await sendAndroid(cfg, [push("a")]);
    expect(access()).toBe(2);
    // Google says that it doesn't count anymore: the next send asks for another.
    answer = () => new Response("{}", { status: 401 });
    expect(await sendAndroid(cfg, [push("a")])).toEqual(["failed"]);
    await sendAndroid(cfg, [push("a")]);
    expect(access()).toBe(3);
  });

  it("asks for nothing when there's nothing to send", async () => {
    expect(await sendAndroid(account(), [])).toEqual([]);
    expect(asked).toEqual([]);
  });

  it("says in the order given what became of each", async () => {
    answer = async (one) => {
      const { fid } = JSON.parse(one.body).message;
      // The first one answers last.
      if (fid === "fine") await new Promise((done) => setTimeout(done, 20));
      if (fid === "fine") return Response.json({});
      if (fid === "gone") return Response.json({ error: { status: "NOT_FOUND", details: [{ "@type": "type.googleapis.com/google.firebase.fcm.v1.FcmError", errorCode: "UNREGISTERED" }] } }, { status: 404 });
      if (fid === "busy") return new Response("<html>busy", { status: 503 });
      throw new TypeError("fetch failed for lost at https://fcm.googleapis.com");
    };
    expect(await sendAndroid(account(), ["fine", "gone", "busy", "lost"].map((fid) => push(fid, "A secret title")))).toEqual(["sent", "gone", "failed", "failed"]);
    expect(logged.join()).not.toMatch(/secret title|access-|PRIVATE|lost/);
  });

  it("leaves everything for later when it can't sign in", async () => {
    vi.stubGlobal("fetch", async () => Response.json({ error: "invalid_grant", error_description: "for sender@x" }, { status: 400 }));
    expect(await sendAndroid(account(), [push("a"), push("b")])).toEqual(["failed", "failed"]);
    vi.stubGlobal("fetch", async () => { throw new TypeError("fetch failed"); });
    expect(await sendAndroid(account(), [push("a")])).toEqual(["failed"]);
    expect(await sendAndroid({ ...account(), pem: "no key" }, [push("a")])).toEqual(["failed"]);
    expect(logged.join()).not.toContain("sender@x");
  });

  it("has fifty under way at most", async () => {
    let now = 0;
    let most = 0;
    answer = async () => {
      most = Math.max(most, ++now);
      await new Promise((done) => setTimeout(done, 1));
      now--;
      return Response.json({});
    };
    const all = await sendAndroid(account(), Array.from({ length: 130 }, (_, i) => push(`phone-${i}`)));
    expect(all).toHaveLength(130);
    expect(new Set(all)).toEqual(new Set(["sent"]));
    expect(most).toBe(50);
  });
});

describe("fcmResult", () => {
  const error = (code?: string, field?: string) => JSON.stringify({ error: { details: [
    ...(code ? [{ "@type": "type.googleapis.com/google.firebase.fcm.v1.FcmError", errorCode: code }] : []),
    ...(field ? [{ "@type": "type.googleapis.com/google.rpc.BadRequest", fieldViolations: [{ field, description: "no" }] }] : []),
  ] } });

  it.each([
    [200, "{}", "sent"],
    [404, error("UNREGISTERED"), "gone"],
    // The project isn't there (yet): nothing about this phone.
    [404, error(), "failed"],
    [403, error("SENDER_ID_MISMATCH"), "gone"],
    [403, error(), "failed"],
    [400, error("INVALID_ARGUMENT"), "rejected"],
    [400, error("INVALID_ARGUMENT", "message.data[0].value"), "rejected"],
    [400, error("INVALID_ARGUMENT", "message.fid"), "gone"],
    [401, error("THIRD_PARTY_AUTH_ERROR"), "failed"],
    [413, "", "rejected"],
    [429, error("QUOTA_EXCEEDED"), "failed"],
    [500, error("INTERNAL"), "failed"],
    [503, "busy", "failed"],
    [0, "", "failed"],
    [404, '{"error":{"details":"UNREGISTERED"}}', "failed"],
    [403, "null", "failed"],
  ] as const)("%i %s is %s", (status, body, result) => expect(fcmResult(status, body)).toBe(result));
});

describe("fitted", () => {
  const size = (data: Record<string, string>) => Buffer.byteLength(JSON.stringify(data));

  it("leaves what fits alone", () => {
    const data = { title: "Ana", body: "x".repeat(3000), href: "/messages" };
    expect(fitted(data)).toEqual(data);
  });

  it("cuts the words first, between letters, and nothing else", () => {
    const family = "👨‍👩‍👧‍👦";
    const data = fitted({ title: "Ana", body: family.repeat(1000), href: "/messages/1", id: "n1" });
    expect(size(data)).toBeLessThanOrEqual(3800);
    expect(size(data)).toBeGreaterThan(3700);
    expect(data.body.endsWith("…")).toBe(true);
    expect(data.body.slice(0, -1).replaceAll(family, "")).toBe("");
    expect(data).toMatchObject({ title: "Ana", href: "/messages/1", id: "n1" });
  });

  it("counts a quote or a new line as it's sent, and cuts a title that long too", () => {
    const data = fitted({ title: '"\n'.repeat(3000), body: "b".repeat(9000), id: "n1" });
    expect(size(data)).toBeLessThanOrEqual(3800);
    expect(data.title.length).toBeGreaterThan(900);
    expect(data.body).toBeUndefined();
    expect(data.id).toBe("n1");
  });
});

describe("readerMark", () => {
  it("lets the phone tell whose it is, and nobody else", () => {
    const mark = readerMark("user-1", "phone-1");
    expect(mark).toBe(createHash("sha256").update("user-1:phone-1").digest("hex").slice(0, 16));
    expect(mark).not.toBe(readerMark("user-2", "phone-1"));
  });
});
