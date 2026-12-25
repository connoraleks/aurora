import { addToLibrary, expect, logPage, test, yourPage } from "./readers";

test("friends see each other's reading only once the request is accepted", async ({ reader }) => {
  const [{ page: robin }, { page: sage }] = await Promise.all([reader("Robin Tester"), reader("Sage Tester")]);
  await addToLibrary(sage, "The Lantern Keeper");
  await logPage(sage, 96, 30);
  const sagesPage = await yourPage(sage);

  await robin.goto(sagesPage);
  await expect(robin.getByText("Sage Tester's shelf isn't shared with you.")).toBeVisible();
  await expect(robin.getByText("The Lantern Keeper")).toHaveCount(0);
  await robin.getByRole("button", { name: "Add friend" }).click();
  await expect(robin.getByRole("button", { name: "Cancel request" })).toBeVisible();

  await sage.goto("/friends");
  await sage.getByRole("listitem").filter({ hasText: "Friend request" }).getByRole("button", { name: "Accept" }).click();
  await expect(sage.getByText("Friend request")).toHaveCount(0);

  await robin.goto(sagesPage);
  await expect(robin.getByRole("main").getByText("The Lantern Keeper").first()).toBeVisible();
  await robin.goto("/friends");
  await expect(robin.getByRole("main").getByRole("link", { name: "The Lantern Keeper", exact: true }).first()).toBeVisible();
});
