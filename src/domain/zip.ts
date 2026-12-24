/**
 * A small zip reader for export files (Amazon's Audible data comes as a zip): finds entries
 * through the central directory and inflates them with the platform's DecompressionStream,
 * which browsers, iOS Safari 16.4+ and Node 18+ all have. Stored and deflated entries only;
 * no encryption, no zip64. Enough for exports without a dependency. And a smaller writer, for
 * the Apple Wallet card (src/lib/wallet-pass.ts).
 */

export class ZipError extends Error {}

export interface ZipEntry {
  name: string;
  bytes: Uint8Array;
}

/** Caps, so one upload can't make us inflate gigabytes ("zip bombs"). */
export const ZIP_LIMITS = { entries: 2000, entryBytes: 60 * 1024 * 1024, totalBytes: 120 * 1024 * 1024 };

/** "PK\x03\x04" (or an empty archive's "PK\x05\x06") at the start. */
export function isZip(bytes: Uint8Array): boolean {
  return bytes.length >= 4 && bytes[0] === 0x50 && bytes[1] === 0x4b && (bytes[2] === 3 || bytes[2] === 5) && (bytes[3] === 4 || bytes[3] === 6);
}

const EOCD = 0x06054b50;
const CENTRAL = 0x02014b50;
const LOCAL = 0x04034b50;

async function inflateRaw(data: Uint8Array, limit: number): Promise<Uint8Array> {
  const stream = new Blob([data as BlobPart]).stream().pipeThrough(new DecompressionStream("deflate-raw"));
  const reader = stream.getReader();
  const chunks: Uint8Array[] = [];
  let size = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    size += value.length;
    if (size > limit) {
      await reader.cancel();
      throw new ZipError("A file inside that zip is too big to be an export.");
    }
    chunks.push(value);
  }
  const out = new Uint8Array(size);
  let at = 0;
  for (const c of chunks) {
    out.set(c, at);
    at += c.length;
  }
  return out;
}

/**
 * Every file in the archive whose name passes `want` (folders skipped), inflated.
 * Throws ZipError for anything it can't read.
 */
export async function readZip(bytes: Uint8Array, want: (name: string) => boolean = () => true): Promise<ZipEntry[]> {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  // The end-of-central-directory record sits in the last 22 bytes plus up to 64 KB of comment.
  let eocd = -1;
  for (let i = bytes.length - 22; i >= Math.max(0, bytes.length - 22 - 0xffff); i--) {
    if (view.getUint32(i, true) === EOCD) {
      eocd = i;
      break;
    }
  }
  if (eocd < 0) throw new ZipError("That zip file looks cut short. Download it again and choose the new copy.");
  const count = view.getUint16(eocd + 10, true);
  let at = view.getUint32(eocd + 16, true);
  if (count > ZIP_LIMITS.entries) throw new ZipError("That zip has more files than any export we know.");

  const decoder = new TextDecoder();
  const entries: ZipEntry[] = [];
  let total = 0;
  for (let n = 0; n < count; n++) {
    if (at + 46 > bytes.length || view.getUint32(at, true) !== CENTRAL) throw new ZipError("Couldn't read that zip file.");
    const flags = view.getUint16(at + 8, true);
    const method = view.getUint16(at + 10, true);
    const compressed = view.getUint32(at + 20, true);
    const size = view.getUint32(at + 24, true);
    const nameLength = view.getUint16(at + 28, true);
    const extraLength = view.getUint16(at + 30, true);
    const commentLength = view.getUint16(at + 32, true);
    const local = view.getUint32(at + 42, true);
    const name = decoder.decode(bytes.subarray(at + 46, at + 46 + nameLength));
    at += 46 + nameLength + extraLength + commentLength;

    if (name.endsWith("/") || !want(name)) continue;
    if (flags & 1) throw new ZipError("That zip is password-protected. Choose the file Amazon sent as it came.");
    if (compressed === 0xffffffff || size === 0xffffffff || local === 0xffffffff) throw new ZipError("That zip is too big to be an export.");
    if (size > ZIP_LIMITS.entryBytes) throw new ZipError("A file inside that zip is too big to be an export.");
    total += size;
    if (total > ZIP_LIMITS.totalBytes) throw new ZipError("That zip holds more than any export we know.");

    if (local + 30 > bytes.length || view.getUint32(local, true) !== LOCAL) throw new ZipError("Couldn't read that zip file.");
    const start = local + 30 + view.getUint16(local + 26, true) + view.getUint16(local + 28, true);
    const data = bytes.subarray(start, start + compressed);
    if (data.length < compressed) throw new ZipError("That zip file looks cut short. Download it again and choose the new copy.");
    if (method === 0) entries.push({ name, bytes: data.slice() });
    else if (method === 8) {
      try {
        entries.push({ name, bytes: await inflateRaw(data, ZIP_LIMITS.entryBytes) });
      } catch (error) {
        if (error instanceof ZipError) throw error;
        throw new ZipError("Couldn't read that zip file.");
      }
    } else throw new ZipError("That zip uses a kind of compression we can't read. Choose the file Amazon sent as it came.");
  }
  return entries;
}

