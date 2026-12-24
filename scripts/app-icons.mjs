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
 * Snow lying along something `w` wide whose top edge is at `y`. `drops` are how far its lower
 * edge hangs, from right to left; the edge runs smoothly through them.
 */
function snowOn(x, y, w, drops, height = 24) {
  const step = (w + 16) / (drops.length + 1);
  let [px, py] = [x + w + 8, y + 6];
  let edge = "";
  for (const [i, drop] of [...drops, 6].entries()) {
    const nx = x + w + 8 - step * (i + 1);
    edge += ` C ${px - step / 2} ${py}, ${nx + step / 2} ${y + drop}, ${nx} ${y + drop}`;
    [px, py] = [nx, y + drop];
  }
  return `<path d="M${x - 8} ${y + 6} C ${x - 12} ${y - height * 0.7}, ${x + w * 0.2} ${y - height}, ${x + w / 2} ${y - height}
    S ${x + w + 12} ${y - height * 0.7}, ${x + w + 8} ${y + 6}${edge} Z" fill="#f4f8fd"/>`;
}

/** One blossom, five round petals, about 60 across. */
const blossom = (x, y, size = 1, petal = "#ffffff", middle = "#e2607f") =>
  `<g transform="translate(${x} ${y}) scale(${size})">
    ${[0, 72, 144, 216, 288].map((turn) => `<ellipse cy="-17" rx="13" ry="16" fill="${petal}" transform="rotate(${turn})"/>`).join("")}
    <circle r="8" fill="${middle}"/>
  </g>`;

const pot = `<path d="M-52 -78 L52 -78 L40 0 L-40 0 Z" fill="#b5654a"/>
        <rect x="-60" y="-96" width="120" height="24" rx="8" fill="#c97a5c"/>`;

/**
 * What changes on the shelf with the season. `sky` is behind everything and `plant` stands at
 * the end of the shelf with its foot at 0,0. A season may also have `books`, what lies on top
 * of each book (in the order they stand; the last leans, so its own is drawn in the same
 * tilted space), and `front`, what lies on the shelf's edge.
 */
const YEAR_ROUND = {
  sky: `<rect width="1024" height="1024" fill="#1d1830"/>
      <g filter="url(#haze)">
        <ellipse cx="512" cy="430" rx="420" ry="260" fill="#6b4a3a" opacity="0.7"/>
        <ellipse cx="240" cy="240" rx="220" ry="180" fill="#3d4f6a" opacity="0.5"/>
      </g>`,
  plant: `${pot}
        <path d="M0 -96 C -6 -150, -52 -168, -72 -214 C -30 -208, -4 -176, 0 -136 C 6 -190, 40 -226, 86 -236 C 76 -186, 44 -150, 6 -128 Z" fill="#4f9a63"/>`,
};

const SPRING = {
  sky: `<linearGradient id="spring" x1="0.1" y1="0" x2="0.6" y2="1">
        <stop offset="0" stop-color="#f08fab"/><stop offset="0.42" stop-color="#f6cdb4"/><stop offset="0.7" stop-color="#a5cf9c"/><stop offset="1" stop-color="#4f9f7c"/>
      </linearGradient>
      <rect width="1024" height="1024" fill="url(#spring)"/>
      <g fill="none" stroke="#6b4034" stroke-linecap="round">
        <path d="M-20 90 C 130 80, 250 150, 400 128 S 560 120, 620 80" stroke-width="20"/>
        <path d="M250 128 C 300 170, 330 190, 350 222" stroke-width="12"/>
        <path d="M120 92 C 150 140, 150 170, 142 210" stroke-width="12"/>
      </g>
      ${blossom(142, 214, 1.5)}${blossom(70, 100, 1.7, "#ffe3ea")}${blossom(236, 118, 1.6)}${blossom(352, 218, 1.5, "#ffe3ea")}
      ${blossom(420, 122, 1.7)}${blossom(536, 122, 1.4, "#ffe3ea")}${blossom(620, 84, 1.5)}
      ${[[700, 230, 30], [800, 140, -40], [890, 270, 70], [930, 460, -20], [90, 400, 20], [900, 880, 40], [180, 900, -30], [540, 920, 60]]
        .map(([x, y, turn]) => `<ellipse cx="${x}" cy="${y}" rx="17" ry="11" fill="#fff3f6" transform="rotate(${turn} ${x} ${y})"/>`).join("")}`,
  plant: `${pot}
        <path d="M0 -92 L0 -190" stroke="#2f7d46" stroke-width="12" stroke-linecap="round"/>
        <path d="M0 -92 C -14 -140, -48 -156, -74 -196 C -26 -190, -2 -150, 0 -110 C 6 -146, 36 -168, 70 -186 C 60 -140, 30 -112, 4 -96 Z" fill="#3f9a57"/>
        <path d="M-46 -262 C -30 -252, -20 -262, 0 -286 C 20 -262, 30 -252, 46 -262 C 54 -210, 34 -176, 0 -176 C -34 -176, -54 -210, -46 -262 Z" fill="#e2456f"/>
        <path d="M0 -286 C 22 -256, 24 -212, 0 -176 C -24 -212, -22 -256, 0 -286 Z" fill="#f77d9b"/>`,
};

