// Any export file a reader picks, as bytes: a Goodreads, StoryGraph or Hardcover CSV, an
// Audible CSV, or Amazon's Audible zip (which may arrive as "File_000" with no extension, so
// zips are known by their first bytes, not their name). The website reads files with this in
// the browser; the iPhone app sends them to /api/v1/imports/parse, which uses it too.

import { audibleCsv, audibleZip } from "./audible-export";
import { csvRecords } from "./csv";
import { detectSource, parseExport, type ParsedExport } from "./imports";
import { decodeText, isZip } from "./zip";

export async function readExportFile(bytes: Uint8Array, name: string): Promise<ParsedExport> {
  if (isZip(bytes)) return audibleZip(bytes);
  const text = decodeText(bytes);
  // Goodreads' and the others' columns are certain; Audible's are matched more loosely, so they go second.
  const headers = csvRecords(text.split(/\r?\n/, 1)[0] ?? "", 0).headers;
  if (detectSource(headers)) return parseExport(text);
  return audibleCsv(name, text) ?? parseExport(text);
}
