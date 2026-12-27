import { spawn } from "node:child_process";
import { mkdir, mkdtemp, readdir, readFile, rm, symlink, writeFile } from "node:fs/promises";
import { createServer } from "node:http";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { deflateRawSync } from "node:zlib";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { findBooks, packageFacts } from "./books.mjs";
import { lendingDesk } from "./lend.mjs";
import { webAddress } from "./setup-page.mjs";

const OPF = `<package><metadata><dc:title id="t">The Den &amp; the Door</dc:title><dc:creator>Ana Writer</dc:creator><dc:identifier>urn:isbn:978-0-00-000000-2</dc:identifier></metadata></package>`;

/** A zip with these files, one squeezed and one not. */
function zip(files) {
  const bodies = [];
  const list = [];
  let at = 0;
  Object.entries(files).forEach(([name, text], i) => {
    const data = i % 2 ? deflateRawSync(text) : Buffer.from(text);
    const head = Buffer.alloc(30);
    head.writeUInt32LE(0x04034b50, 0);
    head.writeUInt16LE(name.length, 26);
    const entry = Buffer.alloc(46);
    entry.writeUInt32LE(0x02014b50, 0);
    entry.writeUInt16LE(i % 2 ? 8 : 0, 10);
    entry.writeUInt32LE(data.length, 20);
    entry.writeUInt16LE(name.length, 28);
    entry.writeUInt32LE(at, 42);
    bodies.push(head, Buffer.from(name), data);
    list.push(entry, Buffer.from(name));
    at += 30 + name.length + data.length;
  });
  const names = Buffer.concat(list);
  const end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0);
  end.writeUInt32LE(names.length, 12);
  end.writeUInt32LE(at, 16);
  return Buffer.concat([...bodies, names, end]);
}

const epub = zip({ "META-INF/container.xml": `<rootfile full-path="OPS/book.opf"/>`, "OPS/book.opf": OPF });
let root;
let books;

beforeAll(async () => {
  root = await mkdtemp(join(tmpdir(), "home-server-"));
  await mkdir(join(root, "books/Ana Writer/Loud"), { recursive: true });
  await mkdir(join(root, "icloud"));
  await writeFile(join(root, "books/den.epub"), epub);
  await writeFile(join(root, "icloud/The Den.epub"), epub);
  await writeFile(join(root, "books/broken.epub"), "not a zip");
  await writeFile(join(root, "books/Issue 4.cbz"), "pictures");
  await writeFile(join(root, "books/notes.txt"), "private");
  await writeFile(join(root, "secret.pdf"), "outside");
  await symlink(join(root, "secret.pdf"), join(root, "books/link.pdf"));
  for (const n of [1, 2, 10]) await writeFile(join(root, `books/Ana Writer/Loud/part ${n}.mp3`), `sound ${n}`);
  ({ books } = await findBooks([{ path: join(root, "icloud"), copies: true }, { path: join(root, "books") }], "s"));
});
afterAll(() => rm(root, { recursive: true, force: true }));

const titled = (title) => [...books.values()].find((b) => b.title === title);

describe("finding books", () => {
  it("lists books, comics and audiobooks, once each, and nothing outside the folders", () => {
    expect([...books.values()].map((b) => [b.title, b.format]).sort()).toEqual([
      ["Issue 4", "comic"], ["Loud", "audiobook"], ["The Den & the Door", "ebook"], ["broken", "ebook"],
    ]);
  });

  it("reads what an EPUB says, and how the phone knows an iCloud copy", () => {
    expect(titled("The Den & the Door")).toMatchObject({ authors: ["Ana Writer"], isbn: "9780000000002", cataloged: true, copy: "The Den.epub" });
    expect(titled("broken")).toMatchObject({ cataloged: false, copy: null });
    expect(packageFacts("<title>Plain</title>")).toEqual({ title: "Plain", authors: [], isbn: null });
  });

  it("puts an audiobook's parts in playing order", () => {
    expect(titled("Loud").files.map((f) => f.path.split("/").pop())).toEqual(["part 1.mp3", "part 2.mp3", "part 10.mp3"]);
  });

  it("gives another computer's copy another key", async () => {
    const other = await findBooks([{ path: join(root, "books") }], "another");
    expect([...other.books.keys()].some((k) => books.has(k))).toBe(false);
  });
});

