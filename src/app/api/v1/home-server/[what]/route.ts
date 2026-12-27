import { NextResponse } from "next/server";
import { z } from "zod";
import { createAdminClient } from "@/lib/supabase/admin";

/**
 * What a member's own computer asks us (home-server/server.mjs). It has no account: it proves
 * itself with the secret it got when its owner typed a code there, which the database checks
 * (20270405000200_book_file_lending.sql). No book, title or file name comes through here.
 *
 *   POST connect { code, name }                          → { id, secret }, or 404
 *   POST on      { id, secret, address, homeAddress }    → { connected }
 *   POST ticket  { id, secret, ticket }                  → { ticket: { for, file? } | null }
 */
const proof = { id: z.uuid(), secret: z.string().max(100) };
const questions = {
  connect: z.object({ code: z.string().max(40), name: z.string().max(200) }),
  on: z.object({ ...proof, address: z.string().max(300).nullish(), homeAddress: z.string().max(60).nullish() }),
  ticket: z.object({ ...proof, ticket: z.string().max(100) }),
};

export async function POST(request: Request, { params }: RouteContext<"/api/v1/home-server/[what]">) {
  const { what } = await params;
  const body = await request.json().catch(() => null);
  const admin = createAdminClient();
  if (!admin) return NextResponse.json({ error: "unavailable" }, { status: 503 });
  const bad = () => NextResponse.json({ error: "bad_request" }, { status: 400 });
  const failed = (message: string) => {
    console.warn("Home server request failed", what, message);
    return NextResponse.json({ error: "failed" }, { status: 500 });
  };

  if (what === "connect") {
    const q = questions.connect.safeParse(body);
    if (!q.success) return bad();
    const { data, error } = await admin.rpc("connect_book_server", { p_code: q.data.code, p_name: q.data.name });
    if (error) return failed(error.message);
    return data ? NextResponse.json(data) : NextResponse.json({ error: "wrong_code" }, { status: 404 });
  }
  if (what === "on") {
    const q = questions.on.safeParse(body);
    if (!q.success) return bad();
    const { data, error } = await admin.rpc("book_server_is_on", {
      p_server: q.data.id, p_secret: q.data.secret, p_address: q.data.address ?? null, p_home_address: q.data.homeAddress ?? null,
    });
    return error ? failed(error.message) : NextResponse.json({ connected: data === true });
  }
  if (what === "ticket") {
    const q = questions.ticket.safeParse(body);
    if (!q.success) return bad();
    const { data, error } = await admin.rpc("check_book_ticket", { p_server: q.data.id, p_secret: q.data.secret, p_ticket: q.data.ticket });
    return error ? failed(error.message) : NextResponse.json({ ticket: data ?? null });
  }
  return NextResponse.json({ error: "not_found" }, { status: 404 });
}
