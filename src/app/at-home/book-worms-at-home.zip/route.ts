import { readdir, readFile } from "node:fs/promises";
import { join } from "node:path";
import { zip } from "@/lib/make-zip";

/** Packed once, as the site is built, from home-server/ as it is in that build. */
export const dynamic = "force-static";

/** "Book Worms at home", the program for a member's own computer, with its start files and README. */
export async function GET() {
  const folder = join(process.cwd(), "home-server");
  const names = (await readdir(folder)).filter((name) => !name.includes(".test.")).sort();
  const entries = await Promise.all(
    names.map(async (name) => {
      const data = await readFile(join(folder, name));
      return {
        name: `Book Worms at home/${name}`,
        // Windows reads a .bat file's lines by both characters.
        data: name.endsWith(".bat") ? Buffer.from(data.toString("utf8").replace(/\r?\n/g, "\r\n")) : data,
        runs: name.endsWith(".command"),
      };
    }),
  );
  return new Response(new Uint8Array(zip(entries)), {
    headers: { "Content-Type": "application/zip", "Content-Disposition": 'attachment; filename="book-worms-at-home.zip"' },
  });
}
