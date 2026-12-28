import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { pathToFileURL } from "node:url";

/**
 * What a failing Android build or test does to a change (.github/workflows/android.yml). Until
 * the Android app is public, a change to the website or iPhone app goes through with a warning.
 */
export function verdict(files, androidPublic) {
  if (androidPublic) return { passes: false, says: "::error::Android is public, so it can't fall behind. See the step above." };
  const own = files.some((file) => file.startsWith("android/") || file === ".github/workflows/android.yml" || file === ".github/scripts/android-verdict.mjs");
  if (own || files.length === 0) return { passes: false, says: "::error::This change to the Android app doesn't pass. See the step above." };
  return {
    passes: true,
    says: "::warning::Android has to catch up with this change: its build or tests fail now. That doesn't hold the change up until the Android app is public.",
  };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  // The commit under test is a merge (or one squashed commit on main): what it adds to its first parent.
  const files = execFileSync("git", ["diff", "--name-only", "HEAD^1", "HEAD"], { encoding: "utf8" }).split("\n").filter(Boolean);
  const { passes, says } = verdict(files, /ANDROID_PUBLIC = true/.test(readFileSync("src/domain/app-features.ts", "utf8")));
  console.log(says);
  process.exitCode = passes ? 0 : 1;
}
