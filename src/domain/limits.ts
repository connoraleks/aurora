// Limits the browser checks too. Kept apart from the zod schemas that use them (auth.ts,
// feedback.ts) so a client component can import them without shipping zod (~30 KB gzipped).

/** Matches `auth.minimum_password_length` in supabase/config.jsonc. bcrypt ignores bytes past 72. */
export const MIN_PASSWORD_LENGTH = 8;

/** Longest feedback message; ios/Aurora/Settings/FeedbackView.swift mirrors it. */
export const FEEDBACK_MAX = 2000;
