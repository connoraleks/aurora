import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, statSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { expect, it } from "vitest";
import { zip } from "./make-zip";

it("makes a zip that unpacks, with a start file that may be run", () => {
  const dir = mkdtempSync(join(tmpdir(), "zip-"));
  try {
    writeFileSync(join(dir, "a.zip"), zip([{ name: "At home/Start.command", data: Buffer.from("echo hi\n".repeat(50)), runs: true }, { name: "At home/Café.md", data: Buffer.from("") }]));
    // Python is on every machine that runs these; it checks each file's sum as it reads.
    execFileSync("python3", ["-c", "import sys,zipfile,os\nz=zipfile.ZipFile(sys.argv[1]); assert z.testzip() is None\nfor i in z.infolist():\n  p=z.extract(i,sys.argv[2]); os.chmod(p,(i.external_attr>>16)&0o777)", join(dir, "a.zip"), dir]);
    expect(readFileSync(join(dir, "At home/Start.command"), "utf8")).toBe("echo hi\n".repeat(50));
    expect(statSync(join(dir, "At home/Start.command")).mode & 0o777).toBe(0o755);
    expect(statSync(join(dir, "At home/Café.md")).size).toBe(0);
  } finally {
    rmSync(dir, { recursive: true });
  }
});
