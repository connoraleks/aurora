import { readFile } from "node:fs/promises";
import { SourceMap } from "node:module";
import { join } from "node:path";
import { gunzipSync } from "node:zlib";
import { REPORTS_PER_SERVER, envelope, parseStack, reportGate, reportSettings, serverReport, type Frame } from "@/domain/error-reports";
import { USAGE_STATS_OPT_OUT, usageCookieOff } from "@/domain/usage-stats";
import { SERVER_MAPS_DIR, mapFileName } from "../../scripts/server-source-maps.mjs";

/**
 * Sends a server error to Sentry. What a report holds is decided in
 * src/domain/error-reports.ts: the route's pattern, never the address, the request or who sent it.
 */
const gate = reportGate(REPORTS_PER_SERVER);

function switchedOff(cookie: string | string[] | undefined): boolean {
  const all = (Array.isArray(cookie) ? cookie.join("; ") : (cookie ?? "")).split(/; */);
  return all.some((part) => part.startsWith(`${USAGE_STATS_OPT_OUT}=`) && usageCookieOff(part.slice(USAGE_STATS_OPT_OUT.length + 1)));
}

const maps = new Map<string, Promise<SourceMap | null>>();

/** The source map of a built file, read the first time an error passes through it. */
function mapFor(built: string): Promise<SourceMap | null> {
  const known = maps.get(built);
  if (known) return known;
  const loading = readFile(join(process.cwd(), ".next", SERVER_MAPS_DIR, mapFileName(built))).then(
    (zipped) => new SourceMap(JSON.parse(gunzipSync(zipped).toString("utf8"))),
    () => null,
  );
  maps.set(built, loading);
  return loading;
}

/** Turns "chunk 12, line 1, column 6528" into the file and line it was written on. */
async function toSource(frame: Frame): Promise<Frame> {
  const built = /\.next\/(?:dev\/)?server\/(.+\.js)$/.exec(frame.file)?.[1];
  if (!built) return frame;
  const map = await mapFor(built);
  const entry = map?.findEntry(frame.line - 1, frame.column - 1);
  if (!entry || !("originalSource" in entry) || !entry.originalSource) return frame;
  // Sources are written relative to the map's own folder: "../../../src/lib/data.ts".
  const file = entry.originalSource.replace(/^(?:\.\.\/)+/, "");
  return { ...frame, file, line: entry.originalLine + 1, column: entry.originalColumn + 1 };
}

export async function sendServerError(error: unknown, cookie: string | string[] | undefined, context: { routePath: string; routeType: string }) {
  try {
    const settings = reportSettings();
    if (!settings.environment || switchedOff(cookie)) return;
    const stack = error instanceof Error ? (error.stack ?? "") : "";
    const frames = await Promise.all(parseStack(stack).map(toSource));
    const report = serverReport(error, context, frames, settings);
    if (!report || !gate(report)) return;
    const { url, body } = envelope(report);
    await fetch(url, { method: "POST", body, signal: AbortSignal.timeout(3000) });
  } catch {
    // Reports are best-effort: a failure here must never add to the one being reported.
  }
}
