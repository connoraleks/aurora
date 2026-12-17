import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
// The script that draws the iPhone app's alternate icons; importing it draws nothing.
import { ICONS, previewName, setName } from "../../scripts/app-icons.mjs";

const read = (path: string) => readFileSync(join(process.cwd(), path), "utf8");
const ASSETS = "ios/Aurora/Resources/Assets.xcassets";

describe("app icons (iPhone)", () => {
  it("start with the app's own icon and have a drawing for every other", () => {
    expect(ICONS[0]).toEqual({ id: "night", name: "Night" });
    expect(setName(ICONS[0])).toBe("AppIcon");
    for (const icon of ICONS.slice(1)) expect(icon.art, icon.id).toContain("<svg");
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
});
