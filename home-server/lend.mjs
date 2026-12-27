// What the outside can ask of this computer: the list of books (its owner) and a book's files (its
// owner, and whoever has that one open). Every request shows a ticket, and the website says what
// the ticket is good for. Nothing answers without one.
import { createReadStream, createWriteStream } from "node:fs";
import { mkdir, rename, rm, stat } from "node:fs/promises";
import { extname, join } from "node:path";
import { pipeline } from "node:stream/promises";
import { createHash } from "node:crypto";
import { READING } from "./books.mjs";

const TICKET = /^[a-f0-9]{64}$/;
// Asked again this often, so a borrower whose owner opened the book is let go within seconds.
const KEEP = 10_000;
const BIGGEST_COPY = 2_000_000_000;

/**
 * `ask(ticket)` → { for: "owner" } | { for: "reader", file } | null.
 * `shelf()` → { books, readsICloud }. `copiesTo()` is where the owner's iCloud books go, or null.
 */
export function lendingDesk({ ask, shelf, copiesTo, copied = () => {}, now = Date.now }) {
  const answers = new Map();
  let asked = [];
  const arriving = new Set();

  async function pass(request) {
    const ticket = /^Bearer (\S+)$/.exec(request.headers.authorization ?? "")?.[1] ?? "";
    if (!TICKET.test(ticket)) return null;
    const had = answers.get(ticket);
    if (had && had.until > now()) return had.answer;
    // Somebody guessing tickets shouldn't have this computer ask the website all day.
    asked = asked.filter((t) => t > now() - 60_000);
    if (asked.length >= 120) throw new Refusal(429);
    asked.push(now());
    const answer = await ask(ticket);
    for (const [key, { until }] of answers) if (until <= now()) answers.delete(key);
    answers.set(ticket, { answer, until: now() + KEEP });
    return answer;
  }

  async function handle(request, response) {
    const url = new URL(request.url, "http://home");
    const steps = url.pathname.split("/").filter(Boolean);
    if (request.method === "GET" && steps[0] === "hello" && steps.length === 1) return json(response, 200, { app: "Book Worms at home", version: 1 });
    const who = await pass(request);
    if (!who) throw new Refusal(401);
    const isOwner = who.for === "owner";

    if (request.method === "PUT" && steps[0] === "copies" && steps.length === 2 && isOwner) return takeCopy(request, response, decodeURIComponent(steps[1]), url.searchParams);
    if (request.method !== "GET" || steps[0] !== "books") throw new Refusal(404);
    const { books, readsICloud } = shelf();
    if (steps.length === 1 && isOwner) {
      return json(response, 200, { books: [...books.values()].map(({ files, ...book }) => ({ ...book, parts: files.length })), readsICloud, takesCopies: !!copiesTo() });
    }
    // A borrower's ticket says which book it is for, so they needn't know what it is called here.
    const book = books.get(isOwner ? steps[1] : steps[1] === "borrowed" ? who.file : "");
    if (!book) throw new Refusal(404);
    if (steps.length === 2) {
      return json(response, 200, { files: book.files.map((f, i) => ({ number: i + 1, ext: extname(f.path).slice(1).toLowerCase(), size: f.size })) });
    }
    const file = /^\d{1,4}$/.test(steps[2] ?? "") && steps.length === 3 ? book.files[Number(steps[2]) - 1] : null;
    if (!file) throw new Refusal(404);
    return send(request, response, file.path);
  }

  /**
   * One of the owner's iCloud books, a part at a time: a way in from outside (Cloudflare's, say) may
   * not let a whole comic through at once, and a phone that lost its connection goes on from there.
   * `?size=` is the whole file's, `?from=` where this part begins. Says how much is here.
   */
  async function takeCopy(request, response, name, query) {
    const folder = copiesTo();
    if (!folder) throw new Refusal(409);
    const ext = extname(name).toLowerCase();
    const plain = name.replace(/[/\\:*?"<>|\p{Cc}]/gu, " ").replace(/^[.\s]+|[.\s]+$/g, "").slice(-180);
    if (!READING[ext] || !plain.toLowerCase().endsWith(ext) || plain.length <= ext.length) throw new Refusal(415);
    const [size, from, length] = [query.get("size"), query.get("from"), request.headers["content-length"]].map((n) => (/^\d+$/.test(n ?? "") ? Number(n) : NaN));
    if (!(size > 0 && from >= 0 && length > 0) || from + length > size) throw new Refusal(400);
    if (size > BIGGEST_COPY) throw new Refusal(413);
    const target = join(folder, plain);
    if ((await stat(target).catch(() => null))?.size === size) {
      request.resume();
      return json(response, 200, { have: size });
    }
    // A name of its own for this file at this size, so the next part finds it.
    const partial = join(folder, `.${createHash("sha256").update(`${plain}\n${size}`).digest("hex").slice(0, 32)}.part`);
    if (arriving.has(partial)) throw new Refusal(423);
    arriving.add(partial);
    try {
      await mkdir(folder, { recursive: true });
      const here = (await stat(partial).catch(() => null))?.size ?? 0;
      if (here !== from) {
        request.resume();
        return json(response, 200, { have: here });
      }
      await pipeline(request, createWriteStream(partial, { flags: "a" }));
      const have = (await stat(partial)).size;
      if (have > size) {
        await rm(partial, { force: true });
        throw new Refusal(400);
      }
      if (have === size) {
        await rename(partial, target);
        copied();
      }
      return json(response, 200, { have });
    } finally {
      arriving.delete(partial);
    }
  }

  return async (request, response) => {
    try {
      await handle(request, response);
    } catch (error) {
      if (response.headersSent) return response.destroy();
      const status = error instanceof Refusal ? error.status : error instanceof URIError ? 400 : 503;
      response.setHeader("Connection", "close");
      json(response, status, { error: status });
    }
  };
}

class Refusal extends Error {
  constructor(status) {
    super(String(status));
    this.status = status;
  }
}

function json(response, status, value) {
  response.writeHead(status, { "Content-Type": "application/json", "Cache-Control": "no-store" });
  response.end(JSON.stringify(value));
}

/** A whole file, or the part of one a phone is reading. */
async function send(request, response, path) {
  const { size, mtimeMs } = await stat(path).catch(() => { throw new Refusal(404); });
  const tag = `"${size}-${Math.round(mtimeMs)}"`;
  const headers = { "Content-Type": "application/octet-stream", "Accept-Ranges": "bytes", "Cache-Control": "no-store", ETag: tag };
  const asked = /^bytes=(\d+)-(\d*)$/.exec(request.headers.range ?? "");
  const same = !request.headers["if-range"] || request.headers["if-range"] === tag;
  let [from, to] = [0, size - 1];
  if (asked && same) {
    from = Number(asked[1]);
    to = Math.min(asked[2] ? Number(asked[2]) : size - 1, size - 1);
    if (from > to) {
      response.writeHead(416, { "Content-Range": `bytes */${size}` });
      return response.end();
    }
    headers["Content-Range"] = `bytes ${from}-${to}/${size}`;
  }
  response.writeHead(asked && same ? 206 : 200, { ...headers, "Content-Length": to - from + 1 });
  await pipeline(createReadStream(path, { start: from, end: to }), response).catch(() => response.destroy());
}
