import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import acknowledgements from "./acknowledgements.json";

// The Acknowledgements screens (web /acknowledgements, iPhone Settings → About) are written
// by `npm run notices`. These fail when a library was added or removed without running it.

const read = (path: string) => readFileSync(join(process.cwd(), path), "utf8");
const FAMILY = /^(@img\/sharp-libvips|@img\/sharp|@next\/swc|@next\/safe-image-optimization)-.+$/;

describe("acknowledgements", () => {
  it("lists every npm package the website ships", () => {
    const lock = JSON.parse(read("package-lock.json")) as {
      packages: Record<string, { dev?: boolean; devOptional?: boolean; link?: boolean; optional?: boolean }>;
    };
    const shipped = new Set<string>();
    for (const [path, entry] of Object.entries(lock.packages)) {
      if (!path || entry.dev || entry.devOptional || entry.link) continue;
      const name = path.slice(path.lastIndexOf("node_modules/") + "node_modules/".length);
      const family = entry.optional ? FAMILY.exec(name)?.[1] : undefined;
      shipped.add(family ? `${family} (prebuilt, one per platform)` : name);
    }
    // Out of date? Run: npm run notices
    expect(acknowledgements.web.map((lib) => lib.name).sort()).toEqual([...shipped].sort());
  });

  it("lists every Swift package in the iPhone app, at the version Xcode resolved", () => {
    const resolved = JSON.parse(read("ios/Aurora.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved")) as {
      pins: { identity: string; state: { revision: string } }[];
    };
    const bundled = JSON.parse(read("ios/Aurora/Resources/Acknowledgements.json")) as {
      libraries: { identity: string; revision: string; name: string; license: string; text: string }[];
      fonts: { name: string; text: string }[];
    };
    const key = (p: { identity: string; revision: string }) => `${p.identity}@${p.revision}`;
    // Out of date? Run: npm run notices -- --fetch
    expect(bundled.libraries.map(key).sort()).toEqual(resolved.pins.map((p) => key({ identity: p.identity, revision: p.state.revision })).sort());
    expect(bundled.libraries.map((lib) => lib.name).sort()).toEqual(acknowledgements.iphone.map((lib) => lib.name).sort());
    for (const lib of [...bundled.libraries, ...bundled.fonts]) expect(lib.text.length, lib.name).toBeGreaterThan(500);
  });

  it("keeps the paragraph the UnRAR license asks to be shown", () => {
    const notices = read("public/third-party-notices.txt");
    expect(notices).toContain("UnRAR source code may be used in any software to handle");
    expect(read("ios/Aurora/Resources/Acknowledgements.json")).toContain("UnRAR source code may be used in any software to handle");
  });
});
