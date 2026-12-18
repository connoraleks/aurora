// Draws the iPhone app's icons (Settings → Appearance → App icon), the small pictures the
// picker shows, and the website's icons. Run `node scripts/app-icons.mjs` from the repo root;
// it rewrites ios/Aurora/Resources/Assets.xcassets/AppIcon*.appiconset and
// AppIconPreview-*.imageset, plus src/app/favicon.ico, src/app/apple-icon.png and
// public/icons/*. The first icon, Shelf, is the app's own AppIcon (what a new install shows,
// and the website's icon); the rest are alternates. Night, the icon Book Worms launched
// with, has no drawing here: its picture is kept as it was and only its preview is made.
//
// The list here, `AppIconChoice` in ios/Aurora/Settings/AppIconChoice.swift and
// ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES in the Xcode project name the same icons;
// src/domain/app-icons.test.ts checks they agree.
import { mkdir, readFile, writeFile } from "node:fs/promises";
import { join } from "node:path";
import sharp from "sharp";

const ASSETS = "ios/Aurora/Resources/Assets.xcassets";
const SIZE = 1024;
const PREVIEW = 180;

const CREAM = "#f4ebd9";
const CREAM_LINE = "#cdb998";
const INK = "#211d18";

/** The open book of Night, the icon Book Worms launched with: two pages with four lines each, in a 1024 box. */
function book({ page = CREAM, line = CREAM_LINE, glow = "#fff4dc", glowOpacity = 0.35, dy = 0, scale = 1 } = {}) {
  const lines = (mirror) =>
    [0, 47, 94, 141]
      .map((y) => {
        const d = mirror
          ? `M556 ${553 + y} C 624 ${530 + y}, 714 ${540 + y}, 786 ${575 + y}`
          : `M238 ${575 + y} C 310 ${540 + y}, 400 ${530 + y}, 468 ${553 + y}`;
        return `<path d="${d}" fill="none" stroke="${line}" stroke-width="7" stroke-linecap="round"/>`;
      })
      .join("");
  const left = "M192 508 C 290 472, 404 456, 507 490 L507 748 C 404 716, 290 732, 192 770 Z";
  const right = "M832 508 C 734 472, 620 456, 517 490 L517 748 C 620 716, 734 732, 832 770 Z";
  const transform = `translate(${512 * (1 - scale)} ${620 * (1 - scale) + dy}) scale(${scale})`;
  return `<g transform="${transform}">
    ${glowOpacity > 0 ? `<g filter="url(#soft)" opacity="${glowOpacity}"><path d="${left}" fill="${glow}"/><path d="${right}" fill="${glow}"/></g>` : ""}
    <path d="${left}" fill="${page}"/><path d="${right}" fill="${page}"/>
    ${lines(false)}${lines(true)}
  </g>`;
}

const defs = `<defs>
  <filter id="soft" x="-30%" y="-30%" width="160%" height="160%"><feGaussianBlur stdDeviation="16"/></filter>
  <filter id="haze" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="90"/></filter>
  <filter id="band" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="38"/></filter>
</defs>`;

const svg = (body) => `<svg xmlns="http://www.w3.org/2000/svg" width="${SIZE}" height="${SIZE}" viewBox="0 0 ${SIZE} ${SIZE}">${defs}${body}</svg>`;

/** A scalloped seal edge: `bumps` half circles around a circle of radius `r`. */
function scallop(cx, cy, r, bumps) {
  let d = "";
  for (let i = 0; i < bumps; i++) {
    const a0 = (i / bumps) * Math.PI * 2;
    const a1 = ((i + 1) / bumps) * Math.PI * 2;
    const x0 = cx + r * Math.cos(a0);
    const y0 = cy + r * Math.sin(a0);
    const x1 = cx + r * Math.cos(a1);
    const y1 = cy + r * Math.sin(a1);
    const bump = (r * Math.PI) / bumps;
    d += `${i === 0 ? `M${x0.toFixed(1)} ${y0.toFixed(1)}` : ""}A${bump.toFixed(1)} ${bump.toFixed(1)} 0 0 1 ${x1.toFixed(1)} ${y1.toFixed(1)}`;
  }
  return `${d}Z`;
}

