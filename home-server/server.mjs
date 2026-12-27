#!/usr/bin/env node
// Book Worms at home: keeps a member's books on their own computer, hands them to their own phone,
// and to a clubmate who borrowed one. Needs Node 20 or newer and nothing else. See README.md.
import { spawn } from "node:child_process";
import { chmod, mkdir, readFile, rename, stat, writeFile } from "node:fs/promises";
import { createServer } from "node:http";
import { homedir, hostname, networkInterfaces, platform } from "node:os";
import { delimiter, join } from "node:path";
import { findBooks } from "./books.mjs";
import { lendingDesk } from "./lend.mjs";
import { setupPage, webAddress } from "./setup-page.mjs";

const env = process.env;
// cloudflared may sit in this folder, so nobody has to install it.
env.PATH = [import.meta.dirname, env.PATH].filter(Boolean).join(delimiter);
const SITE = (env.BOOKWORMS_SITE ?? "https://bookworms.live").replace(/\/$/, "");
const PORT = Number(env.PORT ?? 13380);
const SETUP_PORT = Number(env.SETUP_PORT ?? PORT + 1);
const HOME = env.BOOKWORMS_DATA ?? join(homedir(), ".book-worms-at-home");
const STATE = join(HOME, "state.json");
const COPIES = join(HOME, "From iCloud");
/** Where a Mac keeps the app's own iCloud folder, when it's signed in to the same iCloud. */
const ICLOUD = join(homedir(), "Library/Mobile Documents/iCloud~com~connoraleks~aurora/Documents");
const isFolder = async (path) => (await stat(path).catch(() => null))?.isDirectory() ?? false;

const state = { id: null, secret: null, name: hostname().replace(/\.(local|lan|home)$/, "").slice(0, 60), folders: [], reach: "home", address: "", known: {} };
let shelf = { books: new Map(), readsICloud: false };
let tunnel = null;
let tunnelAddress = null;
let looking = null;

async function save() {
  await mkdir(HOME, { recursive: true, mode: 0o700 });
  await writeFile(`${STATE}.new`, JSON.stringify(state), { mode: 0o600 });
  await rename(`${STATE}.new`, STATE);
  await chmod(STATE, 0o600).catch(() => {});
}

// The website --------------------------------------------------------------------------------

async function site(what, body) {
  const answer = await fetch(`${SITE}/api/v1/home-server/${what}`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body),
    signal: AbortSignal.timeout(15_000),
  });
  if (!answer.ok) throw Object.assign(new Error(`The website answered ${answer.status}`), { status: answer.status });
  return answer.json();
}

function addressAtHome() {
  // A container only knows its own network's address.
  if (env.HOME_ADDRESS) return env.HOME_ADDRESS.replace(/\/$/, "");
  const all = Object.values(networkInterfaces()).flat();
  const mine = all.find((a) => a?.family === "IPv4" && !a.internal && /^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)/.test(a.address));
  return mine ? `http://${mine.address}:${PORT}` : null;
}

const openAddress = () => (state.reach === "tunnel" ? tunnelAddress : state.reach === "address" ? state.address || null : null);

/** Tells the website this computer is on and where. A computer its owner disconnected forgets who it was. */
async function report() {
  if (!state.id) return;
  try {
    const { connected } = await site("on", { id: state.id, secret: state.secret, address: openAddress(), homeAddress: addressAtHome() });
    if (!connected) {
      state.id = state.secret = null;
      await save();
      console.log("Your account disconnected this computer. Open the setup page to connect it again.");
    }
  } catch (error) {
    console.log(`Couldn't reach ${SITE}: ${error.message}`);
  }
}

// The books ----------------------------------------------------------------------------------

function look() {
  looking ??= (async () => {
    const readsICloud = platform() === "darwin" && (await isFolder(ICLOUD));
    const own = state.folders.filter((path) => path !== ICLOUD).map((path) => ({ path, copies: false }));
    // The owner's iCloud books: this Mac's own folder of them, or the ones the phone sent here.
    const copies = { path: readsICloud ? ICLOUD : COPIES, copies: true };
    const found = await findBooks([copies, ...own], state.secret ?? "none", state.known);
    state.known = found.known;
    shelf = { books: found.books, readsICloud };
    await save();
    console.log(`${found.books.size} books found.`);
  })().finally(() => { looking = null; });
  return looking;
}

// A way in from outside ------------------------------------------------------------------------

function openTunnel() {
  tunnel?.kill();
  tunnel = tunnelAddress = null;
  if (state.reach !== "tunnel") return;
  const mine = spawn("cloudflared", ["tunnel", "--no-autoupdate", "--url", `http://127.0.0.1:${PORT}`], { stdio: ["ignore", "ignore", "pipe"] });
  tunnel = mine;
  mine.stderr.on("data", (data) => {
    const found = /https:\/\/[a-z0-9-]+\.trycloudflare\.com/.exec(String(data))?.[0];
    if (found && tunnel === mine && found !== tunnelAddress) {
      tunnelAddress = found;
      console.log(`Your club can reach it at ${found}`);
      void report();
    }
  });
  const ended = (why) => {
    if (tunnel !== mine) return;
    tunnel = tunnelAddress = null;
    console.log(why);
    void report();
    setTimeout(() => { if (!tunnel) openTunnel(); }, 60_000).unref();
  };
  mine.on("error", () => ended("cloudflared isn't here, so only phones on this Wi-Fi can reach your books. Put it in this folder (README.md says how)."));
  mine.on("exit", () => ended("The way in from outside closed. Trying again in a minute."));
}

