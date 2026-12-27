import { befriend, expect, test, yourPage } from "./readers";

test("friends write to each other, and a new message shows until it's read", async ({ reader }) => {
  const [{ page: robin }, { page: sage }] = await Promise.all([reader("Robin Tester"), reader("Sage Tester")]);
  await befriend(robin, sage);
  await robin.goto(await yourPage(sage));
  await robin.getByRole("link", { name: "Message", exact: true }).click();
  await robin.waitForURL("**/messages/*");
  const write = robin.getByRole("textbox", { name: "Message Sage Tester" });
  await write.fill("Have you met the lamp yet?");
  await robin.getByRole("button", { name: "Send", exact: true }).click();
  await expect(robin.getByRole("log").getByText("Have you met the lamp yet?")).toBeVisible();
  await expect(write).toHaveValue("");

  // Sage sees one waiting, reads it and answers.
  await sage.goto("/friends");
  const tab = sage.getByRole("navigation", { name: "Social" }).getByRole("link", { name: /^Messages/ });
  await expect(tab).toContainText("1");
  await tab.click();
  await sage.waitForURL("**/messages"); // Friends lists Robin too
  await sage.getByRole("main").getByRole("link", { name: /Robin Tester/ }).click();
  await expect(sage.getByRole("log").getByText("Have you met the lamp yet?")).toBeVisible();
  await sage.getByRole("textbox", { name: "Message Robin Tester" }).fill("Tonight!");
  await sage.getByRole("button", { name: "Send", exact: true }).click();
  await expect(sage.getByRole("log").getByText("Tonight!")).toBeVisible();
  await sage.goto("/friends");
  await expect(sage.getByRole("heading", { level: 1 }).first()).toBeVisible();
  await expect(tab).not.toContainText("1");

  await robin.reload();
  await expect(robin.getByRole("log").getByText("Tonight!")).toBeVisible();
});