/** A book standing on a shelf, seen spine on. */
const spine = (x, w, h, fill, band, base = 700) =>
  `<rect x="${x}" y="${base - h}" width="${w}" height="${h}" rx="10" fill="${fill}"/>
   <rect x="${x + 12}" y="${base - h + 48}" width="${w - 24}" height="14" rx="7" fill="${band}" opacity="0.85"/>
   <rect x="${x + 12}" y="${base - 70}" width="${w - 24}" height="9" rx="4.5" fill="${band}" opacity="0.55"/>`;

/** A simple leaf, pointing up, about 90 tall around the origin. */
const leaf = (x, y, turn, fill, size = 1) =>
  `<g transform="translate(${x} ${y}) rotate(${turn}) scale(${size})">
    <path d="M0 -48 C 30 -28, 34 14, 0 48 C -34 14, -30 -28, 0 -48 Z" fill="${fill}"/>
    <path d="M0 -36 L0 62" stroke="${fill}" stroke-width="5" stroke-linecap="round"/>
  </g>`;

const snow = [
  [150, 170, 9], [300, 110, 6], [470, 190, 8], [640, 120, 10], [800, 200, 7], [900, 110, 6], [220, 320, 6], [560, 330, 5],
  [760, 360, 8], [110, 430, 7], [920, 400, 6], [380, 400, 7], [860, 560, 5], [140, 610, 6], [930, 720, 7], [100, 840, 6],
];

/**
 * Shelf, the app's own icon: books and a plant on a wooden shelf. `scale` shrinks the shelf
 * toward the middle and keeps the whole background, for the website's maskable icon (Android
 * crops to a circle that can be 80% of the square).
 */
function shelfArt(scale = 1) {
  const inset = (SIZE * (1 - scale)) / 2;
  return svg(`
      <rect width="1024" height="1024" fill="#1d1830"/>
      <g filter="url(#haze)">
        <ellipse cx="512" cy="430" rx="420" ry="260" fill="#6b4a3a" opacity="0.7"/>
        <ellipse cx="240" cy="240" rx="220" ry="180" fill="#3d4f6a" opacity="0.5"/>
      </g>
      <g transform="translate(${inset} ${inset}) scale(${scale})">
      <rect x="130" y="778" width="764" height="30" rx="15" fill="#000000" opacity="0.4" filter="url(#soft)"/>
      ${spine(150, 112, 392, "#7a1f2b", CREAM)}
      ${spine(270, 92, 330, "#1f5136", CREAM)}
      ${spine(370, 130, 436, CREAM, "#a24b26")}
      ${spine(508, 98, 356, "#24406b", CREAM)}
      <g transform="translate(724 700) rotate(-13)">${spine(-108, 104, 372, "#c9953f", INK, 0)}</g>
      <g transform="translate(812 700) scale(1.2)">
        <path d="M-52 -78 L52 -78 L40 0 L-40 0 Z" fill="#b5654a"/>
        <rect x="-60" y="-96" width="120" height="24" rx="8" fill="#c97a5c"/>
        <path d="M0 -96 C -6 -150, -52 -168, -72 -214 C -30 -208, -4 -176, 0 -136 C 6 -190, 40 -226, 86 -236 C 76 -186, 44 -150, 6 -128 Z" fill="#4f9a63"/>
      </g>
      <rect x="96" y="700" width="832" height="70" rx="11" fill="#c79a5b"/>
      <rect x="96" y="700" width="832" height="13" rx="6.5" fill="#d9b077"/>
      <rect x="96" y="759" width="832" height="11" rx="5.5" fill="#8a6232"/>
      </g>`);
}

/**
 * Every icon, in the picker's order: its name in the asset catalog and its drawing. The first
 * is the app's own icon. Night has no drawing: its picture is kept as it was.
 */