// The setup page: this computer only -------------------------------------------------------------

async function setup(request, response) {
  // A page on the web can point its own name at this computer, or post a form here.
  const isHere = [`localhost:${SETUP_PORT}`, `127.0.0.1:${SETUP_PORT}`].includes(request.headers.host);
  const origin = request.headers.origin;
  const fromHere = !origin || [`http://localhost:${SETUP_PORT}`, `http://127.0.0.1:${SETUP_PORT}`].includes(origin);
  if (!isHere || !fromHere || (request.method === "POST" && !origin)) return void response.writeHead(403).end();
  let message = "";
  if (request.method === "POST") {
    let body = "";
    for await (const chunk of request) if ((body += chunk).length > 20_000) return void response.writeHead(413).end();
    message = request.url === "/save" ? await saveSetup(new URLSearchParams(body)) : (await look(), "Done.");
  }
  const page = setupPage({ ...state, connected: !!state.id, count: shelf.books.size, isOpen: openAddress(), suggestions: [join(homedir(), "Books")] }, message);
  response.writeHead(200, { "Content-Type": "text/html; charset=utf-8", "Content-Security-Policy": "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'" });
  response.end(page);
}

async function saveSetup(form) {
  const folders = String(form.get("folders") ?? "").split("\n").map((f) => f.trim()).filter(Boolean);
  const missing = [];
  for (const folder of folders) if (!(await isFolder(folder))) missing.push(folder);
  if (missing.length) return `There's no folder at ${missing.join(" or ")}. Check it and try again.`;
  const reach = ["tunnel", "address"].includes(form.get("reach")) ? form.get("reach") : "home";
  const typed = String(form.get("address") ?? "").trim();
  const address = typed ? webAddress(typed) : "";
  if (address === null || (reach === "address" && !address)) return "The web address has to look like https://books.example.com.";
  Object.assign(state, { folders, reach, address });
  if (!state.id) {
    const problem = await connect(String(form.get("code") ?? ""), String(form.get("name") ?? "").trim() || state.name);
    if (problem) return problem;
  }
  await save();
  openTunnel();
  await look();
  await report();
  return "Saved.";
}

async function connect(code, name) {
  try {
    const { id, secret } = await site("connect", { code, name });
    Object.assign(state, { id, secret, name });
    return null;
  } catch (error) {
    return error.status === 404 ? "That code isn't right, or it ran out. Get a new one in the app." : `Couldn't connect: ${error.message}. Try again.`;
  }
}

async function start() {
  Object.assign(state, JSON.parse(await readFile(STATE, "utf8").catch(() => "{}")));
  // For Docker, where there is no page to open.
  if (env.BOOK_FOLDERS) state.folders = env.BOOK_FOLDERS.split(":").filter(Boolean);
  if (env.ADDRESS) Object.assign(state, { reach: "address", address: webAddress(env.ADDRESS) ?? "" });
  if (!state.id && env.CODE) {
    const problem = await connect(env.CODE, env.NAME ?? state.name);
    if (problem) console.log(problem);
  }

  const desk = lendingDesk({
    ask: (ticket) => (state.id ? site("ticket", { id: state.id, secret: state.secret, ticket }).then((a) => a.ticket) : null),
    shelf: () => shelf,
    // A Mac that sees the iCloud folder has no use for copies of it.
    copiesTo: () => (shelf.readsICloud ? null : COPIES),
    copied: () => setTimeout(look, 2_000).unref(),
  });
  // An hour, for a big book sent from a phone over a slow line.
  createServer({ requestTimeout: 60 * 60_000 }, desk).listen(PORT);
  if (!env.NO_SETUP_PAGE) createServer((q, a) => setup(q, a).catch(() => a.headersSent ? a.destroy() : a.writeHead(500).end())).listen(SETUP_PORT, "127.0.0.1");
  openTunnel();
  await look();
  await report();
  setInterval(report, 5 * 60_000);
  setInterval(look, 30 * 60_000);

  const page = `http://localhost:${SETUP_PORT}`;
  if (!env.NO_SETUP_PAGE) console.log(`Setup page: ${page}`);
  if (!state.id && !env.NO_SETUP_PAGE) {
    const [open, ...args] = platform() === "darwin" ? ["open", page] : platform() === "win32" ? ["cmd", "/c", "start", page] : ["xdg-open", page];
    spawn(open, args, { stdio: "ignore" }).on("error", () => {});
  }
}

process.on("exit", () => tunnel?.kill());
for (const signal of ["SIGINT", "SIGTERM"]) process.on(signal, () => process.exit());
await start();
