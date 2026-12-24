import { mkdir, readFile, readdir, rm, writeFile } from "node:fs/promises";
import { dirname, join, relative } from "node:path";
import { gzipSync } from "node:zlib";

/**
 * The website's server code is shipped squashed into one-line files, so an error there says
 * "line 1, column 6528". The build writes maps back to the source beside those files, about
 * 40 MB of them, and leaves them behind when the site is deployed. After each build this
 * keeps small copies (no source text, and only of files holding our own code) in
 * `.next/error-maps`, and adds each route's to the list of files shipped with it
 * (`*.nft.json`; `outputFileTracingIncludes` can't do it, as it looks before the maps exist).
 * src/lib/server-error-reports.ts reads one when an error passes through its file.
 */
export const SERVER_MAPS_DIR = "error-maps";

/** @param {string} built A built file's path inside `.next/server`. */
export const mapFileName = (built) => `${built.replaceAll("/", "__")}.map.gz`;

const slashes = (/** @type {string} */ path) => path.replaceAll("\\", "/");

/** @param {{ distDir: string }} build */
export async function keepServerSourceMaps({ distDir }) {
  const server = join(distDir, "server");
  const out = join(distDir, SERVER_MAPS_DIR);
  await rm(out, { recursive: true, force: true });
  await mkdir(out, { recursive: true });
  const files = (await readdir(server, { recursive: true, withFileTypes: true })).filter((file) => file.isFile()).map((file) => join(file.parentPath, file.name));

  /** Built files that have a map now, by full path. @type {Map<string, string>} */
  const kept = new Map();
  await Promise.all(
    files
      .filter((path) => path.endsWith(".js.map"))
      .map(async (path) => {
        const text = await readFile(path, "utf8");
        if (!text.includes("../src/")) return;
        const small = JSON.stringify(JSON.parse(text), (key, value) => (key === "sourcesContent" ? undefined : value));
        const built = path.replace(/\.map$/, "");
        const copy = join(out, mapFileName(slashes(relative(server, built))));
        await writeFile(copy, gzipSync(small));
        kept.set(built, copy);
      }),
  );

  await Promise.all(
    files
      .filter((path) => path.endsWith(".nft.json"))
      .map(async (path) => {
        const trace = JSON.parse(await readFile(path, "utf8"));
        const maps = trace.files.flatMap((/** @type {string} */ file) => {
          const copy = kept.get(join(dirname(path), file));
          return copy ? [slashes(relative(dirname(path), copy))] : [];
        });
        if (maps.length) await writeFile(path, JSON.stringify({ ...trace, files: [...trace.files, ...maps] }));
      }),
  );
}