const SUMMER = {
  sky: `<linearGradient id="summer" x1="0" y1="0" x2="0" y2="1">
        <stop offset="0" stop-color="#1487c4"/><stop offset="0.7" stop-color="#4dbbdc"/><stop offset="1" stop-color="#8fdcdc"/>
      </linearGradient>
      <radialGradient id="sunshine" gradientUnits="userSpaceOnUse" cx="262" cy="222" r="430">
        <stop offset="0.3" stop-color="#fff0a8" stop-opacity="0.85"/><stop offset="1" stop-color="#fff0a8" stop-opacity="0"/>
      </radialGradient>
      <rect width="1024" height="1024" fill="url(#summer)"/><rect width="1024" height="1024" fill="url(#sunshine)"/>
      <circle cx="262" cy="222" r="150" fill="#ffd34d"/>
      <g fill="#ffffff" opacity="0.95">
        <path d="M640 236 a36 36 0 0 1 4 -72 a66 66 0 0 1 124 -22 a50 50 0 0 1 72 40 a28 28 0 0 1 -4 54 Z"/>
      </g>`,
  plant: `${pot}
        <path d="M0 -92 L0 -210" stroke="#2f7d46" stroke-width="13" stroke-linecap="round"/>
        <path d="M0 -110 C -20 -150, -52 -150, -78 -160 C -66 -120, -34 -100, 0 -104 C 30 -100, 62 -118, 74 -152 C 44 -150, 16 -146, 0 -110 Z" fill="#3f9a57"/>
        <g transform="translate(0 -238)">
          ${Array.from({ length: 12 }, (_, i) => `<ellipse cy="-52" rx="15" ry="30" fill="${i % 2 ? "#ffb71f" : "#ffcf3f"}" transform="rotate(${i * 30})"/>`).join("")}
          <circle r="34" fill="#6b3f1f"/>
        </g>`,
};

const AUTUMN = {
  sky: `<rect width="1024" height="1024" fill="#5a2415"/>
      <g filter="url(#haze)">
        <ellipse cx="280" cy="250" rx="300" ry="230" fill="#d9772b" opacity="0.85"/>
        <ellipse cx="810" cy="320" rx="240" ry="200" fill="#e8b23f" opacity="0.55"/>
      </g>
      ${leaf(200, 190, -28, "#f0c060", 1.5)}
      ${leaf(440, 130, 18, "#f09a4a", 1.25)}
      ${leaf(690, 210, 40, "#f5d58a", 1.4)}
      ${leaf(880, 150, -12, "#e8703a", 1.2)}
      ${leaf(890, 390, 62, "#f0b050", 1)}
      ${leaf(240, 900, 75, "#d9772b", 1.1)}
      ${leaf(700, 910, -60, "#e8a04a", 1.2)}`,
  books: ["", leaf(322, 352, 78, "#f0b050", 1.05)],
  plant: `<g transform="translate(8 0) scale(0.94)"><path d="M-8 -150 C -10 -180, 2 -196, 24 -204 L36 -186 C 18 -180, 14 -168, 14 -148 Z" fill="#5f7a34"/>
        <ellipse cx="-52" cy="-76" rx="42" ry="72" fill="#d8661f"/><ellipse cx="52" cy="-76" rx="42" ry="72" fill="#d8661f"/>
        <ellipse cx="-26" cy="-77" rx="42" ry="77" fill="#ea7a2a"/><ellipse cx="26" cy="-77" rx="42" ry="77" fill="#ea7a2a"/>
        <ellipse cy="-78" rx="32" ry="78" fill="#f79240"/></g>`,
};

const WINTER = {
  sky: `<rect width="1024" height="1024" fill="#16284a"/>
      <g filter="url(#haze)">
        <ellipse cx="300" cy="260" rx="300" ry="220" fill="#3f78b5" opacity="0.8"/>
        <ellipse cx="800" cy="300" rx="240" ry="200" fill="#8fd0e8" opacity="0.4"/>
        <ellipse cx="512" cy="1000" rx="520" ry="150" fill="#dfeefa" opacity="0.55"/>
      </g>
      ${[...snow.filter(([, y]) => y < 700), [420, 900, 8], [620, 860, 6], [760, 920, 7], [260, 930, 6], [130, 870, 6], [900, 860, 8]]
        .map(([x, y, r]) => `<circle cx="${x}" cy="${y}" r="${r * 1.35}" fill="#ffffff" opacity="0.9"/>`).join("")}`,
  books: [
    snowOn(150, 308, 112, [34, 12, 28]),
    snowOn(270, 370, 92, [14, 32]),
    snowOn(370, 264, 130, [18, 36, 12, 30]),
    snowOn(508, 344, 98, [12, 28]),
    snowOn(-108, -372, 104, [30, 10, 26]),
  ],
  plant: `${pot}
        ${snowOn(-60, -92, 120, [20, 6, 24, 8], 14)}
        <g transform="translate(6 -14)">
          <rect x="-9" y="-104" width="18" height="30" fill="#6b4034"/>
          <path d="M0 -300 L40 -226 L20 -230 L58 -160 L28 -164 L68 -98 L-68 -98 L-28 -164 L-58 -160 L-20 -230 L-40 -226 Z" fill="#2f7a55" stroke="#2f7a55" stroke-width="10" stroke-linejoin="round"/>
          <path d="M0 -304 L27 -254 Q 16 -240, 6 -252 Q -8 -236, -27 -254 Z" fill="#f4f8fd" stroke="#f4f8fd" stroke-width="9" stroke-linejoin="round"/>
          <path d="M-36 -196 Q -10 -168, 38 -192" fill="none" stroke="#f4f8fd" stroke-width="13" stroke-linecap="round"/>
          <path d="M-42 -141 Q -6 -113, 44 -139" fill="none" stroke="#f4f8fd" stroke-width="13" stroke-linecap="round"/>
          ${[[2, -212, "#ffc93c"], [-28, -167, "#ef4b4b"], [1, -157, "#5cc8ff"], [29, -165, "#ff8ad0"], [-48, -109, "#ffc93c"], [-15, -106, "#5cc8ff"], [18, -106, "#ef4b4b"], [50, -109, "#ffc93c"]]
            .map(([x, y, fill]) => `<circle cx="${x}" cy="${y}" r="12" fill="${fill}"/><circle cx="${x - 4}" cy="${y - 4}" r="3.5" fill="#ffffff" opacity="0.75"/>`).join("")}
        </g>`,
  front: snowOn(96, 700, 832, [34, 14, 46, 18, 30, 12, 40, 16, 28, 10, 44, 18, 32], 18),
};

/**
 * Shelf, the app's own icon: books and a plant on a wooden shelf, dressed for a season (the
 * plain one is for all year). `scale` shrinks the shelf toward the middle and keeps the whole
 * background, for the website's maskable icon (Android crops to a circle that can be 80% of
 * the square).
 */
function shelfArt(scale = 1, season = YEAR_ROUND) {
  const inset = (SIZE * (1 - scale)) / 2;
  const on = (i) => season.books?.[i] ?? "";
  return svg(`
      ${season.sky}
      <g transform="translate(${inset} ${inset}) scale(${scale})">
      <rect x="130" y="778" width="764" height="30" rx="15" fill="#000000" opacity="0.4" filter="url(#soft)"/>
      ${spine(150, 112, 392, "#7a1f2b", CREAM)}${on(0)}
      ${spine(270, 92, 330, "#1f5136", CREAM)}${on(1)}
      ${spine(370, 130, 436, CREAM, "#a24b26")}${on(2)}
      ${spine(508, 98, 356, "#24406b", CREAM)}${on(3)}
      <g transform="translate(724 700) rotate(-13)">${spine(-108, 104, 372, "#c9953f", INK, 0)}${on(4)}</g>
      <g transform="translate(812 700) scale(1.2)">
        ${season.plant}
      </g>
      <rect x="96" y="700" width="832" height="70" rx="11" fill="#c79a5b"/>
      <rect x="96" y="700" width="832" height="13" rx="6.5" fill="#d9b077"/>
      <rect x="96" y="759" width="832" height="11" rx="5.5" fill="#8a6232"/>
      ${season.front ?? ""}
      </g>`);
}

/**
 * Every icon, in the picker's order: its name in the asset catalog and its drawing. The first
 * is the app's own icon. Night has no drawing: its picture is kept as it was.
 */
export const ICONS = [
  { id: "shelf", name: "Shelf", art: shelfArt() },
  { id: "springShelf", name: "Spring Shelf", art: shelfArt(1, SPRING) },
  { id: "summerShelf", name: "Summer Shelf", art: shelfArt(1, SUMMER) },
  { id: "autumnShelf", name: "Autumn Shelf", art: shelfArt(1, AUTUMN) },
  { id: "winterShelf", name: "Winter Shelf", art: shelfArt(1, WINTER) },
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

/** An icon's name in the asset catalog, where names have no spaces: "Winter Shelf" → "WinterShelf". */
const assetName = (icon) => icon.name.replaceAll(" ", "");
/** "paper" → "AppIcon-Paper", the icon set's name; the first icon is the app's own "AppIcon". */
export const setName = (icon) => (icon.id === ICONS[0].id ? "AppIcon" : `AppIcon-${assetName(icon)}`);
export const previewName = (icon) => `AppIconPreview-${assetName(icon)}`;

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
