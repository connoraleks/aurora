import { readFileSync, readdirSync, statSync } from "node:fs";
import { join } from "node:path";

/**
 * Reads the website's, the iPhone app's and the Android app's source and says what each one
 * asks the database for: which columns of which table, and which database functions. Nothing
 * here runs in the app; `shared-reads.test.ts` uses it to notice when they start asking for
 * different things.
 *
 * It follows a column list through the ways this codebase writes one: typed in place, kept in
 * a constant (`SHELF_COLUMNS`, `Self.shelfColumns`), put together from pieces
 * (`${A}, ${B}`, `"\(a), \(b)"`, `"$A, b"`, `a + b`, `x ? a : b`), or handed to a small local helper
 * (`const read = (columns: string) => ...`) that is then called with each list.
 */

export type Reads = {
  /** table → column → the first place that reads it. `*` stands for every column. */
  tables: Map<string, Map<string, string>>;
  /** function name → the first place that calls it. */
  functions: Map<string, string>;
  /** Column lists this could not follow, as "file:line name". */
  unread: string[];
  /** Every read, with its column list written out. */
  sites: { where: string; table: string; list: string; written: string; path: string; start: number; end: number }[];
  /** All the source that was read, to look a name up in. */
  text: string;
};

const SKIP_DIRS = /^(node_modules|\.next|build|Packages|AuroraTests|Debug|Preview Content)$/;

export function sources(dir: string, extensions: string[], out: string[] = []): string[] {
  for (const name of readdirSync(dir)) {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) {
      if (!SKIP_DIRS.test(name)) sources(path, extensions, out);
    } else if (extensions.some((e) => name.endsWith(e)) && !/\.test\.tsx?$/.test(name)) {
      out.push(path);
    }
  }
  return out;
}

/** Names PostgREST accepts where a table would go, and the table each one stands for. */
const RELATIONS: Record<string, string> = { shown_book: "books" };

const LITERAL = /"((?:[^"\\\n]|\\.)*)"|`((?:[^`\\]|\\.)*)`/g;
const WORDS_THAT_ARE_NOT_NAMES = new Set(["true", "false", "null", "nil", "undefined", "Self", "self", "as", "const", "string", "String"]);

