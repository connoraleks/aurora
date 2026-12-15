import { NextResponse } from "next/server";
import { isOurWorkflow } from "@/lib/github-oidc";
import { createAdminClient } from "@/lib/supabase/admin";

// Receives the Discord webhook and App Store Connect key from the repository's GitHub secrets
// (.github/workflows/store-updates-secrets.yml), so nobody has to copy them anywhere by hand.
// Only GitHub's signed token for that workflow, run on main, gets in. Answers with the names
// of what is set, never values.
export const dynamic = "force-dynamic";

const WEBHOOK = /^https:\/\/((ptb|canary)\.)?discord(app)?\.com\/api\/webhooks\/\d+\/[\w-]+$/;
const KEY_ID = /^[A-Z0-9]{8,12}$/;
const ISSUER = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

// Each field the workflow sends, the database argument it fills, and what a good value looks like.
const FIELDS = [
  { field: "discordWebhookUrl", arg: "p_webhook", ok: (t: string) => WEBHOOK.test(t) },
  { field: "ascKeyId", arg: "p_asc_key_id", ok: (t: string) => KEY_ID.test(t) },
  { field: "ascIssuerId", arg: "p_asc_issuer_id", ok: (t: string) => ISSUER.test(t) },
  { field: "ascPrivateKey", arg: "p_asc_private_key", ok: (t: string) => t.includes("BEGIN PRIVATE KEY") && t.length < 4000 },
] as const;

export async function POST(request: Request) {
  const token = /^Bearer (\S{20,8000})$/.exec(request.headers.get("authorization") ?? "")?.[1];
  let trusted = false;
  try {
    trusted = Boolean(token) && (await isOurWorkflow(token!, "store-updates-secrets.yml"));
  } catch (e) {
    console.error("store updates secrets: couldn't check the token", (e as Error).message);
    return NextResponse.json({ error: "try again" }, { status: 503 });
  }
  if (!trusted) return NextResponse.json({ error: "unauthorized" }, { status: 401 });

  const body = (await request.json().catch(() => ({}))) as Record<string, unknown>;
  const values: Record<string, string | null> = {};
  const rejected: string[] = [];
  for (const { field, arg, ok } of FIELDS) {
    const text = typeof body[field] === "string" ? (body[field] as string).trim() : "";
    // A missing field leaves that setting as it is; one that looks wrong too, and is reported.
    values[arg] = text && ok(text) ? text : null;
    if (text && !values[arg]) rejected.push(field);
  }

  const admin = createAdminClient();
  if (!admin) return NextResponse.json({ error: "not configured" }, { status: 503 });
  const { data, error } = await admin.rpc("save_store_updates_secrets", values);
  if (error) {
    console.error("store updates secrets: save failed", error.message);
    return NextResponse.json({ error: "save failed" }, { status: 500 });
  }
  return NextResponse.json({ set: data, rejected });
}