describe("lending", () => {
  const OWNER = "a".repeat(64);
  const READER = "b".repeat(64);
  let base;
  let server;
  let asked = 0;
  let answer = {};
  let time = Date.now();
  const get = (path, ticket, headers = {}) => fetch(base + path, { headers: { ...(ticket && { Authorization: `Bearer ${ticket}` }), ...headers } });

  beforeAll(async () => {
    const den = titled("The Den & the Door").key;
    answer = { [OWNER]: { for: "owner" }, [READER]: { for: "reader", file: den } };
    const desk = lendingDesk({ ask: async (t) => (asked++, answer[t] ?? null), shelf: () => ({ books, readsICloud: false }), copiesTo: () => join(root, "copies"), now: () => time });
    server = createServer(desk);
    await new Promise((done) => server.listen(0, "127.0.0.1", done));
    base = `http://127.0.0.1:${server.address().port}`;
  });
  afterAll(() => server.close());

  it("answers nobody without a good ticket", async () => {
    expect((await get("/hello")).status).toBe(200);
    for (const ticket of [undefined, "short", "c".repeat(64)]) {
      expect((await get("/books", ticket)).status).toBe(401);
      expect((await get(`/books/${titled("Loud").key}/1`, ticket)).status).toBe(401);
    }
  });

  it("shows its owner the list, without where the files are", async () => {
    const list = await (await get("/books", OWNER)).json();
    expect(list.books).toHaveLength(4);
    expect(JSON.stringify(list)).not.toContain(root);
  });

  it("gives a borrower the one book they have, and nothing else", async () => {
    expect(await (await get("/books/borrowed", READER)).json()).toEqual({ files: [{ number: 1, ext: "epub", size: epub.length }] });
    expect(Buffer.from(await (await get("/books/borrowed/1", READER)).arrayBuffer()).equals(epub)).toBe(true);
    expect((await get("/books", READER)).status).toBe(404);
    expect((await get(`/books/${titled("Loud").key}/1`, READER)).status).toBe(404);
    expect((await get("/books/borrowed/2", READER)).status).toBe(404);
    expect((await get("/books/borrowed/..%2f..%2fsecret.pdf", READER)).status).toBe(404);
  });

  it("hands over a part of a file, or goes on where a download stopped", async () => {
    const part = await get(`/books/${titled("Issue 4").key}/1`, OWNER, { Range: "bytes=3-" });
    expect([part.status, part.headers.get("content-range"), await part.text()]).toEqual([206, "bytes 3-7/8", "tures"]);
    expect((await get(`/books/${titled("Issue 4").key}/1`, OWNER, { Range: "bytes=99-" })).status).toBe(416);
  });

  it("lets a borrower go within seconds of the owner opening the book, and doesn't ask for every part", async () => {
    const before = asked;
    for (const range of ["bytes=0-3", "bytes=4-7"]) expect((await get("/books/borrowed/1", READER, { Range: range })).status).toBe(206);
    expect(asked).toBe(before);
    const had = answer[READER];
    answer[READER] = null;
    time += 11_000;
    expect((await get("/books/borrowed/1", READER)).status).toBe(401);
    answer[READER] = had;
    time += 11_000;
  });

  const put = async (name, body, { size = body.length, from = 0, who = OWNER } = {}) => {
    const answer = await fetch(`${base}/copies/${encodeURIComponent(name)}?size=${size}&from=${from}`, { method: "PUT", body, headers: { Authorization: `Bearer ${who}` } });
    return answer.ok ? (await answer.json()).have : answer.status;
  };
  const kept = async () => (await readdir(join(root, "copies"))).filter((n) => !n.startsWith(".")).sort();

  it("keeps an iCloud book its owner's phone sends, inside its folder", async () => {
    expect(await put("A Book.epub", "book")).toBe(4);
    expect(await put("A Book.epub", "book")).toBe(4);
    expect(await put("../../up.epub", "book")).toBe(4);
    expect(await put("run.sh", "book")).toBe(415);
    expect(await put(".epub", "book")).toBe(415);
    expect(await put("A Book.epub", "book", { size: 3 })).toBe(400);
    expect(await put("A Book.epub", "book", { who: READER })).toBe(404);
    expect(await kept()).toEqual(["A Book.epub", "up.epub"]);
    expect(await readFile(join(root, "copies/A Book.epub"), "utf8")).toBe("book");
  });

  it("takes a big one in parts, and goes on from where it stopped", async () => {
    expect(await put("Big.cbz", "abc", { size: 9 })).toBe(3);
    // The phone started again, or lost count.
    expect(await put("Big.cbz", "abc", { size: 9 })).toBe(3);
    expect(await put("Big.cbz", "ghi", { size: 9, from: 6 })).toBe(3);
    expect(await kept()).not.toContain("Big.cbz");
    expect(await put("Big.cbz", "def", { size: 9, from: 3 })).toBe(6);
    expect(await put("Big.cbz", "ghi", { size: 9, from: 6 })).toBe(9);
    expect(await readFile(join(root, "copies/Big.cbz"), "utf8")).toBe("abcdefghi");
  });
});

