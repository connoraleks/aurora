// Decides which Mac an iPhone check runs on, and keeps the line moving.
//
// Connor's Mac comes first: GitHub has few free ones. A job asks for a Mac by label and can't
// change its mind, and GitHub doesn't turn to its own when a computer of ours is asleep. So:
//   node .github/scripts/iphone-line.mjs pick    in the check itself: which label to ask for
//   node .github/scripts/iphone-line.mjs watch   in iphone-retry.yml: starts a check again on the
//                                                other kind of Mac when the one it asked for didn't come
// How the Mac is set up: ios/scripts/mac-runner/README.md.
import { appendFileSync, readFileSync } from "node:fs";
import { pathToFileURL } from "node:url";

export const OURS = "aurora-mac";
export const GITHUBS = "xcode-27";

const MINUTE = 60_000;
/** Our Mac takes a job within seconds when it's awake and free. */
const PATIENCE = 3 * MINUTE;
/** This many waiting for our Mac is about an hour: then GitHub's line is worth a try. */
const LONG_LINE = 3;
const GIVE_UP_AFTER = 3 * 60 * MINUTE;
const MOST_ATTEMPTS = 12;

/**
 * The job that needs a Mac, among all of a run's jobs. The click-through has one for each part:
 * then it's the one on a Mac now, or else one that waits for it, or else one that never got it.
 */
export function macJob(jobs) {
  const all = jobs.filter((job) => job.labels.some((label) => label === OURS || label === GITHUBS));
  return (
    all.find((job) => job.status === "in_progress") ??
    all.find((job) => job.status !== "completed") ??
    all.find(neverRan) ??
    all[0]
  );
}

const isOurs = (job) => job.labels.includes(OURS);

/** Ended without a word about the app: no Mac took it, or the Mac went away or turned it down. */
export function neverRan(job) {
  if (job.status !== "completed") return false;
  if (!job.runner_id) return job.conclusion === "failure" || job.conclusion === "cancelled";
  if (!isOurs(job) || job.conclusion !== "failure") return false;
  return job.steps.every((step) => step.conclusion !== "failure" || step.name === "Set up runner");
}

/**
 * @param check.trusted  the code is from this repository, not from someone's fork
 * @param check.pointer  it moves the mouse, so it can't share a computer with a person
 * @param check.before   the Mac job of the attempt before this one, if there was one
 * @param check.waiting  how many checks already wait for our Mac
 */
export function pick({ trusted, pointer = false, before, waiting }) {
  if (!trusted || pointer) return GITHUBS;
  if (before && neverRan(before)) return isOurs(before) ? GITHUBS : OURS;
  return waiting >= LONG_LINE ? GITHUBS : OURS;
}

/**
 * What to start again when no Mac took a job: every job, since the first one picks the Mac. With
 * parts of a click-through that already passed on GitHub's Macs, only the others, there again.
 */
export function startsAgain(jobs) {
  return jobs.some((job) => job.labels.includes(GITHUBS) && job.conclusion === "success") ? "rerun-failed-jobs" : "rerun";
}

/**
 * What to do about each run. `checks` holds { run, job } of the newest runs, job being its Mac job.
 * `wasBusy` is whether our Mac was working at the last look: between two jobs it isn't for a moment.
 */
export function tend(checks, { now, wasBusy }) {
  const age = (time) => now - Date.parse(time);
  const busy = checks.some(({ job }) => job && isOurs(job) && job.status === "in_progress");
  const actions = [];
  for (const { run, job } of checks) {
    if (!job) continue;
    if (run.status === "completed") {
      if (run.conclusion !== "failure" || !neverRan(job)) continue;
      if (run.run_attempt >= MOST_ATTEMPTS || age(run.created_at) > GIVE_UP_AFTER) continue;
      // Someone else's code that got as far as asking for our Mac was turned down for good.
      if (isOurs(job) && run.head_repository?.full_name !== run.repository.full_name) continue;
      // Starting an old run would stop the newer one.
      const newer = checks.some(
        ({ run: other }) =>
          other.id > run.id &&
          other.workflow_id === run.workflow_id &&
          other.head_branch === run.head_branch &&
          other.event === run.event,
      );
      if (!newer) actions.push({ run, how: "again" });
    } else if (isOurs(job) && job.status === "queued" && !busy && !wasBusy && age(job.created_at) > PATIENCE) {
      actions.push({ run, how: "move" });
    }
  }
  return { actions, busy };
}