export const ICONS = [
  { id: "shelf", name: "Shelf", art: shelfArt() },
  { id: "night", name: "Night" },
  {
    id: "paper",
    name: "Paper",
    art: svg(`
      <rect width="1024" height="1024" fill="#f5f0e8"/>
      <ellipse cx="512" cy="512" rx="430" ry="400" fill="#ecdcc0" opacity="0.8" filter="url(#haze)"/>
      ${book({ page: INK, line: "#8b8073", glow: "#a24b26", glowOpacity: 0.14, scale: 1.06, dy: -108 })}`),
  },
  {
    id: "aurora",
    name: "Aurora",
    art: svg(`
      <rect width="1024" height="1024" fill="#0b1026"/>
      <g filter="url(#band)" fill="none" stroke-linecap="round">
        <path d="M-60 420 C 180 200, 380 380, 560 250 S 900 120, 1100 260" stroke="#3ee6a8" stroke-width="120" opacity="0.8"/>
        <path d="M-60 300 C 200 120, 420 260, 620 140 S 940 40, 1100 120" stroke="#39b8ff" stroke-width="90" opacity="0.65"/>
        <path d="M-60 520 C 220 360, 420 500, 640 380 S 920 300, 1100 400" stroke="#a66bff" stroke-width="90" opacity="0.6"/>
      </g>
      ${book({ glow: "#d8fff0", glowOpacity: 0.4 })}`),
  },
  {
    id: "bookplate",
    name: "Bookplate",
    art: svg(`
      <rect width="1024" height="1024" fill="#f5eedd"/>
      <ellipse cx="512" cy="512" rx="520" ry="520" fill="#eadfc6" opacity="0.6" filter="url(#haze)"/>
      <path d="${scallop(512, 512, 372, 28)}" fill="#7a1f2b"/>
      <circle cx="512" cy="512" r="318" fill="none" stroke="#f5eedd" stroke-width="7" opacity="0.9"/>
      <circle cx="512" cy="512" r="296" fill="none" stroke="#f5eedd" stroke-width="3" opacity="0.6"/>
      ${book({ page: "#f5eedd", line: "#c9a9a0", glowOpacity: 0, scale: 0.7, dy: -108 })}`),
  },
  {
    id: "bookworm",
    name: "Bookworm",
    art: svg(`
      <rect width="1024" height="1024" fill="#17402b"/>
      <g filter="url(#haze)">
        <ellipse cx="280" cy="260" rx="280" ry="220" fill="#2f7a4f" opacity="0.8"/>
        <ellipse cx="800" cy="330" rx="240" ry="200" fill="#8fbf5a" opacity="0.35"/>
      </g>
      <g transform="translate(226 60) scale(24.5)" fill="none" stroke="${CREAM}" stroke-width="1.25" stroke-linecap="round" stroke-linejoin="round">
        <circle cx="13.2" cy="15.4" r="2.6"/><circle cx="8.2" cy="16" r="2.4"/><circle cx="3.8" cy="15.2" r="2"/>
        <circle cx="18.2" cy="10.6" r="3.3"/>
        <path d="M17.2 7.5L16.4 5.4M19.5 7.65L20.6 5.7"/>
        <circle cx="19.2" cy="10.2" r="0.35" fill="${CREAM}"/>
      </g>
      ${book({ glow: "#eaffd8", glowOpacity: 0.25, scale: 0.86, dy: 96 })}`),
  },
  {
    id: "winter",
    name: "Winter",
    art: svg(`
      <rect width="1024" height="1024" fill="#16284a"/>
      <g filter="url(#haze)">
        <ellipse cx="300" cy="260" rx="300" ry="220" fill="#3f78b5" opacity="0.8"/>
        <ellipse cx="800" cy="300" rx="240" ry="200" fill="#8fd0e8" opacity="0.4"/>
        <ellipse cx="512" cy="1000" rx="520" ry="150" fill="#dfeefa" opacity="0.55"/>
      </g>
      ${snow.map(([x, y, r]) => `<circle cx="${x}" cy="${y}" r="${r}" fill="#ffffff" opacity="0.85"/>`).join("")}
      ${book({ page: "#f4f7fb", line: "#b4c4d8", glow: "#e6f3ff", glowOpacity: 0.4 })}`),
  },
  {
    id: "autumn",
    name: "Autumn",
    art: svg(`
      <rect width="1024" height="1024" fill="#5a2415"/>
      <g filter="url(#haze)">
        <ellipse cx="280" cy="250" rx="300" ry="230" fill="#d9772b" opacity="0.85"/>
        <ellipse cx="810" cy="320" rx="240" ry="200" fill="#e8b23f" opacity="0.55"/>
      </g>
      ${leaf(250, 250, -28, "#f0c060", 1.5)}
      ${leaf(470, 180, 18, "#e8843a", 1.15)}
      ${leaf(730, 280, 40, "#f5d58a", 1.35)}
      ${leaf(880, 150, -12, "#d9602b", 1)}
      ${leaf(140, 420, 62, "#e8a04a", 0.9)}
      ${book({ glow: "#ffe6bf", glowOpacity: 0.4 })}`),
  },
];