/** The text of a file, UTF-8 (byte-order mark dropped), or Latin-1 if it isn't valid UTF-8. */
export function decodeText(bytes: Uint8Array): string {
  try {
    return new TextDecoder("utf-8", { fatal: true }).decode(bytes).replace(/^\uFEFF/, "");
  } catch {
    return new TextDecoder("latin1").decode(bytes);
  }
}

const crcTable = Uint32Array.from({ length: 256 }, (_, n) => {
  let c = n;
  for (let bit = 0; bit < 8; bit++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
  return c;
});
function crc32(bytes: Uint8Array): number {
  let crc = 0xffffffff;
  for (const byte of bytes) crc = crcTable[(crc ^ byte) & 0xff] ^ (crc >>> 8);
  return (crc ^ 0xffffffff) >>> 0;
}

/** A zip of a few small files, stored as they are (pictures and signatures don't shrink). */
export function writeZip(entries: readonly ZipEntry[]): Uint8Array {
  const encoder = new TextEncoder();
  const files = entries.map((e) => ({ name: encoder.encode(e.name), bytes: e.bytes, crc: crc32(e.bytes) }));
  const total = files.reduce((sum, f) => sum + 30 + 46 + f.name.length * 2 + f.bytes.length, 22);
  const out = new Uint8Array(total);
  const view = new DataView(out.buffer);
  // What the entry's own header and the directory at the end both say about it, from "version needed" on.
  const describe = (at: number, f: (typeof files)[number]) => {
    view.setUint16(at, 20, true);
    view.setUint16(at + 2, 0x0800, true); // names are UTF-8
    view.setUint16(at + 8, 0x21, true); // 1980-01-01: a zip can't say "no date"
    view.setUint32(at + 10, f.crc, true);
    view.setUint32(at + 14, f.bytes.length, true);
    view.setUint32(at + 18, f.bytes.length, true);
    view.setUint16(at + 22, f.name.length, true);
  };
  let at = 0;
  const starts = files.map((f) => {
    const start = at;
    view.setUint32(at, LOCAL, true);
    describe(at + 4, f);
    out.set(f.name, at + 30);
    out.set(f.bytes, at + 30 + f.name.length);
    at += 30 + f.name.length + f.bytes.length;
    return start;
  });
  const directory = at;
  files.forEach((f, i) => {
    view.setUint32(at, CENTRAL, true);
    view.setUint16(at + 4, 20, true);
    describe(at + 6, f);
    view.setUint32(at + 42, starts[i], true);
    out.set(f.name, at + 46);
    at += 46 + f.name.length;
  });
  view.setUint32(at, EOCD, true);
  view.setUint16(at + 8, files.length, true);
  view.setUint16(at + 10, files.length, true);
  view.setUint32(at + 12, at - directory, true);
  view.setUint32(at + 16, directory, true);
  return out;
}
