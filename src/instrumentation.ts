import type { Instrumentation } from "next";

/** Next.js calls this when a page, a route or a server action throws. */
export const onRequestError: Instrumentation.onRequestError = async (error, request, context) => {
  if (process.env.NEXT_RUNTIME !== "nodejs" || !process.env.AURORA_ERROR_REPORTS) return;
  const { sendServerError } = await import("@/lib/server-error-reports");
  await sendServerError(error, request.headers.cookie, context);
};
