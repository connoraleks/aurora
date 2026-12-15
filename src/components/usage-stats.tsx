"use client";

import { usePathname } from "next/navigation";
import { useEffect } from "react";
import { screenName, type AccountAge, type StoreName, type UsagePayloads } from "@/domain/usage-stats";
import { saveSettingsAction } from "@/app/(app)/settings/actions";
import {
  configureUsage,
  currentScreen,
  deviceOptOutToCarryOver,
  storeUsageContext,
  storeUsageOptOut,
  switchMoved,
  trackClient,
  trackScreen,
  usageContext,
  useNoResultsSignal,
} from "@/lib/usage-client";

/**
 * Sets up usage stats for a signed-in reader and counts the screens they open (see
 * src/domain/usage-stats.ts for what's sent). Renders nothing. `off` is the account's own
 * switch (Settings → Help improve Book Worms, shared with the iPhone app): when it's off,
 * or there's no app id, nothing is sent.
 */
export function UsageStats({
  appId,
  clientUser,
  testMode,
  version,
  accountAge,
  off,
}: {
  appId: string;
  clientUser: string;
  testMode: boolean;
  version: string;
  accountAge: AccountAge;
  off: boolean;
}) {
  const pathname = usePathname();

  // The server reads two small cookies when an action sends a signal: the switch, and the
  // layout, theme and account age (three fixed words).
  useEffect(() => {
    if (deviceOptOutToCarryOver(off)) {
      // This browser said no before the switch was saved on the account: tell the account,
      // and send nothing meanwhile. Saving reloads the layout with `off` set.
      configureUsage(null);
      void saveSettingsAction({ share_usage_stats: false }).then((result) => {
        if (!result.error) switchMoved();
      });
      return;
    }
    storeUsageOptOut(off);
    if (off || !appId) {
      configureUsage(null);
      return;
    }
    configureUsage({ appId, clientUser, testMode, version, accountAge });
    const remember = () => storeUsageContext(usageContext(accountAge));
    remember();
    window.addEventListener("resize", remember);
    return () => {
      window.removeEventListener("resize", remember);
      configureUsage(null);
    };
  }, [appId, clientUser, testMode, version, accountAge, off]);

  useEffect(() => {
    if (!appId || off || !pathname) return;
    trackScreen(screenName(pathname));
  }, [appId, off, pathname]);

  return null;
}

/** Counts an error message appearing on screen. Never the message itself: only which screen. */
export function ErrorSignal() {
  useEffect(() => {
    trackClient("Error.shown", { "Screen.name": currentScreen() });
  }, []);
  return null;
}

/** A link out to a store or library (Get a copy). Counts the store's name when followed. */
export function StoreLink({ store, ...props }: { store: StoreName } & React.ComponentProps<"a">) {
  return <a {...props} onClick={() => trackClient("Store.opened", { "Store.name": store })} />;
}

/** Put where a server-rendered search shows "nothing found" (people search). The words are never sent. */
export function NoResultsSignal({ kind }: { kind: UsagePayloads["Search.noResults"]["Search.kind"] }) {
  useNoResultsSignal(kind, true);
  return null;
}
