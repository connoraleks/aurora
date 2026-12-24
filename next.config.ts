import type { NextConfig } from "next";
import { keepServerSourceMaps } from "./scripts/server-source-maps.mjs";

const securityHeaders = [
  { key: "X-Content-Type-Options", value: "nosniff" },
  { key: "X-Frame-Options", value: "DENY" },
  { key: "Referrer-Policy", value: "strict-origin-when-cross-origin" },
  { key: "Permissions-Policy", value: "camera=(), microphone=(), geolocation=()" },
  { key: "Strict-Transport-Security", value: "max-age=63072000; includeSubDomains; preload" },
];

const nextConfig: NextConfig = {
  poweredByHeader: false,
  // Source maps for the scripts browsers load, so an error report names the real file and line.
  // The code is public already (the repository is).
  productionBrowserSourceMaps: true,
  // The same for server code: see scripts/server-source-maps.mjs.
  compiler: { runAfterProductionCompile: keepServerSourceMaps },
  env: {
    // The commit this build came from, so an open tab can tell when the live site is newer
    // (src/components/update-ready.tsx). Empty outside Vercel, which turns that check off.
    AURORA_WEB_BUILD: process.env.VERCEL_GIT_COMMIT_SHA ?? "",
    // Error reports go out from the live site only. Build with ERROR_REPORTS_TEST=1 to try them
    // elsewhere; those are marked "test" in Sentry. Empty = nothing is sent.
    AURORA_ERROR_REPORTS: process.env.VERCEL_ENV === "production" ? "production" : process.env.ERROR_REPORTS_TEST ? "test" : "",
  },
  turbopack: {
    rules: {
      "*.css": { loaders: ["@tailwindcss/turbopack"], as: "*.css" },
    },
  },
  async headers() {
    return [{ source: "/:path*", headers: securityHeaders }];
  },
};

export default nextConfig;
