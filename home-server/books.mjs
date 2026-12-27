// Finds the books in the owner's folders and says what each one is.
import { createHash, createHmac } from "node:crypto";
import { open, readdir, readFile, realpath, stat } from "node:fs/promises";
import { basename, dirname, extname, join, relative, sep } from "node:path";
import { inflateRawSync } from "node:zlib";

export const READING = { ".epub": "ebook", ".pdf": "comic", ".cbz": "comic", ".cbr": "comic" };
const LISTENING = new Set([".m4b", ".m4a", ".mp3"]);
const END = 64 * 1024;

/**
 * Every book in the folders. `known` remembers what a file was the last time (by path, size and
 * date), so only new files are read. `folders`: [{ path, copies }], where `copies` marks the folder
 * whose files are the owner's iCloud books: their names there are how the phone knows them.
 */
export async function findBooks(folders, secret, known = {}) {
  const books = new Map();
  const seen = {};
  for (const folder of folders) {
    const root = await realpath(folder.path).catch(() => null);
    if (!root) continue;
    const audio = new Map();
    for await (const path of walk(root)) {
      const ext = extname(path).toLowerCase();
      if (LISTENING.has(ext)) {
        // An .m4b is a book by itself; the other kinds are the parts of the folder they're in.
        const book = ext === ".m4b" || dirname(path) === root ? path : dirname(path);
        audio.set(book, [...(audio.get(book) ?? []), path]);
      } else if (READING[ext]) {
        const file = await look(path, known, seen, ext === ".epub" ? epubFacts : null);
        if (file) add(books, secret, [file], { format: READING[ext], copy: folder.copies ? relative(root, path).split(sep).join("/") : null });
      }
    }
    for (const [book, paths] of audio) {
      const files = [];
      for (const path of paths.sort((a, b) => a.localeCompare(b, "en", { numeric: true }))) {
        const file = await look(path, known, seen, null);
        if (file) files.push(file);
      }
      if (files.length) add(books, secret, files, { format: "audiobook", copy: null, facts: await audioFacts(book) });
    }
  }
  return { books, known: seen };
}

function add(books, secret, files, { format, copy, facts }) {
  const print = files.length === 1 ? files[0].print : sha(files.map((f) => f.print).join());
  // Says nothing about the file to anyone who doesn't have it.
  const key = createHmac("sha256", secret).update(print).digest("hex").slice(0, 32);
  const about = facts ?? files[0].facts;
  const had = books.get(key);
  if (had) {
    had.copy ??= copy;
    return;
  }
  books.set(key, {
    key,
    title: about?.title || about?.name || nameOf(files[0].path),
    authors: about?.authors ?? [],
    narrators: about?.narrators ?? [],
    isbn: about?.isbn ?? null,
    cataloged: !!about?.title,
    format,
    size: files.reduce((sum, f) => sum + f.size, 0),
    copy,
    files,
  });
}

async function look(path, known, seen, read) {
  try {
    const { size, mtimeMs } = await stat(path);
    if (!size) return null;
    const had = known[path];
    const fresh = had?.size === size && had.date === mtimeMs ? had : { size, date: mtimeMs, print: await fingerprint(path, size), facts: read ? await read(path, size).catch(() => null) : null };
    seen[path] = fresh;
    return { path, size, print: fresh.print, facts: fresh.facts };
  } catch {
    // Moved or not allowed: it isn't offered.
    return null;
  }
}

async function* walk(folder, depth = 0) {
  if (depth > 8) return;
  const entries = await readdir(folder, { withFileTypes: true }).catch(() => []);
  for (const entry of entries.sort((a, b) => a.name.localeCompare(b.name))) {
    // Links aren't followed, so nothing outside the chosen folders can be handed out.
    if (entry.name.startsWith(".") || entry.isSymbolicLink()) continue;
    const path = join(folder, entry.name);
    if (entry.isDirectory()) yield* walk(path, depth + 1);
    else if (entry.isFile()) yield path;
  }
}

const sha = (text) => createHash("sha256").update(text).digest("hex");
const nameOf = (path) => basename(path, extname(path));

/** The same wherever the file is moved to: its size, its start and its end. */
async function fingerprint(path, size) {
  const [start, end] = await parts(path, [
    [0, Math.min(END, size)],
    [Math.max(0, size - END), Math.min(END, size)],
  ]);
  return createHash("sha256").update(String(size)).update(start).update(end).digest("hex");
}

