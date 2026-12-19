/**
 * A small RFC 4180 CSV reader: quoted fields, doubled quotes, commas and line breaks inside
 * quotes, CRLF or LF, and a leading byte-order mark. Enough for Goodreads and StoryGraph
 * exports without a dependency.
 */
export function parseCsv(text: string): string[][] {
  const rows: string[][] = [];
  let row: string[] = [];
  let field = "";
  let quoted = false;
  let i = text.charCodeAt(0) === 0xfeff ? 1 : 0;

  const endField = () => {
    row.push(field);
    field = "";
  };
  const endRow = () => {
    endField();
    // Skip blank lines.
    if (row.length > 1 || row[0] !== "") rows.push(row);
    row = [];
  };

  for (; i < text.length; i++) {
    const ch = text[i];
    if (quoted) {
      if (ch === '"') {
        if (text[i + 1] === '"') {
          field += '"';
          i++;
        } else {
          quoted = false;
        }
      } else {
        field += ch;
      }
    } else if (ch === '"' && field === "") {
      quoted = true;
    } else if (ch === ",") {
      endField();
    } else if (ch === "\n" || ch === "\r") {
      if (ch === "\r" && text[i + 1] === "\n") i++;
      endRow();
    } else {
      field += ch;
    }
  }
  if (field !== "" || row.length > 0) endRow();
  return rows;
}

/** Real exports have a few dozen columns and a few thousand books; anything far past that isn't one. */
export const CSV_LIMITS = { columns: 100, rows: 20_000, cell: 10_000 };

export class CsvTooLargeError extends Error {}

/**
 * Rows as objects keyed by the header row (headers trimmed). Refuses files with more columns
 * or rows than CSV_LIMITS (or `maxRows`, for a listening log), and cuts every cell to CSV_LIMITS.cell characters, so one upload
 * can't make the server build millions of objects or run patterns over megabyte cells.
 */
export function csvRecords(text: string, maxRows: number = CSV_LIMITS.rows): { headers: string[]; records: Record<string, string>[] } {
  const [head, ...body] = parseCsv(text);
  if (!head) return { headers: [], records: [] };
  if (head.length > CSV_LIMITS.columns) throw new CsvTooLargeError(`more than ${CSV_LIMITS.columns} columns`);
  if (body.length > maxRows) throw new CsvTooLargeError(`more than ${maxRows} rows`);
  const headers = head.map((h) => h.trim());
  const records = body.map((cells) => Object.fromEntries(headers.map((h, i) => [h, (cells[i] ?? "").slice(0, CSV_LIMITS.cell)])));
  return { headers, records };
}
