import { expect, test } from "./readers";

test("Make it yours has a picture step, where a drawing opens the picker on it", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  await page.goto("/make-it-yours");
  for (const step of ["Pick your favorite books", "Pick a theme", "Choose your picture"]) {
    await page.getByRole("button", { name: "Next" }).click();
    await expect(page.getByRole("heading", { name: step })).toBeVisible();
  }
  await page.getByRole("button", { name: "Fox on ink" }).click();
  const picker = page.getByRole("dialog", { name: "Profile picture" });
  await expect(picker.getByRole("button", { name: "Fox" })).toHaveAttribute("aria-pressed", "true");
  await expect(picker.getByRole("button", { name: "Ink" })).toHaveAttribute("aria-pressed", "true");
  await picker.getByRole("button", { name: "Save picture" }).click();
  await expect(picker).toHaveCount(0);
  await expect(page.locator('main img[src*="/ready-fox-ink-"]').first()).toBeVisible();
  await expect(page.getByRole("button", { name: "Change picture" })).toBeVisible();
});

test("a reader picks a ready-made picture, and the picker opens on it next time", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  await page.goto("/settings");
  await page.getByRole("button", { name: "Add a picture" }).click();
  const picker = page.getByRole("dialog", { name: "Profile picture" });
  const save = picker.getByRole("button", { name: "Save picture" });
  await expect(save).toBeDisabled();
  await picker.getByRole("button", { name: "Rose" }).click();
  await picker.getByRole("button", { name: "Owl" }).click();
  await save.click();
  await expect(picker).toHaveCount(0);
  await expect(page.locator('main img[src*="/ready-owl-rose-"]').first()).toBeVisible();

  await page.reload();
  await page.getByRole("button", { name: "Change picture" }).click();
  await expect(picker.getByRole("button", { name: "Owl" })).toHaveAttribute("aria-pressed", "true");
  await expect(picker.getByRole("button", { name: "Rose" })).toHaveAttribute("aria-pressed", "true");
  await expect(save).toBeDisabled();
  await page.keyboard.press("Escape");
  await expect(picker).toHaveCount(0);

  await page.getByRole("button", { name: "Remove", exact: true }).click();
  await expect(page.getByRole("button", { name: "Add a picture" })).toBeVisible();
});
