import "server-only";

import { parseAuthSettings, type AuthProviders } from "@/domain/auth";
import { publicEnv } from "@/lib/env";

/**
 * Apple and Google buttons appear once the provider is switched on in Supabase, so turning one
 * on needs no redeploy. Cached for five minutes; if Supabase can't be reached, no buttons.
 */
export async function getAuthProviders(): Promise<AuthProviders> {
  const env = publicEnv();
  try {
    const response = await fetch(`${env.NEXT_PUBLIC_SUPABASE_URL}/auth/v1/settings`, {
      headers: { apikey: env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY },
      next: { revalidate: 300 },
      signal: AbortSignal.timeout(3000),
    });
    if (!response.ok) return { apple: false, google: false };
    return parseAuthSettings(await response.json());
  } catch {
    return { apple: false, google: false };
  }
}
