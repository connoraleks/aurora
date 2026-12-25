import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  BOOKPLATE_PICTURE_SCALE,
  PICTURE_COLORS,
  PICTURE_COLOR_LABELS,
  PICTURE_FILE_SIZE,
  PICTURE_LABELS,
  PICTURE_PAINTS,
  PICTURE_SHOWN_IN,
  PROFILE_PICTURES,
  bookplateIsPicture,
  bookplatePictureFile,
  pictureKind,
  pictureLayers,
  readyPictureFile,
  readyPictureLabel,
  starterPicture,
} from "./profile-picture";
import { PROFILE_PICTURE_ART, type PictureLayer } from "./profile-picture-art";

const read = (path: string) => readFileSync(join(process.cwd(), path), "utf8");
const at = (file: string) => `https://x.supabase.co/storage/v1/object/public/avatars/1c1d5f0e-0000-4000-8000-000000000001/${file}`;

describe("the saved file", () => {
  it("says which picture it is", () => {
    for (const picture of PROFILE_PICTURES)
      for (const color of PICTURE_COLORS) expect(pictureKind(at(readyPictureFile({ picture, color }, 1766627000123)))).toEqual({ kind: "ready", picture, color });
    expect(pictureKind(at(bookplatePictureFile(1766627000123)))).toEqual({ kind: "bookplate" });
    expect(pictureKind(at("1766627000123.jpg"))).toEqual({ kind: "photo" });
    expect(pictureKind(null)).toEqual({ kind: "none" });
    expect(pictureKind("")).toEqual({ kind: "none" });
  });

  it("counts a drawing it doesn't know as a photo", () => {
    for (const file of ["ready-hedgehog-brick-1.png", "ready-cat-neon-1.png", "ready-cat-1.png", "bookplate-x.png", "bookplate-1.jpg"]) expect(pictureKind(at(file)), file).toEqual({ kind: "photo" });
  });

  it("has a name the database takes for a picture of yours", () => {
    const rule = /\/([A-Za-z0-9_-]{1,80})\.(jpg|jpeg|png|webp)$/;
    expect(read("supabase/migrations/20270125000500_avatar_hosts.sql")).toContain("[A-Za-z0-9_-]{1,80}");
    for (const picture of PROFILE_PICTURES) for (const color of PICTURE_COLORS) expect(at(readyPictureFile({ picture, color }, Date.now()))).toMatch(rule);
    expect(at(bookplatePictureFile(Date.now()))).toMatch(rule);
  });

  it("puts the bookplate in the picture's place only when it is the picture, or there is none", () => {
    expect(bookplateIsPicture(null)).toBe(true);
    expect(bookplateIsPicture(at("bookplate-1.png"))).toBe(true);
    expect(bookplateIsPicture(at("1.jpg"))).toBe(false);
    expect(bookplateIsPicture(at("ready-cat-brick-1.png"))).toBe(false);
  });
});

describe("the drawings", () => {
  it("paint every layer, in colors and paths both apps can draw", () => {
    for (const picture of PROFILE_PICTURES)
      for (const color of PICTURE_COLORS)
        for (const layer of pictureLayers({ picture, color })) {
          expect(layer.d).toMatch(/^M[-MLCZ0-9. ]+$/);
          for (const paint of [layer.fill, layer.stroke]) expect(paint).toMatch(/^(none|#[0-9a-f]{6})$/);
          expect(layer.fill !== "none" || (layer.stroke !== "none" && layer.strokeWidth > 0)).toBe(true);
        }
  });

  it("are named for screen readers", () => {
    expect(readyPictureLabel({ picture: "lamp", color: "ink" })).toBe("Reading lamp on ink");
  });
});

describe("the picture a new member starts with", () => {
  it("follows from their id, on both apps", () => {
    // ios/AuroraTests/ProfilePictureTests.swift checks the same ones.
    expect(starterPicture("1c1d5f0e-0000-4000-8000-000000000001")).toEqual(starterPicture("1C1D5F0E-0000-4000-8000-000000000001"));
    expect(["1c1d5f0e-0000-4000-8000-000000000001", "7b0c4c7e-93a5-4c3e-9f0e-2f6f4f0b7a11", "f2a9a3d4-5b6c-4d7e-8f90-a1b2c3d4e5f6"].map((id) => Object.values(starterPicture(id)).join(" "))).toEqual(STARTERS);
  });

  it("spreads people over all of them", () => {
    const seen = new Set(Array.from({ length: 2000 }, (_, i) => Object.values(starterPicture(`00000000-0000-4000-8000-${String(i * 7919).padStart(12, "0")}`)).join(" ")));
    expect(seen.size).toBe(PROFILE_PICTURES.length * PICTURE_COLORS.length);
  });
});

const STARTERS = ["stack plum", "cat ink", "worm brick"];

describe("the iPhone app's copy", () => {
  it("has the same drawings, colors and names", () => {
    const swift = read("ios/Aurora/Domain/ProfilePicture.swift");
    expect(swift).toContain(`case ${PROFILE_PICTURES.join(", ")}\n`);
    expect(swift).toContain(`case ${PICTURE_COLORS.join(", ")}\n`);
    const shownIn = swift.slice(swift.indexOf("var shownIn: Tint"));
    for (const picture of PROFILE_PICTURES) expect(shownIn).toContain(`case .${picture}: .${PICTURE_SHOWN_IN[picture]}\n`);
    expect(swift).toContain(`static let fileSize = ${PICTURE_FILE_SIZE}`);
    for (const p of PROFILE_PICTURES) expect(swift, p).toContain(`case .${p}: "${PICTURE_LABELS[p]}"`);
    for (const c of PICTURE_COLORS) {
      expect(swift, c).toContain(`case .${c}: "${PICTURE_COLOR_LABELS[c]}"`);
      const paints = Object.entries(PICTURE_PAINTS[c]).map(([k, v]) => `"${k}": "${v}"`);
      expect(swift, c).toContain(`case .${c}: [${paints.join(", ")}]`);
    }
    for (const [frame, scale] of Object.entries(BOOKPLATE_PICTURE_SCALE)) expect(swift, frame).toContain(`case .${frame}: ${scale}\n`);

    const art = read("ios/Aurora/Domain/ProfilePictureArt.swift");
    for (const p of PROFILE_PICTURES) {
      const block = art.slice(art.indexOf(`"${p}": [`)).split("\n        ],")[0];
      const layers = PROFILE_PICTURE_ART[p] as readonly PictureLayer[];
      expect(block.match(/Layer\(/g), p).toHaveLength(layers.length);
      const lines = layers.map((layer) => {
        const parts = [`d: "${layer.d}"`];
        if (layer.fill) parts.push(`fill: "${layer.fill}"`);
        if (layer.stroke) parts.push(`stroke: "${layer.stroke}"`, `width: ${layer.width}`);
        if (layer.opacity != null) parts.push(`opacity: ${layer.opacity}`);
        return `            Layer(${parts.join(", ")}),`;
      });
      expect(block, p).toContain(lines.join("\n"));
    }
  });
});
