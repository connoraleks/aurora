// Draws the made-up player screens the phone tests read (src/main/assets/player), and has the
// website's own reader (src/lib/ocr.ts) read each of them: it stops when one isn't read as it was
// drawn. MainPathTest expects the same of the app. Run it when the reader or a picture changes:
// node android/phone/player-pictures.mjs
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright";
import { build } from "vite";

const root = fileURLToPath(new URL("../..", import.meta.url));
const to = (name) => join(root, "android/phone/src/main/assets/player", `${name}.png`);

const player = ({ chapter, into, left, book, speed, ink, page }) => `<style>
  * { box-sizing: border-box; margin: 0 }
  body { width: 360px; height: 800px; background: ${page}; color: ${ink}; font: 14px Roboto, "Noto Sans", Arial, sans-serif; padding: 0 20px }
  .row { display: flex; justify-content: space-between; align-items: center }
  .cover { width: 280px; height: 280px; margin: 64px auto 36px; border-radius: 10px; background: linear-gradient(160deg, #1f4a63 55%, #c98a3a 55%) }
  .chapter { font-size: 18px; font-weight: 700; text-align: center }
  .bar { height: 4px; border-radius: 2px; margin: 34px 0 12px; background: linear-gradient(90deg, #f7991c 38%, #8a8f94 38%) }
  .play { width: 64px; height: 64px; border-radius: 50%; background: ${ink} }
  .small { font-size: 12px }
  .small b { font-size: 18px }
</style>
<div class="row" style="padding-top: 14px"><b>9:41</b><b>87%</b></div>
<div class="cover"></div>
<p class="chapter">${chapter}</p>
<div class="bar"></div>
<div class="row"><span>${into}</span><b>${book} left</b><span>- ${left}</span></div>
<div class="row" style="margin: 44px 60px"><b>30</b><div class="play"></div><b>30</b></div>
<div class="row small"><span><b>${speed}x</b><br>Speed</span><span>Car mode</span><span>Timer</span><span>Add a clip</span></div>`;

const dark = { ink: "#f2f4f5", page: "linear-gradient(#27424f, #0f1a20)" };
const light = { ink: "#16181a", page: "#fbfaf7" };
const none = { chapterTitle: null, chapterIndex: null, chapterElapsed: null, chapterLeft: null, bookLeft: null, speed: null };
/** Each picture, and what has to be read from it. */
const PICTURES = {
  dark: [player({ ...dark, chapter: "Chapter 12", into: "14:03", left: "22:09", book: "8h 7m", speed: "1.0" }),
    { ...none, chapterTitle: "Chapter 12", chapterElapsed: 843, chapterLeft: 1329, bookLeft: 29220, speed: 1 }],
  light: [player({ ...light, chapter: "Chapter 3", into: "02:06", left: "31:40", book: "11h 25m", speed: "1.0" }),
    { ...none, chapterTitle: "Chapter 3", chapterElapsed: 126, chapterLeft: 1900, bookLeft: 41100, speed: 1 }],
  long: [player({ ...dark, chapter: "Chapter 27: The Long Night in Which Nobody at the Harbor Slept", into: "09:58", left: "17:22", book: "3h 14m", speed: "1.0" }),
    { ...none, chapterTitle: "Chapter 27: The Long Night in Which", chapterElapsed: 598, chapterLeft: 1042, bookLeft: 11640, speed: 1 }],
  fast: [player({ ...dark, chapter: "Epilogue", into: "01:15", left: "06:30", book: "4h 20m", speed: "1.5" }),
    { ...none, chapterTitle: "Epilogue", chapterElapsed: 75, chapterLeft: 390, bookLeft: 15600, speed: 1.5 }],
  nothing: [`<body style="background: #fff; font: 22px Georgia, serif; padding: 60px 30px">Milk, eggs, a loaf of bread and something for the garden.`, none],
};

const work = mkdtempSync(join(tmpdir(), "player-pictures-"));
const browser = await chromium.launch();
try {
  // The website's reader, for a page of its own.
  const entry = join(work, "entry.ts");
  writeFileSync(entry, `import { recognizeScreenshot } from "@/lib/ocr"; import { readPlayerText } from "@/domain/player-screenshot";
    Object.assign(window, { readPicture: async (url: string) => { const text = await recognizeScreenshot(await (await fetch(url)).blob()); return { text, reading: readPlayerText(text) }; } });`);
  const [{ output }] = await build({
    root, configFile: false, logLevel: "error", resolve: { alias: { "@": join(root, "src") } },
    build: { write: false, minify: false, lib: { entry, formats: ["iife"], name: "reader" } },
  });
  // What the website gets from a CDN, from the packages here. The English model is the same package's.
  execFileSync("npm", ["pack", "--silent", "@tesseract.js-data/eng@1.0.0"], { cwd: work });
  execFileSync("tar", ["xzf", "tesseract.js-data-eng-1.0.0.tgz"], { cwd: work });
  const page = await browser.newPage({ viewport: { width: 360, height: 800 }, deviceScaleFactor: 3 });
  await page.route("https://cdn.jsdelivr.net/npm/**", (route) => {
    const [, name, path] = /\/npm\/((?:@[^/]+\/)?[^@/]+)(?:@[^/]+)?\/(.+)$/.exec(route.request().url());
    route.fulfill({ path: name.startsWith("@") ? join(work, "package", path) : join(root, "node_modules", name, path), headers: { "Access-Control-Allow-Origin": "*" } });
  });
  for (const [name, [html, drawn]] of Object.entries(PICTURES)) {
    await page.goto("about:blank");
    await page.setContent(html);
    const picture = await page.screenshot({ path: to(name) });
    await page.route("https://pictures.example/**", (route) => route.fulfill(route.request().url().endsWith(".png") ? { body: picture, contentType: "image/png" } : { body: "", contentType: "text/html" }));
    await page.goto("https://pictures.example/");
    await page.addScriptTag({ content: output[0].code });
    const { text, reading } = await page.evaluate(() => window.readPicture("/it.png"));
    if (JSON.stringify(reading) !== JSON.stringify(drawn)) throw new Error(`${name} was read as ${JSON.stringify(reading)}, not ${JSON.stringify(drawn)}, from:\n${text}`);
    console.log(`${name}: ${readFileSync(to(name)).length >> 10} KB, read as it was drawn`);
  }
} finally {
  await browser.close();
  rmSync(work, { recursive: true });
}
