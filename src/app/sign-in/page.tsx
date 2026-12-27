import type { Metadata } from "next";
import { Wordmark } from "@/components/brand";
import { inviteCodeFromPath } from "@/domain/invites";
import { previewInvite } from "@/lib/club-invite-preview";
import { getAuthProviders } from "@/lib/auth-providers";
import { safeNextPath } from "@/lib/safe-next";
import { SignInForm } from "./sign-in-form";

export const metadata: Metadata = { title: "Sign in" };

export default async function SignInPage({ searchParams }: PageProps<"/sign-in">) {
  const params = await searchParams;
  const next = safeNextPath(typeof params.next === "string" ? params.next : null);
  const error = typeof params.error === "string" ? params.error : null;
  // Came from a club invite: name the club, so a new person knows why they're signing in.
  const [providers, invite] = await Promise.all([getAuthProviders(), previewInvite(inviteCodeFromPath(next) ?? "")]);

  return (
    <main id="main" tabIndex={-1} className="flex min-h-dvh flex-col items-center justify-center px-6 py-12">
      <div className="flex w-full max-w-sm flex-col gap-8">
        <Wordmark />
        <SignInForm
          next={next}
          initialError={error}
          joiningClub={invite?.club_name ?? null}
          // Apple on the web needs a Services ID and a secret Apple expires every 6 months, so it is
          // opt-in. The iPhone app uses native Sign in with Apple, which needs neither.
          appleEnabled={providers.apple && process.env.AUTH_APPLE_ON_WEB === "true"}
          googleEnabled={providers.google}
        />
      </div>
    </main>
  );
}