/** "paper" → "AppIcon-Paper", the icon set's name; the first icon is the app's own "AppIcon". */
export const setName = (icon) => (icon.id === ICONS[0].id ? "AppIcon" : `AppIcon-${icon.name}`);
export const previewName = (icon) => `AppIconPreview-${icon.name}`;

async function main() {
  for (const icon of ICONS) {
    const set = join(ASSETS, `${setName(icon)}.appiconset`);
    const file = `${setName(icon)}-1024.png`;
    if (icon.art) {
      await mkdir(set, { recursive: true });
      // App icons are square and opaque: iOS rounds the corners itself.
      await sharp(Buffer.from(icon.art)).flatten({ background: "#000000" }).png({ compressionLevel: 9 }).toFile(join(set, file));
      const contents = {
        images: [{ filename: file, idiom: "universal", platform: "ios", size: "1024x1024" }],
        info: { author: "xcode", version: 1 },
      };
      await writeFile(join(set, "Contents.json"), `${JSON.stringify(contents, null, 2)}\n`);
    }
    const preview = join(ASSETS, `${previewName(icon)}.imageset`);
    await mkdir(preview, { recursive: true });
    const small = `${previewName(icon)}.png`;
    await sharp(await readFile(join(set, file))).resize(PREVIEW, PREVIEW).png({ compressionLevel: 9 }).toFile(join(preview, small));
    const contents = { images: [{ filename: small, idiom: "universal" }], info: { author: "xcode", version: 1 } };
    await writeFile(join(preview, "Contents.json"), `${JSON.stringify(contents, null, 2)}\n`);
  }
  await drawWebsiteIcons();
  console.log(`Drew ${ICONS.filter((i) => i.art).length} icons, ${ICONS.length} previews and the website's icons.`);
}

/** The website wears the app's own icon: tab icon, iPhone home screen, installed web app. */
async function drawWebsiteIcons() {
  const icon = sharp(Buffer.from(ICONS[0].art)).flatten({ background: "#000000" });
  const png = (size, from = icon) => from.clone().resize(size, size).png({ compressionLevel: 9 }).toBuffer();
  await writeFile("src/app/apple-icon.png", await png(180));
  await mkdir("public/icons", { recursive: true });
  await writeFile("public/icons/icon-192.png", await png(192));
  await writeFile("public/icons/icon-512.png", await png(512));
  const masked = sharp(Buffer.from(shelfArt(0.8))).flatten({ background: "#000000" });
  await writeFile("public/icons/icon-maskable-512.png", await png(512, masked));
  // A browser tab shows the icon at 16 or 32 px, so the favicon crops in on the shelf.
  const tab = icon.clone().extract({ left: 96, top: 124, width: 832, height: 832 });
  // Next reads the .ico at build time and only takes RGBA PNGs inside it.
  const rgba = (size) => tab.clone().resize(size, size).ensureAlpha().png({ compressionLevel: 9 }).toBuffer();
  await writeFile("src/app/favicon.ico", ico(await Promise.all([16, 32, 48].map(rgba))));
}

/** An .ico holding PNG images (every browser reads PNG inside an .ico). */
function ico(pngs) {
  const header = Buffer.alloc(6 + 16 * pngs.length);
  header.writeUInt16LE(0, 0);
  header.writeUInt16LE(1, 2);
  header.writeUInt16LE(pngs.length, 4);
  let offset = header.length;
  pngs.forEach((data, i) => {
    const size = data.readUInt32BE(16); // the PNG's width, from its IHDR chunk
    const entry = 6 + 16 * i;
    header.writeUInt8(size >= 256 ? 0 : size, entry);
    header.writeUInt8(size >= 256 ? 0 : size, entry + 1);
    header.writeUInt16LE(1, entry + 4); // color planes
    header.writeUInt16LE(32, entry + 6); // bits per pixel
    header.writeUInt32LE(data.length, entry + 8);
    header.writeUInt32LE(offset, entry + 12);
    offset += data.length;
  });
  return Buffer.concat([header, ...pngs]);
}

if (process.argv[1]?.endsWith("app-icons.mjs")) await main();
