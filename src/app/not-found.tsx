import type { Metadata } from "next";
import { Wordmark } from "@/components/brand";
import { PageNotFound } from "@/components/page-not-found";

export const metadata: Metadata = { title: "Page not found" };

/** An address that matches no page at all. Signed out, Search and home lead to signing in. */
export default function NotFound() {
  return (
    <main id="main" className="flex min-h-dvh flex-col items-center justify-center gap-2">
      <Wordmark href="/" />
      <PageNotFound home="/" />
    </main>
  );
}