describe("the program", () => {
  it("connects with a code, tells the website where it is, and lends", async () => {
    const heard = [];
    const site = createServer(async (request, response) => {
      let body = "";
      for await (const chunk of request) body += chunk;
      const what = request.url.split("/").pop();
      heard.push([what, JSON.parse(body)]);
      const answers = { connect: { id: "x", secret: "y" }, on: { connected: true }, ticket: { ticket: { for: "owner" } } };
      response.end(JSON.stringify(answers[what]));
    });
    await new Promise((done) => site.listen(0, "127.0.0.1", done));
    const port = 20_000 + Math.floor(Math.random() * 20_000);
    const program = spawn(process.execPath, [join(import.meta.dirname, "server.mjs")], {
      env: { ...process.env, BOOKWORMS_SITE: `http://127.0.0.1:${site.address().port}`, BOOKWORMS_DATA: join(root, "data"), PORT: String(port), CODE: "ABCD2345", NAME: "Den",
        BOOK_FOLDERS: join(root, "books"), ADDRESS: "Books.Example.com", NO_PROXY: "127.0.0.1", NODE_USE_ENV_PROXY: "" },
    });
    try {
      await expect.poll(() => heard.map(([what]) => what), { timeout: 10_000 }).toEqual(["connect", "on"]);
      expect(heard[0][1]).toEqual({ code: "ABCD2345", name: "Den" });
      expect(heard[1][1]).toMatchObject({ id: "x", secret: "y", address: "https://books.example.com" });
      const list = await fetch(`http://127.0.0.1:${port}/books`, { headers: { Authorization: `Bearer ${"a".repeat(64)}` } });
      expect((await list.json()).books).toHaveLength(4);
      const page = `http://127.0.0.1:${port + 1}`;
      expect(await (await fetch(page)).text()).toContain("4 books");
      // A page somewhere on the web can't change the folders.
      expect((await fetch(`${page}/save`, { method: "POST", body: "folders=/", headers: { Origin: "https://elsewhere.example" } })).status).toBe(403);
      expect((await fetch(`${page}/save`, { method: "POST", body: "folders=/nowhere", headers: { Origin: page } }).then((r) => r.text()))).toContain("no folder at /nowhere");
    } finally {
      program.kill();
      site.close();
    }
  }, 20_000);

  it("takes only a plain https address", () => {
    expect(webAddress("books.example.com")).toBe("https://books.example.com");
    for (const no of ["http://books.example.com", "https://me:pw@books.example.com", "https://books.example.com/shelf", ""]) expect(webAddress(no)).toBeNull();
  });
});
