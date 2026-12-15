import Link from "next/link";
import { Wordmark } from "@/components/brand";

const LINKS = [
  ["/support", "Support"],
  ["/terms", "Terms"],
  ["/privacy", "Privacy"],
  ["/acknowledgements", "Acknowledgements"],
] as const;

/** Shared frame for the plain-language pages anyone can read signed out: Privacy, Terms, Support. */
export function LegalPage({ title, updated, children }: { title: string; updated?: string; children: React.ReactNode }) {
  return (
    <div className="mx-auto flex min-h-dvh max-w-2xl flex-col gap-10 px-6 py-10">
      <header>
        <Wordmark />
      </header>
      <main id="main" tabIndex={-1} className="flex flex-col gap-8 text-ink">
        <div className="flex flex-col gap-2">
          <h1 className="font-display text-4xl font-semibold tracking-tight">{title}</h1>
          {updated && <p className="text-ink-muted">Last updated {updated}</p>}
        </div>
        {children}
      </main>
      <footer className="flex flex-wrap gap-x-5 gap-y-2 pb-6 text-sm text-ink-muted">
        <Link href="/" className="underline underline-offset-4">
          Back to Book Worms
        </Link>
        {LINKS.map(([href, label]) => (
          <Link key={href} href={href} className="underline underline-offset-4">
            {label}
          </Link>
        ))}
      </footer>
    </div>
  );
}

export function LegalSection({ title, id, children }: { title: string; id?: string; children: React.ReactNode }) {
  return (
    <section id={id} className="flex scroll-mt-24 flex-col gap-2 leading-relaxed">
      <h2 className="font-display text-xl font-semibold">{title}</h2>
      <div className="text-ink-muted">{children}</div>
    </section>
  );
}

export function MailLink({ email }: { email: string }) {
  return (
    <a href={`mailto:${email}`} className="underline underline-offset-4">
      {email}
    </a>
  );
}
