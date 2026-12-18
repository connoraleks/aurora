import type { Metadata } from "next";
import { LegalPage, LegalSection as Section } from "@/components/legal";
import { buttonClasses } from "@/components/ui/button";
import {
  AUTOMATION_STEPS,
  BUILD_STEPS,
  TAP_STEPS,
  TROUBLESHOOTING,
  audibleShortcutLink,
} from "@/domain/audible-shortcut";
import { APP_STORE_URL, appStoreBanner } from "@/domain/site";

export const metadata: Metadata = {
  title: "Log Audible automatically",
  description: "Have Book Worms save your place in Audible audiobooks on its own, with one shortcut.",
  // On an iPhone with the app, the banner opens the app's own setup screen (/audible is a universal link).
  itunes: appStoreBanner("/audible"),
};

/**
 * How to log Audible listening automatically: the link people send friends. Anyone can read it
 * signed out. The app's Settings → Log Audible automatically says the same (AudibleAutoLogView),
 * and opens instead of this page on an iPhone with Book Worms installed.
 */
export default function AudiblePage() {
  const link = audibleShortcutLink();
  return (
    <LegalPage title="Log Audible automatically">
      <p className="leading-relaxed text-ink-muted">
        Save your place in an Audible audiobook with a tap on the back of your iPhone, without opening Book Worms. It
        reads Audible&rsquo;s player screen on your iPhone, and nothing is uploaded or saved to Photos. You need the{" "}
        <a href={APP_STORE_URL} className="underline underline-offset-4">
          Book Worms iPhone app
        </a>{" "}
        and about a minute.
      </p>

      <Section title="1. Add the shortcut">
        {link ? (
          <div className="flex flex-col items-start gap-3">
            <a href={link} className={buttonClasses({ size: "lg" })}>
              Add the Log Audible shortcut
            </a>
            <p>
              Open this on your iPhone. Shortcuts opens: tap Add Shortcut. It takes a screenshot of Audible&rsquo;s
              player and hands it to Book Worms.
            </p>
            <details>
              <summary className="cursor-pointer text-ink">Or build it yourself</summary>
              <Steps steps={BUILD_STEPS} />
            </details>
          </div>
        ) : (
          <>
            <Steps steps={BUILD_STEPS} />
            <p className="mt-2">
              Take Screenshot goes right before Log Audible Screenshot, with nothing between them.
            </p>
          </>
        )}
      </Section>

      <Section title="2. Put it on a tap">
        <Steps steps={TAP_STEPS} />
        <p className="mt-2">
          Double-tap the back of your phone while Audible&rsquo;s player (the screen with the chapter and time left) is
          showing. The screen flashes like a screenshot and a notification shows your place.
        </p>
      </Section>

      <Section title="Optional: run it when you open Audible">
        <Steps steps={AUTOMATION_STEPS} />
        <p className="mt-2">
          Your place keeps up without a tap, but the screen flashes each time Audible opens, and when Audible opens on
          your library instead of the player, that time is skipped.
        </p>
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
        <p className="mt-4">
          In the app, Settings → Reading → Log Audible automatically shows whether your shortcut has worked and when it
          last saved.
        </p>
      </Section>
    </LegalPage>
  );
}

function Steps({ steps }: { steps: readonly string[] }) {
  return (
    <ol className="mt-1 list-decimal space-y-1.5 pl-5">
      {steps.map((s) => (
        <li key={s}>{s}</li>
      ))}
    </ol>
  );
}