// ---- GitHub

const repo = `https://api.github.com/repos/${process.env.GITHUB_REPOSITORY}`;

async function github(path, method = "GET") {
  const answer = await fetch(repo + path, {
    method,
    headers: { authorization: `Bearer ${process.env.GH_TOKEN}`, accept: "application/vnd.github+json" },
  });
  if (!answer.ok) throw new Error(`${method} ${path}: ${answer.status} ${await answer.text()}`);
  return method === "GET" ? answer.json() : null;
}

const allJobs = async (run, attempt = run.run_attempt) =>
  (await github(`/actions/runs/${run.id}/attempts/${attempt}/jobs?per_page=100`)).jobs;
const jobsOf = async (run, attempt) => macJob(await allJobs(run, attempt));

const WORKFLOWS = ["ios.yml", "iphone-click.yml", "iphone-pictures.yml"];

async function newestRuns(query = "") {
  const lists = await Promise.all(
    WORKFLOWS.map((file) => github(`/actions/workflows/${file}/runs?per_page=50${query}`)),
  );
  return lists.flatMap((list) => list.workflow_runs);
}

async function pickNow() {
  const event = JSON.parse(readFileSync(process.env.GITHUB_EVENT_PATH, "utf8"));
  const attempt = Number(process.env.GITHUB_RUN_ATTEMPT);
  const from = event.pull_request ? event.pull_request.head.repo?.full_name : process.env.GITHUB_REPOSITORY;
  let label = GITHUBS;
  try {
    const waiting = await Promise.all((await newestRuns("&status=queued")).map((run) => jobsOf(run)));
    label = pick({
      trusted: from === process.env.GITHUB_REPOSITORY,
      pointer: (process.env.FOLD ?? "").includes("unfolded"),
      before: attempt > 1 ? await jobsOf({ id: process.env.GITHUB_RUN_ID }, attempt - 1) : undefined,
      waiting: waiting.filter((job) => job && isOurs(job)).length,
    });
  } catch (error) {
    console.log(`Couldn't look at the line, so GitHub's Mac it is. ${error}`);
  }
  console.log(`Asking for: ${label}`);
  appendFileSync(process.env.GITHUB_OUTPUT, `mac=${label}\n`);
}

const pause = (ms) => new Promise((done) => setTimeout(done, ms));

async function again(run) {
  for (const { number } of run.pull_requests ?? []) {
    if ((await github(`/pulls/${number}`)).state !== "open")
      return console.log(`${run.id}: its pull request is closed.`);
  }
  await github(`/actions/runs/${run.id}/${startsAgain(await allJobs(run))}`, "POST");
  console.log(`${run.id} (${run.head_branch}): no Mac took it. Started again.`);
}

async function move(run) {
  await github(`/actions/runs/${run.id}/cancel`, "POST");
  for (let i = 0; i < 24; i++) {
    await pause(5000);
    if ((await github(`/actions/runs/${run.id}`)).status === "completed") return again(run);
  }
  console.log(`${run.id}: didn't stop.`);
}

async function watch() {
  const end = Date.now() + 340 * MINUTE;
  const settled = new Map(); // jobs that need no second look
  let wasBusy = true;
  while (Date.now() < end) {
    let left = true;
    try {
      const runs = (await newestRuns()).filter(
        (run) => run.status !== "completed" || Date.now() - Date.parse(run.created_at) < GIVE_UP_AFTER,
      );
      const checks = [];
      for (const run of runs) {
        const key = `${run.id}/${run.run_attempt}/${run.status === "completed"}`;
        const job = settled.get(key) ?? (await jobsOf(run));
        if (job && (run.status === "completed" || !isOurs(job))) settled.set(key, job);
        checks.push({ run, job });
      }
      const { actions, busy } = tend(checks, { now: Date.now(), wasBusy });
      wasBusy = busy;
      for (const { run, how } of actions) {
        try {
          await (how === "move" ? move(run) : again(run));
        } catch (error) {
          console.log(String(error));
        }
      }
      left = actions.length > 0 || runs.some((run) => run.status !== "completed");
    } catch (error) {
      console.log(String(error));
    }
    if (!left) return console.log("Nothing is waiting for a Mac.");
    await pause(1.5 * MINUTE);
  }
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? "").href) {
  await (process.argv[2] === "pick" ? pickNow() : watch());
}
