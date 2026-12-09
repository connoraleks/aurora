import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;

beforeAll(async () => {
  db = await createTestDb();
  const withPassword = await db.createUser("reader@example.com");
  await db.admin("update auth.users set encrypted_password = '$2a$10$hash' where id = $1", [withPassword]);
  const passwordless = await db.createUser("coder@example.com");
  await db.admin("update auth.users set encrypted_password = '' where id = $1", [passwordless]);
  const gone = await db.createUser("gone@example.com");
  await db.admin("update auth.users set encrypted_password = '$2a$10$hash', deleted_at = now() where id = $1", [gone]);
});

afterAll(async () => {
  await db?.close();
});

describe("sign_in_method", () => {
  const method = (email: string) =>
    db.as(null, async (q) => (await q<{ m: string }>("select public.sign_in_method($1) as m", [email]))[0].m);

  it("asks for a password only when the account has one", async () => {
    expect(await method("reader@example.com")).toBe("password");
    expect(await method("  Reader@Example.com ")).toBe("password");
    expect(await method("coder@example.com")).toBe("code");
    expect(await method("gone@example.com")).toBe("code");
  });

  it("answers code for unknown emails", async () => {
    expect(await method("nobody@example.com")).toBe("code");
  });

  it("does not open auth.users to visitors", async () => {
    await expect(db.as(null, (q) => q("select email from auth.users"))).rejects.toThrow();
  });
});
