import "server-only";

/**
 * Notification emails through Resend (the same service that sends sign-in codes).
 * Env: RESEND_API_KEY. From address defaults to noreply@bookworms.live (NOTIFY_FROM_EMAIL).
 */

export function emailConfigured(): boolean {
  return Boolean(process.env.RESEND_API_KEY?.trim());
}

const escapeHtml = (s: string) =>
  s.replaceAll("&", "&amp;").replaceAll("<", "&lt;").replaceAll(">", "&gt;").replaceAll('"', "&quot;");

export interface EmailMessage {
  to: string;
  title: string;
  body: string | null;
  url: string;
  settingsUrl: string;
}

/** Plain, readable HTML in the app's Paper colours. Exported for tests. */
export function renderEmail(m: EmailMessage): { subject: string; html: string; text: string } {
  const body = m.body ? `<p style="margin:0 0 20px;font-size:16px;line-height:1.5;color:#3d362c">${escapeHtml(m.body)}</p>` : "";
  const html = `<!doctype html><html><body style="margin:0;background:#f4efe4;padding:32px 16px;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',sans-serif">
<div style="max-width:520px;margin:0 auto;background:#fffdf8;border-radius:16px;padding:28px">
<p style="margin:0 0 16px;font-family:Georgia,serif;font-size:14px;color:#8a7f6e">Book Worms</p>
<h1 style="margin:0 0 12px;font-family:Georgia,serif;font-size:22px;line-height:1.3;color:#1f1a14">${escapeHtml(m.title)}</h1>
${body}
<a href="${escapeHtml(m.url)}" style="display:inline-block;background:#1f1a14;color:#f4efe4;text-decoration:none;padding:10px 20px;border-radius:999px;font-size:15px">Open Book Worms</a>
</div>
<p style="max-width:520px;margin:16px auto 0;font-size:12px;color:#8a7f6e;text-align:center">You get these because of your notification settings. <a href="${escapeHtml(m.settingsUrl)}" style="color:#8a7f6e">Change them</a>.</p>
</body></html>`;
  const text = `${m.title}\n\n${m.body ? `${m.body}\n\n` : ""}${m.url}\n\nChange which emails you get: ${m.settingsUrl}\n`;
  return { subject: m.title, html, text };
}

/**
 * "failed": may work later (Resend down, busy, slow, or our key refused), so it is tried
 * again. "rejected": Resend will never take this message (a bad address, say), so it isn't.
 */
export type EmailResult = "sent" | "failed" | "rejected";

export async function sendEmail(m: EmailMessage): Promise<EmailResult> {
  const key = process.env.RESEND_API_KEY?.trim();
  if (!key) return "rejected";
  const { subject, html, text } = renderEmail(m);
  try {
    const res = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: { Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        from: process.env.NOTIFY_FROM_EMAIL?.trim() || "Book Worms <noreply@bookworms.live>",
        to: [m.to],
        subject,
        html,
        text,
        headers: { "List-Unsubscribe": `<${m.settingsUrl}>` },
      }),
      signal: AbortSignal.timeout(8000),
    });
    if (res.ok) return "sent";
    console.error("resend failed", res.status, await res.text().catch(() => ""));
    return res.status === 401 || res.status === 403 || res.status === 429 || res.status >= 500 ? "failed" : "rejected";
  } catch (err) {
    console.error("resend failed", (err as Error).message);
    return "failed";
  }
}
