import { addToLibrary, befriend, expect, test, yourPage } from "./readers";

test("what you put on your page stays there when you change something else, and friends see it", async ({ reader }) => {
  const [{ page: robin }, { page: sage }] = await Promise.all([reader("Robin Tester"), reader("Sage Tester")]);
  await addToLibrary(robin, "The Lantern Keeper");
  await befriend(sage, robin);
  const line = "Chapter 12, do not talk to me";
  await robin.goto("/profile/customize");
  await robin.getByRole("button", { name: /^Status line/ }).click();
  await robin.getByRole("textbox", { name: "Status line" }).fill(line);
  await robin.getByRole("button", { name: "Save my page" }).click();
  await expect(robin.getByText("Saved. Your page is updated.")).toBeVisible();

  // Bookcase look saves the same page: nothing else on it may change.
  await robin.goto("/shelf");
  // The page notes that you were there once its scripts run (src/components/back-trail.tsx).
  await expect.poll(() => robin.evaluate(() => sessionStorage.getItem("aurora-back-trail"))).toContain('"/shelf"');
  await robin.goto("/profile/customize/bookcase");
  await robin.getByRole("button", { name: "Walnut", exact: true }).click();
  await robin.getByRole("button", { name: "Save", exact: true }).click();
  await robin.waitForURL("**/shelf"); // back to where you came from
  const page = await yourPage(robin);
  for (const who of [robin, sage]) {
    await who.goto(page);
    await expect(who.getByText(line).first()).toBeVisible();
    await expect(who.locator('[data-shelf-tiles][data-shelf="walnut"]').first()).toBeVisible();
  }
});
