// What the outside can ask of this computer: the list of books (its owner) and a book's files (its
// owner, and whoever borrowed that one). Every request shows a ticket, and the website says what
// the ticket is good for. Nothing answers without one.
import { createReadStream, createWriteStream } from "node:fs";
import { mkdir, rename, rm, stat } from "node:fs/promises";
import { extname, join } from "node:path";
import { pipeline } from "node:stream/promises";
import { randomUUID } from "node:crypto";
import { READING } from "./books.mjs";

const TICKET = /^[a-f0-9]{64}$/;
const KEEP = 60_000;
const BIGGEST_COPY = 2_000_000_000;

/**
 * `ask(ticket)` → { for: "owner" } | { for: "loan", file } | null.
 * `shelf()` → { books, readsICloud }. `copiesTo()` is where the owner's iCloud books go, or null.
 */
export function lendingDesk({ ask, shelf, copiesTo, copied = () => {}, now = Date.now }) {
  const answers = new Map();
  let asked = [];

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

    if (request.method === "PUT" && steps[0] === "copies" && steps.length === 2 && isOwner) return takeCopy(request, response, decodeURIComponent(steps[1]));
    if (request.method !== "GET" || steps[0] !== "books") throw new Refusal(404);
    const { books, readsICloud } = shelf();
    if (steps.length === 1 && isOwner) {
      return json(response, 200, { books: [...books.values()].map(({ files, ...book }) => ({ ...book, parts: files.length })), readsICloud, takesCopies: !!copiesTo() });
    }
    const book = isOwner || who.file === steps[1] ? books.get(steps[1]) : null;
    if (!book) throw new Refusal(404);
    if (steps.length === 2) {
      return json(response, 200, { files: book.files.map((f, i) => ({ number: i + 1, ext: extname(f.path).slice(1).toLowerCase(), size: f.size })) });
    }
    const file = /^\d{1,4}$/.test(steps[2] ?? "") && steps.length === 3 ? book.files[Number(steps[2]) - 1] : null;
    if (!file) throw new Refusal(404);
    return send(request, response, file.path);
  }

  async function takeCopy(request, response, name) {
    const folder = copiesTo();
    if (!folder) throw new Refusal(409);
    const ext = extname(name).toLowerCase();
    const plain = name.replace(/[/\\:*?"<>|\p{Cc}]/gu, " ").replace(/^[.\s]+|[.\s]+$/g, "").slice(-180);
    if (!READING[ext] || !plain.toLowerCase().endsWith(ext) || plain.length <= ext.length) throw new Refusal(415);
    const length = Number(request.headers["content-length"]);
    if (!(length > 0)) throw new Refusal(411);
    if (length > BIGGEST_COPY) throw new Refusal(413);
    const target = join(folder, plain);
    if ((await stat(target).catch(() => null))?.size === length) {
      request.resume();
      return json(response, 200, { ok: true });
    }
    await mkdir(folder, { recursive: true });
    const partial = join(folder, `.${randomUUID()}.part`);
    try {
      await pipeline(request, createWriteStream(partial, { flags: "wx" }));
      if ((await stat(partial)).size !== length) throw new Refusal(400);
      await rename(partial, target);
    } catch (error) {
      await rm(partial, { force: true });
      throw error;
    }
    copied();
    return json(response, 201, { ok: true });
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

/** A whole file, or the rest of one a phone had begun. */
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
