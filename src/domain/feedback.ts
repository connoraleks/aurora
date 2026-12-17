/**
 * In-app feedback ("Send feedback" in Settings, web + iPhone). A one-way note to the people
 * who run Book Worms; it lands in the operator inbox at /reports. The iPhone app mirrors the
 * limits in ios/Aurora/Settings/FeedbackView.swift.
 */
import { z } from "zod";
import { FEEDBACK_MAX } from "./limits";

// Client components import it from ./limits, which has no zod.
export { FEEDBACK_MAX };

export const feedbackSchema = z.object({
  body: z
    .string()
    .trim()
    .min(1, "Write a few words first.")
    .max(FEEDBACK_MAX, `Keep it under ${FEEDBACK_MAX} characters.`),
  screen: z.string().trim().max(200).optional(),
});

/** A short description of the browser, without anything that identifies the person. */
export function describeBrowser(userAgent: string | null | undefined): string | null {
  if (!userAgent) return null;
  const os = /iPhone|iPad/.test(userAgent)
    ? "iOS"
    : /Android/.test(userAgent)
      ? "Android"
      : /Mac OS X/.test(userAgent)
        ? "macOS"
        : /Windows/.test(userAgent)
          ? "Windows"
          : /Linux/.test(userAgent)
            ? "Linux"
            : "Other";
  const browser = /Vivaldi/.test(userAgent)
    ? "Vivaldi"
    : /Edg\//.test(userAgent)
      ? "Edge"
      : /Firefox|FxiOS/.test(userAgent)
        ? "Firefox"
        : /Chrome|CriOS/.test(userAgent)
          ? "Chrome"
          : /Safari/.test(userAgent)
            ? "Safari"
            : "Browser";
  const mobile = /Mobile/.test(userAgent) ? ", mobile" : "";
  return `${browser} on ${os}${mobile}`;
}
