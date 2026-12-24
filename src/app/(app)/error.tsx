"use client";

import { PageError, type PageErrorProps } from "@/components/page-error";

/** A page inside the app that failed to load: the header and tabs stay, like a page that isn't there. */
export default function AppError(props: PageErrorProps) {
  return <PageError {...props} />;
}