/** The rest of a statement that starts at `from`: lines join while one ends, or the next begins, mid-expression. */
function statement(text: string, from: number): string {
  const lines = text.slice(from).split("\n");
  let out = lines[0];
  for (let i = 1; i < lines.length; i++) {
    const before = out.trimEnd();
    const next = lines[i].trim();
    const open = (before.match(/\[/g)?.length ?? 0) > (before.match(/\]/g)?.length ?? 0);
    if (open || before === "" || /[=+?:(,]$/.test(before) || /^[?:+]/.test(next)) out += "\n" + lines[i];
    else break;
  }
  return out;
}

/** The text between a call's parentheses, given the index just after the opening one. */
export function callArguments(text: string, open: number): string {
  let depth = 1;
  let quote: string | null = null;
  let i = open;
  for (; i < text.length && depth > 0; i++) {
    const ch = text[i];
    if (quote) {
      if (ch === "\\") i++;
      // A template or a Swift string can hold `${...}` / `\(...)`; those never hold a quote here.
      else if (ch === quote) quote = null;
    } else if (ch === '"' || ch === "`") quote = ch;
    else if (ch === "(") depth++;
    else if (ch === ")") depth--;
  }
  return text.slice(open, i - 1);
}

/** Splits at commas that sit outside brackets and quotes. */
export function topLevel(list: string): string[] {
  const out: string[] = [];
  let depth = 0;
  let quote: string | null = null;
  let current = "";
  for (let i = 0; i < list.length; i++) {
    const ch = list[i];
    if (quote) {
      current += ch;
      if (ch === "\\") current += list[++i] ?? "";
      else if (ch === quote) quote = null;
      continue;
    }
    if (ch === '"' || ch === "`") quote = ch;
    if ("([{".includes(ch)) depth++;
    if (")]}".includes(ch)) depth--;
    if (ch === "," && depth === 0) {
      out.push(current.trim());
      current = "";
    } else current += ch;
  }
  if (current.trim()) out.push(current.trim());
  return out;
}

type File = { path: string; text: string };

class Reader {
  /** Constants one file exports and another uses (`SHOWN_COVER`, `SocialAPI.person`). */
  private shared = new Map<string, { file: File; at: number }[]>();
  unread: string[] = [];

  constructor(private files: File[]) {
    for (const file of files) {
      for (const m of file.text.matchAll(/\b(?:export const|static let|const val)\s+(\w+)\b[^=\n]*=/g)) {
        this.shared.set(m[1], [...(this.shared.get(m[1]) ?? []), { file, at: m.index + m[0].length }]);
      }
    }
  }

  /** What `name` stands for at `at`: the nearest thing above that gives it a value. */
  private valueOf(file: File, name: string, at: number, depth: number, owner?: string): string | null {
    const { text } = file;
    // `Reads.person` names the type that holds it: look there, not at a `person` of this file.
    if (owner) {
      const declared = this.shared.get(name) ?? [];
      const theirs = declared.find((d) => new RegExp(`\\b(?:enum|struct|class|extension|object)\\s+${owner}\\b`).test(d.file.text)) ?? declared[0];
      return theirs ? this.resolve(theirs.file, statement(theirs.file.text, theirs.at), theirs.at, depth + 1) : null;
    }
    let best: { at: number; value: () => string | null } | null = null;
    const offer = (index: number, value: () => string | null) => {
      if (index < at && (!best || index > best.at)) best = { at: index, value };
    };

    for (const m of text.matchAll(new RegExp(`\\b(?:const|let|var|val)\\s+${name}\\b[^=\\n]*=`, "g"))) {
      const end = m.index + m[0].length;
      offer(m.index, () => this.resolve(file, statement(text, end), m.index, depth + 1));
    }
    // Handed to a local helper: `const read = (columns: string) =>`, `func notes(_ author: String)`,
    // `let page = { [client] (select: String) in`. Its value is whatever the helper is called with.
    const helper = new RegExp(
      `(?:\\b(?:const|let)\\s+(\\w+)\\s*=\\s*(?:async\\s*)?(?:\\{\\s*(?:\\[[^\\]]*\\]\\s*)?)?|\\bfunc\\s+(\\w+))\\(\\s*(?:_\\s+)?${name}\\s*:\\s*[Ss]tring\\s*\\)`,
      "g",
    );
    for (const m of text.matchAll(helper)) {
      const called = m[1] ?? m[2];
      // The helper's name can be used again further down the file for another one.
      const again = [...text.matchAll(new RegExp(`\\b(?:const|let|func)\\s+${called}\\b`, "g"))].find((d) => d.index > m.index);
      offer(m.index, () => {
        const lists: string[] = [];
        for (const call of text.matchAll(new RegExp(`(?<![\\w.])${called}\\(`, "g"))) {
          if (call.index <= m.index + m[0].length || (again && call.index >= again.index)) continue;
          const argument = topLevel(callArguments(text, call.index + call[0].length))[0] ?? "";
          if (new RegExp(`^(?:_\\s+)?${name}\\s*:`).test(argument)) continue;
          const list = this.resolve(file, argument, call.index, depth + 1);
          if (list) lists.push(list);
        }
        return lists.length ? lists.join(", ") : null;
      });
    }
    // One of several lists tried in turn: `for (const [columns, level] of [[APPLE, 2], [BASE, 0]])`.
    for (const m of text.matchAll(new RegExp(`\\bfor\\s*\\(\\s*const\\s+\\[\\s*${name}\\b[^\\]]*\\]\\s+of\\s+`, "g"))) {
      const end = m.index + m[0].length;
      offer(m.index, () => this.resolve(file, statement(text, end).split(/\)\s*\{/)[0], m.index, depth + 1));
    }

    const found = best as { at: number; value: () => string | null } | null;
    if (found) return found.value();
    const elsewhere = this.shared.get(name)?.[0];
    if (elsewhere) return this.resolve(elsewhere.file, statement(elsewhere.file.text, elsewhere.at), elsewhere.at, depth + 1);
    return null;
  }

  /** The column list an expression stands for, or null when part of it can't be followed. */
  resolve(file: File, expression: string, at: number, depth = 0): string | null {
    if (depth > 8) return null;
    let followed = true;
    const named = (raw: string): string => {
      const parts = raw.trim().split(".");
      const name = parts.pop() ?? "";
      const owner = parts.length === 1 && /^[A-Z]\w*$/.test(parts[0]) && parts[0] !== "Self" ? parts[0] : undefined;
      const value = /^\w+$/.test(name) ? this.valueOf(file, name, at, depth, owner) : null;
      if (value === null) followed = false;
      return value ?? "";
    };
    // What a condition compares with (`source === "goodreads" ? a : b`) is not a list.
    expression = expression.replace(/(?:===?|!==?)\s*"[^"\n]*"/g, " ");
    const pieces = [...expression.matchAll(LITERAL)].map((m) =>
      (m[1] ?? m[2] ?? "").replace(/\$\{([^}]*)\}|\$([A-Za-z_]\w*)|\\\(([^)]*)\)/g, (_, braces, kotlin, swift) => named(braces ?? kotlin ?? swift)),
    );
    const outside = expression.replace(LITERAL, " ").replace(/\/\/[^\n]*/g, " ");
    for (const m of outside.matchAll(/(?<![\w.])(?:[A-Z]\w*\.)?([A-Za-z_]\w*)\b(?!\s*[(:])/g)) {
      // A condition's own words (`x ? a : b`, `a === b`) are not lists; only what could be one counts.
      if (WORDS_THAT_ARE_NOT_NAMES.has(m[1]) || /^\d/.test(m[1])) continue;
      const before = outside.slice(0, m.index).trimEnd();
      const after = outside.slice(m.index + m[0].length).trimStart();
      if (/^(\?|===?|!==?|&&|\|\||\.)/.test(after) || /(===?|!==?|!|&&|\|\|)$/.test(before)) continue;
      pieces.push(named(m[0]));
    }
    return followed ? pieces.filter(Boolean).join(", ") : null;
  }
}

