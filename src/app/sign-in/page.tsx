import type { Metadata } from "next";
import { Wordmark } from "@/components/brand";
import { publicEnv } from "@/lib/env";
import { safeNextPath } from "@/lib/safe-next";
import { SignInForm } from "./sign-in-form";

export const metadata: Metadata = { title: "Sign in" };

export default async function SignInPage({ searchParams }: PageProps<"/sign-in">) {
  const params = await searchParams;
  const next = safeNextPath(typeof params.next === "string" ? params.next : null);
  const error = typeof params.error === "string" ? params.error : null;
  const env = publicEnv();

  return (
    <div className="flex min-h-dvh flex-col items-center justify-center px-6 py-12">
      <div className="flex w-full max-w-sm flex-col gap-8">
        <Wordmark />
        <div className="flex flex-col gap-2">
          <h1 className="font-display text-3xl font-semibold tracking-tight">Welcome in</h1>
          <p className="text-ink-muted">Sign in or create an account. We&rsquo;ll email you a 6-digit code, no password needed.</p>
        </div>
        <SignInForm
          next={next}
          initialError={error}
          appleEnabled={env.NEXT_PUBLIC_AUTH_APPLE_ENABLED === "true"}
          googleEnabled={env.NEXT_PUBLIC_AUTH_GOOGLE_ENABLED === "true"}
        />
      </div>
    </div>
  );
}
