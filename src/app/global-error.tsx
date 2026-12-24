"use client";

import { PageError, type PageErrorProps } from "@/components/page-error";
import "./globals.css";

/**
 * The last resort: the root layout itself failed, so this draws its own document. It brings
 * the app's styles with it (Night, the default look), because nothing above it did.
 */
export default function GlobalError(props: PageErrorProps) {
  return (
    <html lang="en" data-theme="night" className="h-full antialiased">
      <body className="relative isolate min-h-full">
        <main id="main" className="flex min-h-dvh flex-col items-center justify-center gap-2">
          <PageError {...props} home="/" />
        </main>
      </body>
    </html>
  );
}
