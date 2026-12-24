import { execFileSync } from "node:child_process";
import { mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { readZip, writeZip } from "./zip";

const bytes = (text: string) => new TextEncoder().encode(text);

describe("writeZip", () => {
  it("writes what readZip reads back", async () => {
    const files = [
      { name: "pass.json", bytes: bytes('{"a":1}') },
      { name: "empty", bytes: new Uint8Array() },
      { name: "Łódź.txt", bytes: bytes("é".repeat(500)) },
    ];
    expect(await readZip(writeZip(files))).toEqual(files);
  });

  it("is a zip other programs accept, checksums included", () => {
    const file = join(mkdtempSync(join(tmpdir(), "zip-")), "a.zip");
    writeFileSync(file, writeZip([{ name: "one.txt", bytes: bytes("one") }, { name: "two.txt", bytes: bytes("two") }]));
    expect(execFileSync("python3", ["-I", "-c", "import sys, zipfile; z = zipfile.ZipFile(sys.argv[1]); print(z.testzip(), z.namelist())", file], { encoding: "utf8" }).trim()).toBe("None ['one.txt', 'two.txt']");
  });
});
