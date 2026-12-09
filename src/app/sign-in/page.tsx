import type { Metadata } from "next";
import { Wordmark } from "@/components/brand";
import { getAuthProviders } from "@/lib/auth-providers";
import { safeNextPath } from "@/lib/safe-next";
import { SignInForm } from "./sign-in-form";

export const metadata: Metadata = { title: "Sign in" };

export default async function SignInPage({ searchParams }: PageProps<"/sign-in">) {
  const params = await searchParams;
  const next = safeNextPath(typeof params.next === "string" ? params.next : null);
  const error = typeof params.error === "string" ? params.error : null;
  const providers = await getAuthProviders();

  return (
    <div className="flex min-h-dvh flex-col items-center justify-center px-6 py-12">
      <div className="flex w-full max-w-sm flex-col gap-8">
        <Wordmark />
        <div className="flex flex-col gap-2">
          <h1 className="font-display text-3xl font-semibold tracking-tight">Welcome in</h1>
          <p className="text-ink-muted">Sign in with your password, or we&rsquo;ll email you a 6-digit code. New here? Use the code to create your account.</p>
        </div>
        <SignInForm
          next={next}
          initialError={error}
          // Apple on the web needs a Services ID and a secret Apple expires every 6 months, so it is
          // opt-in. The iPhone app uses native Sign in with Apple, which needs neither.
          appleEnabled={providers.apple && process.env.AUTH_APPLE_ON_WEB === "true"}
          googleEnabled={providers.google}
        />
      </div>
    </div>
  );
}
