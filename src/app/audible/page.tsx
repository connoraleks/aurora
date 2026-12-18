import type { Metadata } from "next";
import { LegalPage, LegalSection as Section } from "@/components/legal";
import { SHARE_STEPS, TROUBLESHOOTING } from "@/domain/audible-screenshot";
import { APP_STORE_URL, appStoreBanner } from "@/domain/site";

export const metadata: Metadata = {
  title: "Log Audible from a screenshot",
  description: "Save your place in an Audible audiobook by sharing a screenshot of its player to Book Worms.",
  // On an iPhone with the app, the banner opens the app's own steps (/audible is a universal link).
  itunes: appStoreBanner("/audible"),
};

/**
 * How to log Audible listening from a screenshot: the link people send friends. Anyone can read
 * it signed out. The app's Settings → Log Audible from a screenshot says the same
 * (AudibleAutoLogView), and opens instead of this page on an iPhone with Book Worms installed.
 */
export default function AudiblePage() {
  return (
    <LegalPage title="Log Audible from a screenshot">
      <p className="leading-relaxed text-ink-muted">
        Save your place in an Audible audiobook by sharing a screenshot of its player to Book Worms, without opening
        the app. The screenshot is read on your iPhone, and only your place is saved. You need the{" "}
        <a href={APP_STORE_URL} className="underline underline-offset-4">
          Book Worms iPhone app
        </a>
        .
      </p>

      <Section title="How">
        <ol className="mt-1 list-decimal space-y-1.5 pl-5">
          {SHARE_STEPS.map((s) => (
            <li key={s}>{s}</li>
          ))}
        </ol>
        <p className="mt-2">A screenshot you already took works too: share it from Photos.</p>
      </Section>

      <Section title="Not working?">
        <dl className="flex flex-col gap-4">
          {TROUBLESHOOTING.map((t) => (
            <div key={t.title}>
              <dt className="font-medium text-ink">{t.title}</dt>
              <dd>{t.text}</dd>
            </div>
          ))}
        </dl>
      </Section>
    </LegalPage>
  );
}
