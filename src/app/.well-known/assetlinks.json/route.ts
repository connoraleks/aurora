/** A key's SHA-256 fingerprint, as Google Play and keytool print it. */
const FINGERPRINT = /^[0-9A-F]{2}(:[0-9A-F]{2}){31}$/;

/**
 * Lets the Android app open links to the pages it has (its AndroidManifest.xml names them) and
 * share saved passwords with this site.
 * ANDROID_APP_CERTS is the fingerprints of the keys it is signed with, separated by commas;
 * without one there is nothing to serve.
 */
export function GET() {
  const keys = (process.env.ANDROID_APP_CERTS ?? "")
    .split(",")
    .map((key) => key.trim().toUpperCase())
    .filter((key) => FINGERPRINT.test(key));
  if (keys.length === 0) return new Response("Not found", { status: 404 });
  return Response.json([
    // The app points back at this file, so the site has to be in it too for saved passwords.
    { relation: ["delegate_permission/common.get_login_creds"], target: { namespace: "web", site: "https://bookworms.live" } },
    {
      relation: ["delegate_permission/common.handle_all_urls", "delegate_permission/common.get_login_creds"],
      target: { namespace: "android_app", package_name: "live.bookworms.app", sha256_cert_fingerprints: keys },
    },
  ]);
}
