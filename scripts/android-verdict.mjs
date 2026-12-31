import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { pathToFileURL } from "node:url";

/** What `npm run tokens` and `npm run reads` write inside android/. A website change that runs them isn't a change to the Android app. */
export const GENERATED = [
  "android/rules/src/main/kotlin/live/bookworms/rules/Tokens.kt",
  "android/rules/src/main/kotlin/live/bookworms/rules/Reads.kt",
  "android/app/src/main/res/raw/profile_pictures.json",
  "android/app/src/main/res/raw/bookplate_motifs.json",
];

/** Whether anyone can get the Android app, from the text of src/domain/app-features.ts. */
export function isPublic(features) {
  const said = /^export const ANDROID_PUBLIC\b[^=\n]*= *(true|false)\b/m.exec(features);
  // Not found is not "no": the day Android goes public, this has to notice.
  if (!said) throw new Error("src/domain/app-features.ts no longer says ANDROID_PUBLIC = true or false");
  return said[1] === "true";
}

/**
 * What a failing Android build or test does to a change (.github/workflows/android.yml). Until
 * the Android app is public, a change to the website or iPhone app goes through with a warning.
 */
export function verdict(files, androidPublic) {
  if (androidPublic) return { passes: false, says: "::error::Android is public, so it can't fall behind. See the step above." };
  const own = files.some((file) => (file.startsWith("android/") && !GENERATED.includes(file)) || file === ".github/workflows/android.yml" || file === "scripts/android-verdict.mjs");
  if (own || files.length === 0) return { passes: false, says: "::error::This change to the Android app doesn't pass. See the step above." };
  return {
    passes: true,
    says: "::warning::Android has to catch up with this change: its build or tests fail now. That doesn't hold the change up until the Android app is public.",
  };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  // The commit under test is a merge (or one squashed commit on main): what it adds to its first parent.
  const files = execFileSync("git", ["diff", "--name-only", "HEAD^1", "HEAD"], { encoding: "utf8" }).split("\n").filter(Boolean);
  const { passes, says } = verdict(files, isPublic(readFileSync("src/domain/app-features.ts", "utf8")));
  console.log(says);
  process.exitCode = passes ? 0 : 1;
}
