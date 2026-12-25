import sharp from "sharp";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { BOOKPLATE_FRAMES, BOOKPLATE_PAPER, INK_COLORS, type Bookplate } from "@/domain/bookplate";
import { PICTURE_PAINTS, PROFILE_PICTURES, pictureKind } from "@/domain/profile-picture";

vi.mock("server-only", () => ({}));
vi.mock("@/lib/env", () => ({ publicEnv: () => ({ NEXT_PUBLIC_SUPABASE_URL: "https://x.supabase.co" }) }));
const { chooseReadyPicture, refreshBookplatePicture, renderBookplatePicture, renderReadyPicture, setPicture } = await import("./profile-picture");

const ME = "1c1d5f0e-0000-4000-8000-000000000001";
const FOLDER = `https://x.supabase.co/storage/v1/object/public/avatars/${ME}/`;
const plate: Bookplate = { frame: "plate", ink: "navy", motif: "cat", initials: "CA" };

async function pixels(image: ArrayBuffer) {
  const { data, info } = await sharp(Buffer.from(image)).removeAlpha().raw().toBuffer({ resolveWithObject: true });
  expect([info.width, info.height]).toEqual([512, 512]);
  /** The color at a spot in the 100 by 100 box. */
  return (x: number, y: number) => {
    const i = (Math.round(y * 5.12) * info.width + Math.round(x * 5.12)) * 3;
    return `#${[...data.subarray(i, i + 3)].map((n) => n.toString(16).padStart(2, "0")).join("")}`;
  };
}

describe("drawing the image", () => {
  it("draws each ready-made picture on its color, edge to edge, small enough to keep", async () => {
    for (const picture of PROFILE_PICTURES) {
      const image = await renderReadyPicture({ picture, color: "teal" });
      expect(image.byteLength, picture).toBeLessThan(200_000);
      const at = await pixels(image);
      expect(at(1, 1), picture).toBe(PICTURE_PAINTS.teal.back);
    }
    // The bookworm's face.
    expect((await pixels(await renderReadyPicture({ picture: "worm", color: "teal" })))(51, 58)).toBe("#94c264");
  }, 20_000);

  it("draws a bookplate whole inside the circle, on its own paper", async () => {
    for (const frame of BOOKPLATE_FRAMES) {
      const at = await pixels(await renderBookplatePicture({ ...plate, frame }));
      expect(at(1, 1), frame).toBe(BOOKPLATE_PAPER);
      // Nothing inked past the circle a picture is cropped to.
      for (let a = 0; a < 360; a += 3) expect(at(50 + 49.4 * Math.cos((a * Math.PI) / 180), 50 + 49.4 * Math.sin((a * Math.PI) / 180)), `${frame} at ${a}`).not.toBe(INK_COLORS.navy);
    }
  }, 20_000);
});

describe("saving it", () => {
  let profile: { avatar_url: string | null; bookplate: unknown };
  let files: string[];
  let fail: { upload?: boolean; update?: boolean };
  const client = () =>
    ({
      from: () => ({
        update: (row: { avatar_url: string | null }) => ({
          eq: async () => {
            if (fail.update) return { error: { message: "no" } };
            profile = { ...profile, ...row };
            return { error: null };
          },
        }),
        select: () => ({ eq: () => ({ maybeSingle: async () => ({ data: profile, error: null }) }) }),
      }),
      storage: {
        from: () => ({
          upload: async (path: string) => {
            if (fail.upload) return { error: { message: "no" } };
            files.push(path);
            return { error: null };
          },
          list: async () => ({ data: files.map((f) => ({ name: f.split("/")[1] })) }),
          remove: async (paths: string[]) => {
            files = files.filter((f) => !paths.includes(f));
            return { error: null };
          },
        }),
      },
    }) as unknown as Parameters<typeof setPicture>[0];

  beforeEach(() => {
    profile = { avatar_url: `${FOLDER}1.jpg`, bookplate: null };
    files = [`${ME}/1.jpg`];
    fail = {};
    vi.useFakeTimers({ toFake: ["Date"], now: 1766627000123 });
  });
  afterEach(() => void vi.useRealTimers());

  it("points the profile at the new image and removes the old one", async () => {
    const url = await chooseReadyPicture(client(), ME, { picture: "owl", color: "moss" });
    expect(url).toBe(`${FOLDER}ready-owl-moss-1766627000123.png`);
    expect(profile.avatar_url).toBe(url);
    expect(files).toEqual([`${ME}/ready-owl-moss-1766627000123.png`]);
  });

  it("keeps the picture you had when the new one can't be saved", async () => {
    fail = { upload: true };
    expect(await chooseReadyPicture(client(), ME, { picture: "owl", color: "moss" })).toBeNull();
    fail = { update: true };
    expect(await chooseReadyPicture(client(), ME, { picture: "owl", color: "moss" })).toBeNull();
    expect(profile.avatar_url).toBe(`${FOLDER}1.jpg`);
    expect(files).toContain(`${ME}/1.jpg`);
  });

  it("only takes a picture from your own folder", async () => {
    expect(await setPicture(client(), ME, "https://elsewhere.example/1.jpg")).toBe(false);
    expect(profile.avatar_url).toBe(`${FOLDER}1.jpg`);
    expect(await setPicture(client(), ME, null)).toBe(true);
    expect(profile.avatar_url).toBeNull();
    expect(files).toEqual([]);
  });

  it("follows an edited bookplate only when the bookplate is your picture", async () => {
    profile.bookplate = { frame: "seal", ink: "plum", motif: "owl", initials: "CA" };
    await refreshBookplatePicture(client(), ME);
    expect(profile.avatar_url).toBe(`${FOLDER}1.jpg`);
    profile.avatar_url = `${FOLDER}bookplate-5.png`;
    await refreshBookplatePicture(client(), ME);
    expect(profile.avatar_url).toBe(`${FOLDER}bookplate-1766627000123.png`);
    expect(pictureKind(profile.avatar_url).kind).toBe("bookplate");
    // Taken off: back to initials.
    profile.bookplate = null;
    await refreshBookplatePicture(client(), ME);
    expect(profile.avatar_url).toBeNull();
  });
});
