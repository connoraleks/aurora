import type { Page } from "@playwright/test";
import { spawn, type ChildProcess } from "node:child_process";
import { randomUUID } from "node:crypto";
import { mkdtemp, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { addToLibrary, expect, joinByLink, startClub, test, type Reader } from "./readers";

/** What the iPhone app asks the database, as this reader. */
async function asPhone({ email, password }: Pick<Reader, "email" | "password">) {
  const api = process.env.NEXT_PUBLIC_SUPABASE_URL!;
  const headers = { apikey: process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY!, "Content-Type": "application/json" };
  const answer = await fetch(`${api}/auth/v1/token?grant_type=password`, { method: "POST", headers, body: JSON.stringify({ email, password }) });
  const { access_token } = (await answer.json()) as { access_token: string };
  return async <T>(name: string, args: Record<string, unknown> = {}): Promise<T> => {
    const response = await fetch(`${api}/rest/v1/rpc/${name}`, { method: "POST", headers: { ...headers, Authorization: `Bearer ${access_token}` }, body: JSON.stringify(args) });
    const text = await response.text();
    expect(response.ok, `${name}: ${text}`).toBe(true);
    return (text ? JSON.parse(text) : null) as T;
  };
}

const borrowed = (page: Page, says: RegExp | string) => page.getByRole("listitem").filter({ hasText: "Ebook" }).getByText(says);

/**
 * The whole way round, with the real program from home-server/ on this machine: one copy, two
 * clubmates who want it, and a phone reading straight from the owner's computer. The phones' part
 * is asked the way the app asks it.
 */
test("one copy of a book file is one open book, and its owner comes first", async ({ reader }) => {
  test.setTimeout(90_000);
  const [owner, sage, ash] = await Promise.all([reader("Robin Tester"), reader("Sage Tester"), reader("Ash Tester")]);
  const club = await startClub(owner.page, "Early Birds");
  const clubId = club.split("/").pop()!;
  await joinByLink(owner.page, club, sage.page);
  await joinByLink(owner.page, club, ash.page);
  await addToLibrary(owner.page, "The Salt Road");
  const bookId = new URL(owner.page.url()).pathname.split("/").pop()!;
  const [phone, sagesPhone] = await Promise.all([asPhone(owner), asPhone(sage)]);

  const home = await mkdtemp(join(tmpdir(), "at-home-"));
  const port = 20_000 + Math.floor(Math.random() * 20_000);
  let program: ChildProcess | undefined;
  try {
    // The owner types the phone's code on their computer, and it finds their book.
    await writeFile(join(home, "The Salt Road.epub"), "every word of it");
    const code = await phone<string>("start_book_server_code");
    program = spawn(process.execPath, ["home-server/server.mjs"], {
      stdio: "ignore",
      env: { ...process.env, BOOKWORMS_SITE: "http://localhost:3000", BOOKWORMS_DATA: join(home, "data"), PORT: String(port), NO_SETUP_PAGE: "1", CODE: code, NAME: "Study", BOOK_FOLDERS: home, ADDRESS: "books.example.com" },
    });
    type Lending = { servers: { id: string; reaches_out: boolean }[] };
    await expect.poll(async () => (await phone<Lending>("my_book_lending")).servers, { timeout: 15_000 }).toEqual([expect.objectContaining({ name: "Study", reaches_out: true })]);
    const server = (await phone<Lending>("my_book_lending")).servers[0].id;
    const ask = (path: string, ticket: string) => fetch(`http://127.0.0.1:${port}${path}`, { headers: { Authorization: `Bearer ${ticket}` } });
    const mine = await phone<{ ticket: string }>("my_book_server_ticket", { p_server: server });
    const { books } = (await (await ask("/books", mine.ticket)).json()) as { books: { key: string; title: string }[] };
    expect(books.map((b) => b.title)).toEqual(["The Salt Road"]);
    await phone("share_book_file", { p_club: clubId, p_server: server, p_file: books[0].key, p_book: bookId, p_format: "ebook", p_copies: 1 });

    const shelf = `${club}/library?book=${bookId}`;
    await sage.page.goto(`${club}/library`);
    await sage.page.getByRole("link", { name: /The Salt Road.*Borrow/ }).click();
    await expect(borrowed(sage.page, /Free to open/)).toBeVisible();

    // Sage opens it on their phone, which reads any part of it from that computer with a ticket for this book alone.
    const [{ id: file }] = (await sagesPhone<{ files: { id: string }[] }>("club_book_files", { p_club: clubId })).files;
    const [sagesDevice, robinsDevice] = [randomUUID(), randomUUID()];
    type Opened = { open: boolean; why?: string; way_in?: { ticket: string; address: string } | null };
    const opened = await sagesPhone<Opened>("open_book_file", { p_file: file, p_phone: sagesDevice });
    const { ticket, address } = opened.way_in!;
    expect(address).toBe("https://books.example.com");
    expect((await ask("/books", ticket)).status).not.toBe(200);
    expect((await ask("/books/borrowed/1", "0".repeat(64))).status).not.toBe(200);
    expect(await (await ask("/books/borrowed/1", ticket)).text()).toBe("every word of it");
    const part = await fetch(`http://127.0.0.1:${port}/books/borrowed/1`, { headers: { Authorization: `Bearer ${ticket}`, Range: "bytes=6-9" } });
    expect([part.status, await part.text()]).toEqual([206, "word"]);

    // Nobody else can open it meanwhile, and they see who has it.
    await ash.page.goto(shelf);
    await expect(borrowed(ash.page, "Sage Tester has this open")).toBeVisible();

    // Robin opens their own: Sage's closes, and that computer stops answering them.
    expect((await phone<Opened>("open_book_file", { p_file: file, p_phone: robinsDevice })).open).toBe(true);
    expect(await sagesPhone<Opened>("keep_book_open", { p_file: file, p_phone: sagesDevice })).toMatchObject({ open: false, why: "owner" });
    await expect.poll(async () => (await ask("/books/borrowed/1", ticket)).status, { timeout: 20_000 }).toBe(401);
    await sage.page.goto(shelf);
    await expect(borrowed(sage.page, "Robin Tester has this open")).toBeVisible();

    // Sage asks for three days offline. Robin hears of it, and says yes knowing what it costs.
    await sage.page.getByRole("button", { name: "Ask Robin Tester to take it offline" }).click();
    await expect(borrowed(sage.page, "You asked Robin Tester for 3 days")).toBeVisible();
    await owner.page.goto("/notifications");
    await owner.page.getByRole("link", { name: /Sage Tester asks to borrow The Salt Road for 3 days/ }).click();
    await expect(owner.page.getByText("you can't open it yourself while Sage Tester has it")).toBeVisible();
    await owner.page.getByRole("button", { name: "Yes, 3 days for Sage Tester" }).click();
    await expect(owner.page.getByText("asks to borrow")).toHaveCount(0);
    await phone("close_book_file", { p_file: file, p_phone: robinsDevice });
    expect((await sagesPhone<Opened>("take_book_offline", { p_file: file, p_phone: sagesDevice })).open).toBe(true);

    // Now it's out for Robin too, who can ask for it back. It's free once Sage's phone says it's gone.
    expect(await phone<Opened>("open_book_file", { p_file: file, p_phone: robinsDevice })).toMatchObject({ open: false, why: "offline" });
    await owner.page.goto(shelf);
    await owner.page.getByRole("button", { name: "Ask for it back from Sage Tester" }).click();
    await expect(borrowed(owner.page, /asked back/).first()).toBeVisible();
    await sagesPhone("return_book_file", { p_file: file, p_phone: sagesDevice });
    await ash.page.reload();
    await expect(borrowed(ash.page, /Free to open/)).toBeVisible();
  } finally {
    program?.kill();
    await rm(home, { recursive: true, force: true });
  }
});
