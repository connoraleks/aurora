import { existsSync, readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
// The script that draws the iPhone app's alternate icons; importing it draws nothing.
import { ICONS, previewName, setName } from "../../scripts/app-icons.mjs";

const read = (path: string) => readFileSync(join(process.cwd(), path), "utf8");
const ASSETS = "ios/Aurora/Resources/Assets.xcassets";

describe("app icons (iPhone, and the website's copy)", () => {
  it("start with the app's own icon, Shelf, and have a drawing for every icon but Night", () => {
    expect(ICONS[0].id).toBe("shelf");
    expect(setName(ICONS[0])).toBe("AppIcon");
    expect(ICONS.map(setName).filter((name) => name === "AppIcon")).toHaveLength(1);
    for (const icon of ICONS) {
      if (icon.id === "night") expect(icon.art).toBeUndefined();
      else expect(icon.art, icon.id).toContain("<svg");
    }
    expect(new Set(ICONS.map((i) => i.id)).size).toBe(ICONS.length);
  });

  it("are the icons the app lists, in the same order with the same names", () => {
    const swift = read("ios/Aurora/Settings/AppIconChoice.swift");
    expect(swift).toContain(`case ${ICONS.map((i) => i.id).join(", ")}\n`);
    for (const icon of ICONS) expect(swift, icon.id).toContain(`case .${icon.id}: "${icon.name}"`);
  });

  it("are the alternates the Xcode project builds, in both configurations", () => {
    const project = read("ios/Aurora.xcodeproj/project.pbxproj");
    const line = `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES = "${ICONS.slice(1).map(setName).join(" ")}";`;
    expect(project.split(line).length - 1).toBe(2);
  });

  it("each have an icon set and a picture for the picker", () => {
    for (const icon of ICONS) {
      const set = join(ASSETS, `${setName(icon)}.appiconset`);
      const contents = JSON.parse(read(join(set, "Contents.json")));
      expect(contents.images, icon.id).toEqual([{ filename: `${setName(icon)}-1024.png`, idiom: "universal", platform: "ios", size: "1024x1024" }]);
      expect(existsSync(join(set, `${setName(icon)}-1024.png`)), icon.id).toBe(true);
      expect(existsSync(join(ASSETS, `${previewName(icon)}.imageset`, `${previewName(icon)}.png`)), icon.id).toBe(true);
    }
  });

  it("leave no icon set behind that the app no longer offers", () => {
    const sets = readdirSync(ASSETS).filter((name) => name.endsWith(".appiconset"));
    expect(sets.sort()).toEqual(ICONS.map((icon) => `${setName(icon)}.appiconset`).sort());
  });

  it("give the website the app's own icon", () => {
    // The script draws each from the app's own icon; rerun it after changing that icon.
    for (const file of ["src/app/apple-icon.png", "public/icons/icon-192.png", "public/icons/icon-512.png", "public/icons/icon-maskable-512.png", "src/app/favicon.ico"]) {
      expect(existsSync(join(process.cwd(), file)), file).toBe(true);
    }
    // Next's build only reads RGBA PNGs inside favicon.ico (PNG color type 6).
    const ico = readFileSync(join(process.cwd(), "src/app/favicon.ico"));
    for (let i = 0; i < ico.readUInt16LE(4); i++) {
      const offset = ico.readUInt32LE(6 + 16 * i + 12);
      expect(ico[offset + 25], `favicon image ${i}`).toBe(6);
    }
    const manifest = read("src/app/manifest.ts");
    expect(manifest).toContain('"/icons/icon-maskable-512.png", sizes: "512x512", type: "image/png", purpose: "maskable"');
  });
});
