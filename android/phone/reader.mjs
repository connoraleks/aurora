// Makes one reader on the local Supabase for the phone tests (android/phone-test.sh): signed up, with
// a password, a picture, the Rainy window theme and a book on each shelf. Prints what the tests are
// told, as Gradle properties.
import { randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";

const { API_URL: api, PUBLISHABLE_KEY: publishable, SECRET_KEY: key } = process.env;
if (!api || !publishable || !key) throw new Error("API_URL, PUBLISHABLE_KEY and SECRET_KEY are not set. Run android/phone-test.sh.");

async function ask(path, method, body, headers = {}) {
  const picture = body instanceof Buffer;
  const answer = await fetch(`${api}${path}`, {
    method,
    headers: { apikey: key, "Content-Type": picture ? "image/png" : "application/json", ...headers },
    body: picture ? body : JSON.stringify(body),
  });
  if (!answer.ok) throw new Error(`${method} ${path}: ${answer.status} ${await answer.text()}`);
  const text = await answer.text();
  return text ? JSON.parse(text) : null;
}
const add = (table, rows) => ask(`/rest/v1/${table}`, "POST", rows, { Prefer: "return=representation" });

const username = `t_${randomUUID().replaceAll("-", "").slice(0, 16)}`;
const email = `${username}@example.com`;
const password = randomUUID();
const now = new Date().toISOString();

const { id } = await ask("/auth/v1/admin/users", "POST", {
  email, password, email_confirm: true, user_metadata: { full_name: "Phone Reader", has_password: true },
});
await ask(`/storage/v1/object/avatars/${id}/phone.png`, "POST", readFileSync(new URL("../../public/icons/icon-192.png", import.meta.url)));
await ask(`/rest/v1/profiles?id=eq.${id}`, "PATCH", {
  username, display_name: "Phone Reader", onboarded_at: now, avatar_url: `${api}/storage/v1/object/public/avatars/${id}/phone.png`,
});
await add("signup_answers", { user_id: id, make_it_yours_seen_at: now });
await add("profile_pages", { user_id: id, backdrop: "rain", accent: "sky", heading_font: "sans" });

const books = await add("books", [
  { title: "Piranesi", authors: ["Susanna Clarke"], page_count: 272 },
  { title: "Emma", authors: ["Jane Austen"], page_count: 474 },
  { title: "Middlemarch", authors: ["George Eliot"], page_count: 880 },
  { title: "Dracula", authors: ["Bram Stoker"], page_count: 418 },
  { title: "Ulysses", authors: ["James Joyce"], page_count: 730 },
].map((book) => ({ ...book, created_by: id })));
const own = (title, copy) => ({
  user_id: id, book_id: books.find((book) => book.title === title).id,
  progress_percent: 0, rating: null, started_on: null, finished_on: null, ...copy,
});
await add("user_books", [
  // Percents are never rounded up: 41, not 42.
  own("Piranesi", { status: "reading", progress_percent: 41.86, started_on: "2026-12-01" }),
  own("Emma", { status: "reading", progress_percent: 0.4, started_on: "2026-12-02" }),
  own("Middlemarch", { status: "finished", progress_percent: 100, rating: 9, started_on: "2026-10-01", finished_on: "2026-11-20" }),
  own("Dracula", { status: "want_to_read" }),
  own("Ulysses", { status: "did_not_finish", progress_percent: 12 }),
]);

const args = { email, password, userId: id, key: publishable };
console.log(Object.entries(args).map(([name, value]) => `-Pandroid.testInstrumentationRunnerArguments.${name}=${value}`).join(" "));
