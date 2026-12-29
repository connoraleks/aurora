/**
 * Lets the iPhone app share saved passwords with this site (iCloud Keychain AutoFill) and
 * open club invites, book pages, readers' pages, shared shelves and club goals in the app (universal links) when it's installed.
 * APPLE_APP_ID is "<team id>.com.connoraleks.aurora"; without it there is nothing to serve.
 */
export function GET() {
  const appId = process.env.APPLE_APP_ID?.trim();
  if (!appId) return new Response("Not found", { status: 404 });
  return Response.json({
    webcredentials: { apps: [appId] },
    applinks: {
      details: [
        {
          appIDs: [appId],
          components: [
            { "/": "/join/*", comment: "Club invites" },
            { "/": "/books/*", comment: "Book pages" },
            { "/": "/people/*", comment: "A reader's page, the address on their library card" },
            { "/": "/shelves/*", comment: "A shelf's own page, the address a shared shelf goes out with" },
            { "/": "/goal", comment: "The year's reading goal, your club's or your own (the App Store event's link)" },
            { "/": "/clubs/*/goal", comment: "A club's reading goal" },
            { "/": "/audible", comment: "How to log Audible from a screenshot (opens the steps in the app)" },
          ],
        },
      ],
    },
  });
}
