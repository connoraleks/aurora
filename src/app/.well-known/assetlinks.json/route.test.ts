import { afterEach, describe, expect, it, vi } from "vitest";
import { GET } from "./route";

const KEY = "14:6D:E9:83:C5:73:06:50:D8:EE:B9:95:2F:34:FC:64:16:A0:83:42:E6:1D:BE:A8:8A:04:96:B2:3F:CF:44:E5";
const OTHER = KEY.replace("14:", "FF:");

describe("assetlinks.json", () => {
  afterEach(() => vi.unstubAllEnvs());

  it("says nothing until the Android app has a signing key", () => {
    for (const none of [undefined, "", " , "]) {
      vi.stubEnv("ANDROID_APP_CERTS", none);
      expect(GET().status).toBe(404);
    }
  });

  it("names the app and each of its keys, for its links and for saved passwords", async () => {
    vi.stubEnv("ANDROID_APP_CERTS", `${KEY}, ${OTHER.toLowerCase()}`);
    const answer = GET();
    expect(answer.headers.get("content-type")).toContain("application/json");
    expect(await answer.json()).toEqual([
      { relation: ["delegate_permission/common.get_login_creds"], target: { namespace: "web", site: "https://bookworms.live" } },
      {
        relation: ["delegate_permission/common.handle_all_urls", "delegate_permission/common.get_login_creds"],
        target: { namespace: "android_app", package_name: "live.bookworms.app", sha256_cert_fingerprints: [KEY, OTHER] },
      },
    ]);
  });

  it("leaves out what isn't a fingerprint, so one slip doesn't break the links", async () => {
    vi.stubEnv("ANDROID_APP_CERTS", `SHA256: ${KEY}, ${KEY.slice(0, -3)}, ${OTHER}`);
    expect((await GET().json())[1].target.sha256_cert_fingerprints).toEqual([OTHER]);
    vi.stubEnv("ANDROID_APP_CERTS", "to do");
    expect(GET().status).toBe(404);
  });
});