async function parts(path, ranges) {
  const file = await open(path, "r");
  try {
    const out = [];
    for (const [from, length] of ranges) {
      const { buffer, bytesRead } = await file.read(Buffer.alloc(length), 0, length, from);
      out.push(buffer.subarray(0, bytesRead));
    }
    return out;
  } finally {
    await file.close();
  }
}

// What an EPUB says about itself ------------------------------------------------------------

async function epubFacts(path, size) {
  const list = await zipList(path, size);
  const container = await zipFile(path, list, "META-INF/container.xml");
  const opf = /full-path\s*=\s*["']([^"']+)["']/.exec(container)?.[1];
  return opf ? packageFacts(await zipFile(path, list, decodeXml(opf))) : null;
}

/** Title, authors and ISBN from an EPUB's package file. */
export function packageFacts(xml) {
  const all = (tag) => [...xml.matchAll(new RegExp(`<(?:dc:)?${tag}(\\s[^>]*)?>([\\s\\S]*?)</(?:dc:)?${tag}>`, "gi"))].map((m) => clean(m[2])).filter(Boolean);
  const isbn = all("identifier").map((id) => id.replace(/^(urn:)?isbn:/i, "").replace(/[\s-]/g, "")).find((id) => /^97[89]\d{10}$/.test(id));
  return { title: all("title")[0] ?? null, authors: [...new Set(all("creator"))], isbn: isbn ?? null };
}

const clean = (text) => decodeXml(text.replace(/<!\[CDATA\[|\]\]>/g, "").replace(/<[^>]*>/g, "")).replace(/\s+/g, " ").trim().slice(0, 300);
const NAMED = { amp: "&", lt: "<", gt: ">", quot: '"', apos: "'" };
const decodeXml = (text) =>
  text.replace(/&(#x[0-9a-f]{1,6}|#\d{1,7}|amp|lt|gt|quot|apos);/gi, (all, name) => {
    if (name[0] !== "#") return NAMED[name.toLowerCase()];
    const code = name[1].toLowerCase() === "x" ? parseInt(name.slice(2), 16) : Number(name.slice(1));
    return code > 0 && code <= 0x10ffff ? String.fromCodePoint(code) : all;
  });

async function zipList(path, size) {
  const length = Math.min(size, 66_000);
  const [tail] = await parts(path, [[size - length, length]]);
  const end = tail.lastIndexOf(Buffer.from("PK\x05\x06", "latin1"));
  if (end < 0) throw new Error("not a zip");
  const listSize = tail.readUInt32LE(end + 12);
  if (listSize > 20_000_000) throw new Error("too big");
  const [list] = await parts(path, [[tail.readUInt32LE(end + 16), listSize]]);
  const found = new Map();
  for (let at = 0; at + 46 <= list.length && list.readUInt32LE(at) === 0x02014b50; ) {
    const [nameLength, extra, comment] = [list.readUInt16LE(at + 28), list.readUInt16LE(at + 30), list.readUInt16LE(at + 32)];
    found.set(list.toString("utf8", at + 46, at + 46 + nameLength), { method: list.readUInt16LE(at + 10), size: list.readUInt32LE(at + 20), at: list.readUInt32LE(at + 42) });
    at += 46 + nameLength + extra + comment;
  }
  return found;
}

async function zipFile(path, list, name) {
  const entry = list.get(name);
  if (!entry || entry.size > 5_000_000) throw new Error("missing");
  const [head] = await parts(path, [[entry.at, 30]]);
  const [data] = await parts(path, [[entry.at + 30 + head.readUInt16LE(26) + head.readUInt16LE(28), entry.size]]);
  return (entry.method === 0 ? data : inflateRawSync(data, { maxOutputLength: 10_000_000 })).toString("utf8");
}

// What is known of an audiobook -------------------------------------------------------------

/** Audiobookshelf leaves a metadata.json beside a book's files; without one there is only a name. */
async function audioFacts(book) {
  const isFile = LISTENING.has(extname(book).toLowerCase());
  try {
    const data = JSON.parse(await readFile(join(isFile ? dirname(book) : book, "metadata.json"), "utf8"));
    const words = (list) => (Array.isArray(list) ? list.filter((x) => typeof x === "string") : []);
    if (typeof data.title === "string" && data.title.trim()) {
      const isbn = String(data.isbn ?? "").replace(/[\s-]/g, "");
      return { title: data.title.trim(), authors: words(data.authors), narrators: words(data.narrators), isbn: /^97[89]\d{10}$/.test(isbn) ? isbn : null };
    }
  } catch {
    // None, or not one of its.
  }
  return { title: null, name: isFile ? nameOf(book) : basename(book) };
}
