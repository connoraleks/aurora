import { releasesFromFiles, type WhatsNewEntry } from "./whats-new";

/**
 * Every "What's new" entry, newest first, from the files in `whats-new/`. Apart from whats-new.ts so
 * the pop-up's code in the browser doesn't carry the whole list.
 */
export const WHATS_NEW = releasesFromFiles(
  import.meta.glob<WhatsNewEntry>("./whats-new/*.ts", { eager: true, import: "default" }),
);
