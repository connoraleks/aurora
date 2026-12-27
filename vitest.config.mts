import { fileURLToPath } from "node:url";
import { defineConfig } from "vitest/config";

export default defineConfig({
  resolve: {
    alias: { "@": fileURLToPath(new URL("./src", import.meta.url)) },
  },
  test: {
    projects: [
      { extends: true, test: { name: "unit", include: ["src/**/*.test.ts", ".github/scripts/*.test.mjs", "home-server/*.test.mjs"] } },
      {
        extends: true,
        test: {
          name: "db",
          include: ["supabase/tests/**/*.test.ts"],
          testTimeout: 30_000,
          hookTimeout: 60_000,
          // Each file builds its own database, but the shim creates cluster-wide roles
          // (anon, authenticated), which races when files run in parallel on a fresh server.
          fileParallelism: false,
        },
      },
    ],
  },
});
