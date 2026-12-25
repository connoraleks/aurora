import type { Locator } from "@playwright/test";
import { expect, test, yourPage } from "./readers";

/** The color near the picture's top left corner, where only its background is drawn. */
const corner = (picture: Locator) =>
  picture.evaluate((img: HTMLImageElement) => {
    const canvas = document.createElement("canvas");
    canvas.width = img.naturalWidth;
    canvas.height = img.naturalHeight;
    const pen = canvas.getContext("2d")!;
    pen.drawImage(img, 0, 0);
    return [...pen.getImageData(12, 12, 1, 1).data].slice(0, 3);
  });

test("the library card wears the theme you saved, and opens in Night or Paper like your app", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  await page.goto("/profile/customize/theme");
  await page.getByLabel("Backdrop color, as a hex code").fill("#005871");
  await page.getByLabel("Accent color, as a hex code").fill("#c1fffe");
  await page.getByRole("button", { name: "Paper", exact: true }).click();
  await page.getByRole("button", { name: "Save", exact: true }).click();
  // Saving goes back to where you came from.
  await page.waitForURL((url) => !url.pathname.startsWith("/profile/customize"));

  await page.goto(await yourPage(page));
  await page.getByRole("button", { name: "Library card" }).click();
  await expect(page.getByRole("button", { name: "Paper", exact: true })).toHaveAttribute("aria-pressed", "true");
  const front = page.getByRole("img", { name: "Your library card, with your name, on a picture to share" });
  await expect(front).toBeVisible({ timeout: 20_000 });
  expect(await corner(front)).toEqual([0x00, 0x58, 0x71]);

  await page.getByRole("button", { name: "Night", exact: true }).click();
  await expect(front).toBeVisible({ timeout: 20_000 });
  expect(await corner(front)).toEqual([0x00, 0x58, 0x71]);
});
