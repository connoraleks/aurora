import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { pathToFileURL } from "node:url";

// What a pull request needs of main as it is now, not as it was when the pull request was opened:
//   - its migrations come after every one on main, because the database applies them in order;
//   - its What's new entries say they go live about now, or some people would never be shown them.
// `node scripts/merge-order.mjs` looks at this checkout; the last job of ci.yml runs it.
// `node scripts/merge-order.mjs recheck` runs that job again on the open pull requests with a
// migration, after main got one (migration-order.yml).

const MIGRATIONS = "supabase/migrations/";
const NEWS = "src/domain/whats-new/";
const HOUR = 3_600_000;

const numberOf = (file) => file.slice(MIGRATIONS.length).split("_")[0];

/**
 * @param main   files on main now
 * @param here   files with this change merged in
 * @param read   gives a file's text
 * @returns what to put right, a line each
 */
export function problems({ main, here, read, now }) {
  const onMain = new Set(main);
  const added = here.filter((file) => !onMain.has(file));
  const newest =
    main
      .filter((file) => file.startsWith(MIGRATIONS))
      .map(numberOf)
      .sort()
      .at(-1) ?? "";
  return [
    ...added
      .filter((file) => file.startsWith(MIGRATIONS) && numberOf(file) <= newest)
      .map((file) => `${file}: main already has ${newest}. Give this one a higher number.`),
    ...added
      .filter((file) => file.startsWith(NEWS))
      .filter((file) => {
        const text = read(file);
        // With an id of its own it's from before the files were split up: moved here, not new.
        if (/^ *id: "/m.test(text)) return false;
        const liveAt = Date.parse(/^ *liveAt: "(.+)"/m.exec(text)?.[1]);
        return !(Math.abs(now - liveAt) <= 12 * HOUR);
      })
      .map(
        (file) =>
          `${file}: set liveAt to about when this merges, such as "${new Date(now).toISOString().slice(0, 16)}:00Z".`,
      ),
  ];
}

const run = (command, ...args) => execFileSync(command, args, { encoding: "utf8", maxBuffer: 1 << 26 });
const api = (...args) => JSON.parse(run("gh", "api", ...args) || "null");

function check() {
  run("git", "fetch", "--quiet", "--depth=1", "origin", "main");
  const files = (commit) =>
    run("git", "ls-tree", "-r", "--name-only", commit, "--", MIGRATIONS, NEWS).split("\n").filter(Boolean);
  const found = problems({
    main: files("FETCH_HEAD"),
    here: files("HEAD"),
    read: (file) => readFileSync(file, "utf8"),
    now: Date.now(),
  });
  for (const problem of found) console.log(`::error::${problem}`);
  process.exitCode = found.length ? 1 : 0;
}

function recheck() {
  const repo = `repos/${process.env.GITHUB_REPOSITORY}`;
  for (const { number, head } of api(`${repo}/pulls?state=open&base=main&per_page=100`)) {
    const files = api(`${repo}/pulls/${number}/files?per_page=100`);
    if (!files.some((file) => file.status === "added" && file.filename.startsWith(MIGRATIONS))) continue;
    const [latest] = api(
      `${repo}/actions/workflows/ci.yml/runs?event=pull_request&head_sha=${head.sha}&per_page=1`,
    ).workflow_runs;
    // One still going gets to the job by itself, and compares with main as it is by then.
    if (latest?.status !== "completed") continue;
    const job = api(`${repo}/actions/runs/${latest.id}/jobs?per_page=100`).jobs.find((one) => one.name === "check");
    if (!job) continue;
    console.log(`Checking #${number} again`);
    run("gh", "api", "-X", "POST", `${repo}/actions/jobs/${job.id}/rerun`);
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href)
  (process.argv[2] === "recheck" ? recheck : check)();
