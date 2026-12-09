/**
 * Lets the iPhone app share saved passwords with this site (iCloud Keychain AutoFill).
 * APPLE_APP_ID is "<team id>.com.connoraleks.aurora"; without it there is nothing to serve.
 */
export function GET() {
  const appId = process.env.APPLE_APP_ID?.trim();
  if (!appId) return new Response("Not found", { status: 404 });
  return Response.json({ webcredentials: { apps: [appId] } });
}
