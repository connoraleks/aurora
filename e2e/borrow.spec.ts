import type { Page } from "@playwright/test";
import { randomUUID } from "node:crypto";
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

/** Their phone put the book in their iCloud, and says where. */
const share = (phone: Awaited<ReturnType<typeof asPhone>>, clubId: string, bookId: string, address: string) =>
  phone("share_book_file", { p_club: clubId, p_key: randomUUID(), p_url: address, p_book: bookId, p_format: "ebook" });

/**
 * The whole way round: one copy, and two clubmates who want it. The files are in the owner's iCloud,
 * which only the iPhone app reaches, so the phones' part is what they ask the database.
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

  // Nothing about borrowing until someone shares a book: only the iPhone app can.
  await sage.page.goto(`${club}/library`);
  await expect(sage.page.getByRole("heading", { name: "Free for everyone" })).toBeVisible();
  await expect(sage.page.getByRole("heading", { name: "To borrow" })).toHaveCount(0);

  const address = "https://www.icloud.com/share/0abCdEfGhIjKlMnOpQrSt";
  await share(phone, clubId, bookId, address);

  const shelf = `${club}/library?book=${bookId}`;
  await sage.page.reload();
  await expect(sage.page.getByRole("heading", { name: "To borrow" })).toBeVisible();
  await sage.page.getByRole("link", { name: /The Salt Road.*Borrow/ }).click();
  await expect(borrowed(sage.page, /Free to open/)).toBeVisible();

  // Sage opens it on their phone, which is told where it is.
  const [{ id: file }] = (await sagesPhone<{ files: { id: string }[] }>("club_book_files", { p_club: clubId })).files;
  const [sagesDevice, robinsDevice] = [randomUUID(), randomUUID()];
  type Opened = { open: boolean; why?: string; url?: string | null };
  const opened = await sagesPhone<Opened>("open_book_file", { p_file: file, p_phone: sagesDevice });
  expect(opened).toMatchObject({ open: true, url: address });

  // Nobody else can open it meanwhile, and they see who has it.
  await ash.page.goto(shelf);
  await expect(borrowed(ash.page, "Sage Tester has this open")).toBeVisible();

  // Robin opens their own: Sage's closes the next time it says it's open.
  expect((await phone<Opened>("open_book_file", { p_file: file, p_phone: robinsDevice })).open).toBe(true);
  expect(await sagesPhone<Opened>("keep_book_open", { p_file: file, p_phone: sagesDevice })).toMatchObject({ open: false, why: "owner" });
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

  // Sage lets nobody see their reading: the club sees that it's open, and not who has it.
  await sagesPhone("open_book_file", { p_file: file, p_phone: sagesDevice });
  await sage.page.goto("/settings#privacy");
  await sage.page.getByRole("radiogroup", { name: "Who can see my reading" }).getByRole("radio", { name: "Only me" }).click();
  await expect(async () => {
    await ash.page.reload();
    await expect(borrowed(ash.page, "Someone has this open")).toBeVisible({ timeout: 2_000 });
  }).toPass();

  // Robin ends it in Settings.
  await owner.page.goto("/settings");
  await expect(owner.page.getByText("Ebook · Early Birds")).toBeVisible();
  await owner.page.getByRole("button", { name: "Stop sharing The Salt Road" }).click();
  await owner.page.getByRole("alertdialog").getByRole("button", { name: "Stop sharing" }).click();
  await expect(owner.page.getByText("Books you share")).toHaveCount(0);
  expect(await sagesPhone<Opened>("keep_book_open", { p_file: file, p_phone: sagesDevice })).toMatchObject({ open: false, why: "not_shared" });
});

test("everyone who shares a book adds a copy for the club", async ({ reader }) => {
  test.setTimeout(90_000);
  const [owner, sage, ash] = await Promise.all([reader("Robin Tester"), reader("Sage Tester"), reader("Ash Tester")]);
  const club = await startClub(owner.page, "Night Owls");
  const clubId = club.split("/").pop()!;
  await joinByLink(owner.page, club, sage.page);
  await joinByLink(owner.page, club, ash.page);
  await addToLibrary(owner.page, "The Salt Road");
  const bookId = new URL(owner.page.url()).pathname.split("/").pop()!;
  const [robins, sages, ashes] = await Promise.all([asPhone(owner), asPhone(sage), asPhone(ash)]);
  await addToLibrary(sage.page, "The Salt Road");
  const [robinsAddress, sagesAddress] = ["https://www.icloud.com/share/0abCdEfGhIjKlMnOpQrSt", "https://www.icloud.com/share/0zYxWvUtSrQpOnMlKjIhG"];
  await share(robins, clubId, bookId, robinsAddress);
  await share(sages, clubId, bookId, sagesAddress);

  const shelf = `${club}/library?book=${bookId}`;
  await ash.page.goto(shelf);
  await expect(borrowed(ash.page, "From Sage Tester and Robin Tester · 2 of 2 copies free")).toBeVisible();

  // Robin reads their own, so Ash gets Sage's, whichever was asked for.
  const { files } = await ashes<{ files: { id: string; owner_id: string }[] }>("club_book_files", { p_club: clubId });
  const { files: seenByRobin } = await robins<{ files: { id: string; requests: unknown[] | null }[] }>("club_book_files", { p_club: clubId });
  const robinsFile = seenByRobin.find((f) => f.requests)!.id;
  expect(files.map((f) => f.id)).toContain(robinsFile);
  await robins("open_book_file", { p_file: robinsFile, p_phone: randomUUID() });
  expect(await ashes("open_book_file", { p_file: robinsFile, p_phone: randomUUID() })).toMatchObject({ open: true, url: sagesAddress, owner: "Sage Tester" });
  await ash.page.reload();
  await expect(borrowed(ash.page, /You have this open/)).toBeVisible();
  await expect(borrowed(ash.page, "Robin Tester has this open")).toBeVisible();

  // Robin stops, and the club has one copy again.
  await owner.page.goto(shelf);
  await expect(borrowed(owner.page, /From you and Sage Tester/)).toBeVisible();
  await robins("stop_sharing_file", { p_file: robinsFile, p_club: null });
  await owner.page.reload();
  await expect(borrowed(owner.page, "From Sage Tester · Ash Tester has this open")).toBeVisible();
});
