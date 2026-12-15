import { Suspense } from "react";
import { UsageStats } from "@/components/usage-stats";
import { accountAge } from "@/domain/usage-stats";
import { getMyProfile, getMySettings } from "@/lib/data";
import { getViewer } from "@/lib/supabase/server";
import { WEB_VERSION, hashUser, usageExcluded, usageStatsAppId } from "@/lib/usage-stats";

async function Mount() {
  const appId = usageStatsAppId();
  if (!appId) return null;
  const [viewer, profile, settings] = await Promise.all([getViewer(), getMyProfile(), getMySettings()]);
  if (!viewer || !profile) return null;
  const clientUser = hashUser(viewer.id);
  if (usageExcluded(clientUser)) return null;
  return (
    <UsageStats
      appId={appId}
      clientUser={clientUser}
      testMode={process.env.VERCEL_ENV !== "production"}
      version={WEB_VERSION}
      accountAge={accountAge(profile.created_at)}
      off={!settings.share_usage_stats}
    />
  );
}

/**
 * Usage stats for a signed-in reader: put this once on any page outside the signed-in layout
 * that should count (Welcome, Join a club). Shows nothing, sends nothing while signed out,
 * and never holds the page up.
 */
export function UsageStatsMount() {
  return (
    <Suspense fallback={null}>
      <Mount />
    </Suspense>
  );
}