function record(tables: Reads["tables"], table: string, list: string, where: string) {
  for (const part of topLevel(list)) {
    const embedded = /^(?:\w+:)?(\w+)(?:!\w+)*\(([\s\S]*)\)$/.exec(part);
    if (embedded) {
      record(tables, RELATIONS[embedded[1]] ?? embedded[1], embedded[2], where);
      continue;
    }
    const column = part.replace(/^\w+:/, "").replace(/::\w+$/, "").replace(/->>?.*$/, "").trim();
    // `collection_books(count)` asks how many, not for a column.
    if (!/^(\*|[a-z_][a-z_0-9]*)$/.test(column) || column === "count") continue;
    const columns = tables.get(table) ?? new Map<string, string>();
    if (!columns.has(column)) columns.set(column, where);
    tables.set(table, columns);
  }
}

/** Everything the code under `root` asks the database for. */
export function readsOf(root: string, extensions: string[], skip: RegExp[] = []): Reads {
  const files = sources(root, extensions)
    .filter((path) => !skip.some((s) => s.test(path)))
    .map((path) => ({ path, text: readFileSync(path, "utf8") }));
  const reader = new Reader(files);
  const tables: Reads["tables"] = new Map();
  const functions: Reads["functions"] = new Map();
  const unread: string[] = [];
  const sites: Reads["sites"] = [];
  for (const file of files) {
    for (const m of file.text.matchAll(/\.from\("(\w+)"\)\s*\.select\s*([({])/g)) {
      const where = `${file.path}:${file.text.slice(0, m.index).split("\n").length}`;
      const argument = m[2] === "(" ? (topLevel(callArguments(file.text, m.index + m[0].length))[0] ?? "") : "";
      // Asked without a list (`select()`, Kotlin's `select { ... }`), the answer is every column.
      if (!argument) {
        record(tables, m[1], "*", where);
        continue;
      }
      const list = reader.resolve(file, argument, m.index);
      if (list === null) unread.push(`${where} ${argument.replace(/\s+/g, " ").slice(0, 60)}`);
      else {
        record(tables, m[1], list.replace(/\s+/g, " "), where);
        const start = file.text.indexOf(argument, m.index + m[0].length);
        sites.push({ where, table: m[1], list: list.replace(/\s+/g, " "), written: argument.replace(/\s+/g, " "), path: file.path, start, end: start + argument.length });
      }
    }
    for (const m of file.text.matchAll(/\.rpc\(/g)) {
      // Every name typed in the call: `rpc("a", ...)`, `rpc(paused ? "a" : "b")`.
      const name = topLevel(callArguments(file.text, m.index + m[0].length))[0] ?? "";
      for (const literal of name.matchAll(/"(\w+)"/g)) {
        if (!functions.has(literal[1])) functions.set(literal[1], `${file.path}:${file.text.slice(0, m.index).split("\n").length}`);
      }
    }
  }
  return { tables, functions, unread, sites, text: files.map((f) => f.text).join("\n") };
}

export type Difference = { table: string; column: string; only: "website" | "iPhone"; where: string };

/**
 * For every table both apps read directly: the columns only one of them asks for. A table
 * only one app reads has nothing to compare (the other reaches it through a function or the
 * website's API, or does not have the feature).
 */
export function differences(website: Reads, iphone: Reads): Difference[] {
  const out: Difference[] = [];
  for (const [table, web] of website.tables) {
    const ios = iphone.tables.get(table);
    if (!ios) continue;
    if (!ios.has("*")) for (const [column, where] of web) if (column !== "*" && !ios.has(column)) out.push({ table, column, only: "website", where });
    if (!web.has("*")) for (const [column, where] of ios) if (column !== "*" && !web.has(column)) out.push({ table, column, only: "iPhone", where });
  }
  return out.sort((a, b) => `${a.table}.${a.column}`.localeCompare(`${b.table}.${b.column}`));
}

/**
 * Database functions one app calls by name and the other never mentions. A name counts as
 * mentioned wherever it is typed, so a function reached through a helper
 * (`rpcRows("friends_loved")`) is not reported.
 */
export function oneSidedFunctions(website: Reads, iphone: Reads): { website: string[]; iPhone: string[] } {
  const missingFrom = (other: Reads) => (name: string) => !other.text.includes(`"${name}"`);
  return {
    website: [...website.functions.keys()].filter(missingFrom(iphone)).sort(),
    iPhone: [...iphone.functions.keys()].filter(missingFrom(website)).sort(),
  };
}

/** A column list with its names in one fixed order at every level, so two lists compare whatever order they were typed in. */
export function sameOrder(list: string): string {
  return topLevel(list)
    .map((part) => {
      const embedded = /^([^()]*)\(([\s\S]*)\)$/.exec(part);
      return embedded ? `${embedded[1].trim()}(${sameOrder(embedded[2])})` : part.trim();
    })
    .sort()
    .join(", ");
}

export type Missing = {
  columns: string[];
  functions: string[];
  /** Android's column lists that couldn't be followed, such as one renamed in reads.ts. */
  unread: string[];
};

/**
 * What the iPhone app asks the database for and the Android app doesn't yet. Android has to
 * do everything the iPhone does, so each of these is something it can't show or change.
 */
export function notYetOnAndroid(iphone: Reads, android: Reads): Missing {
  const columns: string[] = [];
  for (const [table, asked] of iphone.tables) {
    const has = android.tables.get(table);
    if (has?.has("*")) continue;
    for (const column of asked.keys()) if (!has?.has(column)) columns.push(`${table}.${column}`);
  }
  return {
    columns: columns.sort(),
    functions: [...iphone.functions.keys()].filter((name) => !android.text.includes(`"${name}"`)).sort(),
    unread: android.unread,
  };
}

/**
 * What to say about it. Until anyone can get the Android app, how much is missing (`line`).
 * From that day on, each missing thing by name (`failures`), and the check fails.
 */
export function androidReport(
  missing: Missing,
  isPublic: boolean,
): { line: string | null; failures: string[] } {
  const count = (n: number, word: string) => `${n} ${word}${n === 1 ? "" : "s"}`;
  const { columns, functions, unread } = missing;
  const lines: string[] = [];
  if (columns.length || functions.length) lines.push(`Android doesn't yet read ${count(columns.length, "column")} or call ${count(functions.length, "function")} that the iPhone does.`);
  if (unread.length) lines.push(`Android has ${count(unread.length, "column list")} this can't follow: ${unread.join("; ")}.`);
  return {
    line: lines.join(" ") || null,
    failures: isPublic ? [...columns, ...functions.map((name) => `${name}()`), ...unread] : [],
  };
}
