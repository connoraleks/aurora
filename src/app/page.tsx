import Link from "next/link";
import { Wordmark } from "@/components/brand";
import { ButtonLink } from "@/components/ui/button";
import { ProgressBar } from "@/components/ui/progress";

const points = [
  { title: "Any format counts", body: "Paperback, Kindle, Audible or the library copy. Log pages, percent or minutes and it all lines up." },
  { title: "No spoilers, ever", body: "Club discussion unlocks as you read. You only see comments up to where you are in the book." },
  { title: "Meetings that happen", body: "Pick the next book, set the date, see who's coming, and add it to your calendar." },
];

export default async function Landing({ searchParams }: PageProps<"/">) {
  const { account } = await searchParams;
  return (
    <div className="mx-auto flex min-h-dvh max-w-5xl flex-col px-6">
      {account === "deleted" && (
        <p role="status" className="glass mt-6 rounded-2xl px-5 py-3 text-sm text-ink">
          Your account has been deleted. Thanks for reading with us.
        </p>
      )}
      <header className="flex items-center justify-between py-6">
        <Wordmark />
        <ButtonLink href="/sign-in" variant="secondary" size="sm">
          Sign in
        </ButtonLink>
      </header>

      <main className="flex flex-1 flex-col justify-center gap-16 py-16">
        <section className="flex max-w-2xl flex-col gap-6">
          <p className="text-aurora text-sm font-semibold tracking-[0.14em] uppercase">For book clubs and reading friends</p>
          <h1 className="font-display text-5xl leading-[1.05] font-semibold tracking-tight text-balance sm:text-6xl">
            Read together, <em className="font-normal">wherever</em> you&rsquo;re reading.
          </h1>
          <p className="max-w-xl text-lg text-ink-muted">
            Book Worms keeps your club in step: everyone&rsquo;s progress in one place, discussion that never spoils the
            ending, and meetings that are easy to plan.
          </p>
          <div className="flex flex-wrap gap-3">
            <ButtonLink href="/sign-in" size="lg">
              Get started
            </ButtonLink>
          </div>
        </section>

        <section aria-label="What you get" className="grid gap-4 sm:grid-cols-3">
          {points.map((p, i) => (
            <div key={p.title} className="glass flex flex-col gap-3 rounded-2xl p-6">
              <ProgressBar value={(i + 1) * 33.4} label={`${p.title} illustration`} />
              <h2 className="font-display text-lg font-semibold">{p.title}</h2>
              <p className="text-sm text-ink-muted">{p.body}</p>
            </div>
          ))}
        </section>
      </main>

      <footer className="flex flex-wrap justify-between gap-3 py-8 text-sm text-ink-faint">
        <span>Book Worms never stores or shares book files.</span>
        <Link href="/privacy" className="underline-offset-4 hover:underline">
          Privacy
        </Link>
      </footer>
    </div>
  );
}
