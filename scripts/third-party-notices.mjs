#!/usr/bin/env node
/**
 * Writes the open-source notices Book Worms ships: the list behind /acknowledgements, the
 * full license texts at /third-party-notices.txt, and the copy the iPhone app shows in
 * Settings → About → Acknowledgements.
 *
 *   npm run notices              after adding or removing an npm package
 *   npm run notices -- --fetch   after adding, removing or updating a Swift package
 *
 * Website libraries are read from package-lock.json and node_modules (no network). Swift
 * packages are read from Xcode's Package.resolved; their license files are downloaded from
 * each package's repository at the pinned revision (only with --fetch) and kept in
 * ios/Aurora/Resources/Acknowledgements.json, so a plain run never needs the network.
 * src/domain/acknowledgements.test.ts fails when these files fall behind.
 */
import { existsSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const ROOT = process.cwd();
const FETCH = process.argv.includes("--fetch");
const LIST = "src/domain/acknowledgements.json";
const TEXTS = "public/third-party-notices.txt";
const IPHONE = "ios/Aurora/Resources/Acknowledgements.json";
const RESOLVED = "ios/Aurora.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved";

const read = (path) => readFileSync(join(ROOT, path), "utf8");
const tidy = (text) =>
  text
    .replace(/\r\n?/g, "\n")
    .replace(/[ \t]+$/gm, "")
    .trim();

// ---------------------------------------------------------------------------
// Website: every package that ships (not dev tools).

/** Prebuilt copies of one library, one per operating system: listed once, by family. */
const FAMILIES = {
  "@img/sharp-libvips": "https://github.com/lovell/sharp-libvips",
  "@img/sharp": "https://github.com/lovell/sharp",
  "@next/swc": "https://github.com/vercel/next.js",
  "@next/safe-image-optimization": "https://github.com/vercel/next.js",
};
const FAMILY = /^(@img\/sharp-libvips|@img\/sharp|@next\/swc|@next\/safe-image-optimization)-.+$/;
const LICENSE_FILE = /^(licen[sc]e|copying|notice)/i;

function webLibraries() {
  const lock = JSON.parse(read("package-lock.json"));
  const libraries = new Map();
  for (const [path, entry] of Object.entries(lock.packages)) {
    // devOptional: a test tool of ours that a library would also accept (Next.js and Playwright).
    if (!path || entry.dev || entry.devOptional || entry.link) continue;
    const name = path.slice(path.lastIndexOf("node_modules/") + "node_modules/".length);
    const license = entry.license ?? "See package";
    // Optional packages differ by computer, so they are named but their files aren't read:
    // the output must be the same wherever this runs.
    if (entry.optional) {
      const family = FAMILY.exec(name)?.[1];
      const key = family ? `${family} (prebuilt, one per platform)` : name;
      const licenses = new Set([...(libraries.get(key)?.license.split(" AND ") ?? []), ...license.split(" AND ")]);
      libraries.set(key, {
        name: key,
        license: [...licenses].sort().join(" AND "),
        url: family ? FAMILIES[family] : `https://www.npmjs.com/package/${name}`,
        text: null,
      });
      continue;
    }
    if (libraries.has(name)) continue; // a second copy at another version: one notice is enough
    const dir = join(ROOT, path);
    if (!existsSync(dir)) throw new Error(`${name} is not installed. Run npm ci first.`);
    const files = readdirSync(dir)
      .filter((file) => LICENSE_FILE.test(file))
      .sort();
    const text = files.map((file) => tidy(readFileSync(join(dir, file), "utf8"))).join("\n\n");
    libraries.set(name, { name, license, url: `https://www.npmjs.com/package/${name}`, text: text || null });
  }
  return [...libraries.values()].sort((a, b) => a.name.localeCompare(b.name, "en"));
}

// ---------------------------------------------------------------------------
// iPhone app: the Swift packages Xcode resolved.

/** Extra files to include beside a package's own license. */
const EXTRA_FILES = {
  // Unrar.swift wraps RARLAB's UnRAR source, which has its own terms.
  "unrar.swift": ["Sources/Cunrar/license.txt"],
  // Sentry's crash handler started as KSCrash.
  "sentry-cocoa": ["THIRD_PARTY_NOTICES.md"],
};
const NAMES = { "unrar.swift": "Unrar.swift (with RARLAB UnRAR)", zipfoundation: "ZIPFoundation", "sentry-cocoa": "Sentry (with KSCrash)" };

function licenseName(identity, text) {
  if (identity === "unrar.swift") return "MIT, and the UnRAR license for the RAR reading code";
  if (/Apache License/.test(text)) return "Apache-2.0";
  if (/MIT License|Permission is hereby granted, free of charge/.test(text)) return "MIT";
  throw new Error(`Unrecognized license for ${identity}: add it to licenseName().`);
}

async function download(repo, revision, file) {
  const res = await fetch(`https://raw.githubusercontent.com/${repo}/${revision}/${file}`);
  if (res.status === 404) return null;
  if (!res.ok) throw new Error(`${repo} ${file}: ${res.status}`);
  return tidy(await res.text());
}

async function iphoneLibraries() {
  const pins = JSON.parse(read(RESOLVED)).pins;
  const kept = existsSync(join(ROOT, IPHONE)) ? JSON.parse(read(IPHONE)).libraries : [];
  const libraries = [];
  for (const pin of pins) {
    const before = kept.find((lib) => lib.identity === pin.identity && lib.revision === pin.state.revision);
    if (before && !FETCH) {
      libraries.push(before);
      continue;
    }
    if (!FETCH) throw new Error(`${pin.identity} changed. Run: npm run notices -- --fetch`);
    const repo = pin.location.replace(/^https:\/\/github\.com\//, "").replace(/\.git$/, "");
    const parts = [];
    for (const file of ["LICENSE", "LICENSE.txt", "LICENSE.md", "NOTICE", "NOTICE.txt", ...(EXTRA_FILES[pin.identity] ?? [])]) {
      const text = await download(repo, pin.state.revision, file);
      if (text) parts.push(text);
    }
    if (parts.length === 0) throw new Error(`No license file found for ${pin.identity}.`);
    const text = parts.join("\n\n");
    libraries.push({
      identity: pin.identity,
      revision: pin.state.revision,
      name: NAMES[pin.identity] ?? pin.identity,
      license: licenseName(pin.identity, text),
      url: `https://github.com/${repo}`,
      text,
    });
  }
  return libraries.sort((a, b) => a.name.localeCompare(b.name, "en"));
}

// ---------------------------------------------------------------------------
// Fonts, drawings and definitions.

const FONTS = [
  { name: "Fraunces", where: "web", url: "https://github.com/undercasetype/Fraunces", file: "src/assets/fonts/OFL.txt" },
  { name: "Inter", where: "web", url: "https://github.com/rsms/inter", file: "src/assets/fonts/OFL-Inter.txt" },
  // The type on drawn book spines (Spines view), by genre: both apps.
  { name: "Anton", where: "both", url: "https://github.com/googlefonts/AntonFont", file: "src/assets/fonts/OFL-anton.txt" },
  { name: "Bebas Neue", where: "both", url: "https://github.com/dharmatype/Bebas-Neue", file: "src/assets/fonts/OFL-bebasneue.txt" },
  { name: "Cinzel", where: "both", url: "https://github.com/NDISCOVER/Cinzel", file: "src/assets/fonts/OFL-cinzel.txt" },
  { name: "Exo 2", where: "both", url: "https://github.com/NDISCOVER/Exo-2.0", file: "src/assets/fonts/OFL-exo2.txt" },
  { name: "Fredoka", where: "both", url: "https://github.com/hafontia/Fredoka-One", file: "src/assets/fonts/OFL-fredoka.txt" },
  { name: "Libre Baskerville", where: "both", url: "https://github.com/impallari/Libre-Baskerville", file: "src/assets/fonts/OFL-librebaskerville.txt" },
  { name: "Oswald", where: "both", url: "https://github.com/googlefonts/OswaldFont", file: "src/assets/fonts/OFL-oswald.txt" },
  {
    name: "OpenDyslexic",
    where: "iphone",
    url: "https://opendyslexic.org",
    file: "ios/Aurora/Resources/Fonts/LICENSE-OpenDyslexic.txt",
  },
  // Not a font: the line drawings a bookplate can carry (src/domain/bookplate-motifs.ts), in both apps.
  {
    name: "Lucide (bookplate drawings)",
    where: "both",
    url: "https://lucide.dev",
    file: "src/assets/licenses/LICENSE-Lucide.txt",
    license: "ISC, and MIT for the drawings that come from Feather",
  },
  // Nor this: what words mean, on the word card in the iPhone reader (scripts/word-definitions.py).
  {
    name: "Open English WordNet 2026 (word definitions, shortened)",
    where: "iphone",
    url: "https://github.com/globalwordnet/english-wordnet",
    file: "src/assets/licenses/LICENSE-Open-English-WordNet.txt",
    license: "CC BY 4.0, and the WordNet license",
  },
].map((font) => ({ license: "SIL Open Font License 1.1", ...font, text: tidy(read(font.file)) }));

// ---------------------------------------------------------------------------

const web = webLibraries();
const iphone = await iphoneLibraries();
const brief = ({ name, license, url }) => ({ name, license, url });

writeFileSync(
  join(ROOT, LIST),
  JSON.stringify({ iphone: iphone.map(brief), web: web.map(brief), fonts: FONTS.map((f) => ({ ...brief(f), where: f.where })) }, null, 2) + "\n",
);

writeFileSync(
  join(ROOT, IPHONE),
  JSON.stringify(
    {
      libraries: iphone,
      fonts: FONTS.filter((f) => f.where !== "web").map(({ name, license, url, text }) => ({ name, license, url, text })),
    },
    null,
    2,
  ) + "\n",
);

const rule = "=".repeat(78);
const block = (lib) =>
  [`${lib.name}`, `License: ${lib.license}`, lib.url, "", lib.text ?? "This package ships no license file of its own. Its license is named above."].join("\n");
const section = (title, libs) => [rule, title, rule, "", libs.map(block).join(`\n\n${"-".repeat(78)}\n\n`)].join("\n");

writeFileSync(
  join(ROOT, TEXTS),
  [
    "Book Worms: open-source notices",
    "",
    "Book Worms is built with open-source software, fonts, drawings and definitions. This file holds",
    "the license notice of each one. The short list is at https://bookworms.live/acknowledgements.",
    "",
    section("iPhone app", iphone),
    "",
    section("Website", web),
    "",
    section("Fonts, drawings and definitions", FONTS),
    "",
  ].join("\n"),
);

console.log(`Notices written: ${iphone.length} iPhone libraries, ${web.length} website libraries, ${FONTS.length} fonts, drawings and definitions.`);
