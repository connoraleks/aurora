"use client";

import { Wordmark } from "@/components/brand";
import { PageError, type PageErrorProps } from "@/components/page-error";

/**
 * Any page that failed to load outside the app's own frame, and the frame itself (when the
 * database can't be reached, the header and tabs can't load either). Signed out, home leads
 * to the front page.
 */
export default function RootError(props: PageErrorProps) {
  return (
    <main id="main" className="flex min-h-dvh flex-col items-center justify-center gap-2">
      <Wordmark href="/" />
      <PageError {...props} home="/" />
    </main>
  );
}
