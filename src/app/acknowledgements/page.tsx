import type { Metadata } from "next";
import { LegalPage, LegalSection as Section } from "@/components/legal";
import acknowledgements from "@/domain/acknowledgements.json";
import { DATA_CREDITS } from "@/domain/site";

export const metadata: Metadata = { title: "Acknowledgements" };

type Library = { name: string; license: string; url: string };

function Libraries({ libraries }: { libraries: readonly Library[] }) {
  return (
    <ul className="mt-3 divide-y divide-line rounded-2xl glass">
      {libraries.map((lib) => (
        <li key={lib.name} className="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-0.5 px-4 py-3 text-sm">
          <a href={lib.url} target="_blank" rel="noreferrer" className="break-all font-medium text-ink underline-offset-4 hover:underline">
            {lib.name}
          </a>
          <span className="text-ink-faint">{lib.license}</span>
        </li>
      ))}
    </ul>
  );
}

/**
 * The open-source software, fonts, drawings and definitions Book Worms is built with (web and iPhone), each with
 * its license. The list is written by `npm run notices`; the full license texts are in
 * /third-party-notices.txt. The iPhone app shows the same in Settings → About.
 */
export default function AcknowledgementsPage() {
  const { iphone, web, fonts } = acknowledgements;
  return (
    <LegalPage title="Acknowledgements">
      <Section title="Thank you">
        Book Worms is built with open-source software, fonts, drawings and definitions that other people made and shared. Each one is
        listed here with its license. You can read{" "}
        <a href="/third-party-notices.txt" className="underline underline-offset-4">
          every license notice in full
        </a>
        .
      </Section>

      <Section title="iPhone app">
        The libraries inside the Book Worms app. The app shows the same list in Settings, under About.
        <Libraries libraries={iphone} />
      </Section>

      <Section title="Website">
        The libraries the website runs on.
        <Libraries libraries={web} />
      </Section>

      <Section title="Fonts, drawings and definitions">
        <Libraries libraries={fonts} />
      </Section>

      <Section title="Book information">
        Book details, covers, comic issues and audiobook chapter times come from{" "}
        {DATA_CREDITS.map((c, i) => (
          <span key={c.name}>
            {i > 0 && (i === DATA_CREDITS.length - 1 ? " and " : ", ")}
            <a href={c.url} target="_blank" rel="noreferrer" className="underline underline-offset-4">
              {c.name}
            </a>
          </span>
        ))}
        . Covers and descriptions belong to their publishers and authors. Lists of the issues a collected
        edition reprints come from the Grand Comics Database under{" "}
        <a href="https://creativecommons.org/licenses/by-sa/4.0/" target="_blank" rel="noreferrer" className="underline underline-offset-4">
          CC BY-SA 4.0
        </a>
        .
      </Section>
    </LegalPage>
  );
}
