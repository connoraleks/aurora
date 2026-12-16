export interface PublicEnv {
  NEXT_PUBLIC_SUPABASE_URL: string;
  NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY: string;
  NEXT_PUBLIC_SITE_URL: string;
}

let cached: PublicEnv | undefined;

const isUrl = (value: string | undefined): value is string => {
  if (!value) return false;
  try {
    new URL(value);
    return true;
  } catch {
    return false;
  }
};

/**
 * Public (browser-safe) configuration. Each variable is referenced literally so
 * Next.js can inline it into client bundles. Checked by hand rather than with zod: this file
 * is in every page's browser code (through the Supabase browser client), and zod alone was
 * about 60 KB of it.
 */
export function publicEnv(): PublicEnv {
  if (cached) return cached;
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY;
  const site = process.env.NEXT_PUBLIC_SITE_URL || undefined;
  const problems = [
    !isUrl(url) && "NEXT_PUBLIC_SUPABASE_URL: Invalid URL",
    !(key && key.length >= 20) &&
      "NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY: Too small: expected string to have >=20 characters",
    site !== undefined && !isUrl(site) && "NEXT_PUBLIC_SITE_URL: Invalid URL",
  ].filter(Boolean);
  if (problems.length > 0) {
    throw new Error(
      `Missing or invalid Supabase settings. Copy .env.example to .env.local and fill it in.\n${problems.map((p) => `✖ ${p}`).join("\n")}`,
    );
  }
  cached = {
    NEXT_PUBLIC_SUPABASE_URL: url!,
    NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY: key!,
    NEXT_PUBLIC_SITE_URL: site ?? "http://localhost:3000",
  };
  return cached;
}
