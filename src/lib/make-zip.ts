import { crc32, deflateRawSync } from "node:zlib";

export interface ZipEntry {
  name: string;
  data: Buffer;
  /** May be run (a start file on a Mac). */
  runs?: boolean;
}

/** A plain zip file, made in memory: enough for a small download the website hands out. */
export function zip(entries: readonly ZipEntry[], when = new Date()): Buffer {
  const date = ((when.getUTCFullYear() - 1980) << 9) | ((when.getUTCMonth() + 1) << 5) | when.getUTCDate();
  const files: Buffer[] = [];
  const index: Buffer[] = [];
  let at = 0;
  for (const { name, data, runs } of entries) {
    const path = Buffer.from(name, "utf8");
    const packed = deflateRawSync(data);
    // What both records say of a file: names in UTF-8, deflated, midnight of `when`.
    const about = Buffer.alloc(26);
    about.writeUInt16LE(20, 0);
    about.writeUInt16LE(0x0800, 2);
    about.writeUInt16LE(8, 4);
    about.writeUInt16LE(date, 8);
    about.writeUInt32LE(crc32(data), 10);
    about.writeUInt32LE(packed.length, 14);
    about.writeUInt32LE(data.length, 18);
    about.writeUInt16LE(path.length, 22);
    files.push(Buffer.from("PK\x03\x04", "latin1"), about, path, packed);

    const rest = Buffer.alloc(14);
    // A regular file, with the permissions a Mac or Linux gives it.
    rest.writeUInt32LE(((0o100000 | (runs ? 0o755 : 0o644)) << 16) >>> 0, 6);
    rest.writeUInt32LE(at, 10);
    // 3: made on Unix, so those permissions are read.
    index.push(Buffer.from("PK\x01\x02", "latin1"), Buffer.from([20, 3]), about, rest, path);
    at += 4 + about.length + path.length + packed.length;
  }
  const list = Buffer.concat(index);
  const end = Buffer.alloc(22);
  end.write("PK\x05\x06", 0, "latin1");
  end.writeUInt16LE(entries.length, 8);
  end.writeUInt16LE(entries.length, 10);
  end.writeUInt32LE(list.length, 12);
  end.writeUInt32LE(at, 16);
  return Buffer.concat([...files, list, end]);
}
