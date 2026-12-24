import "server-only";

import { createHash, createPrivateKey, sign, X509Certificate, type KeyObject } from "node:crypto";

/**
 * A PKCS #7 (CMS, RFC 5652) detached signature: the one file format an Apple Wallet pass needs
 * that Node has no call for. The signing itself is Node's; this writes the envelope around it.
 * One RSA signer, SHA-256, with the attributes Apple asks for (content type, time and digest).
 */

type Bytes = Uint8Array;

/** One DER value: its tag, its length, its contents. */
function der(tag: number, ...contents: Bytes[]): Buffer {
  const body = Buffer.concat(contents);
  if (body.length < 0x80) return Buffer.concat([Buffer.from([tag, body.length]), body]);
  const size: number[] = [];
  for (let n = body.length; n > 0; n = Math.floor(n / 256)) size.unshift(n % 256);
  return Buffer.concat([Buffer.from([tag, 0x80 | size.length, ...size]), body]);
}
const SEQUENCE = 0x30;
const SET = 0x31;
const OCTETS = 0x04;
/** "[0]", written over the tag it stands for. */
const CONTEXT_0 = 0xa0;

const NULL = Buffer.from([0x05, 0x00]);
const VERSION_1 = Buffer.from([0x02, 0x01, 0x01]);

function oid(dotted: string): Buffer {
  const [a, b, ...rest] = dotted.split(".").map(Number);
  const base128 = (n: number): number[] => (n < 128 ? [n] : [...base128(Math.floor(n / 128)).map((x) => x | 0x80), n % 128]);
  return der(0x06, Buffer.from([a * 40 + b, ...rest.flatMap(base128)]));
}
const DATA = oid("1.2.840.113549.1.7.1");
const SIGNED_DATA = oid("1.2.840.113549.1.7.2");
const CONTENT_TYPE = oid("1.2.840.113549.1.9.3");
const MESSAGE_DIGEST = oid("1.2.840.113549.1.9.4");
const SIGNING_TIME = oid("1.2.840.113549.1.9.5");
const SHA_256 = der(SEQUENCE, oid("2.16.840.1.101.3.4.2.1"), NULL);
const RSA = der(SEQUENCE, oid("1.2.840.113549.1.1.1"), NULL);

/** "261224120000Z". */
function utcTime(at: Date): Buffer {
  return der(0x17, Buffer.from(`${at.toISOString().slice(2, 19).replace(/[-:T]/g, "")}Z`, "ascii"));
}

/** The values inside a DER sequence, each whole. */
function children(value: Bytes): Buffer[] {
  const all = Buffer.from(value);
  /** Where the value at `at` has its contents, and where it ends. */
  const measure = (at: number) => {
    const first = all[at + 1];
    const bytes = first & 0x80 ? first & 0x7f : 0;
    const length = bytes ? all.readUIntBE(at + 2, bytes) : first;
    return { from: at + 2 + bytes, to: at + 2 + bytes + length };
  };
  const { from, to } = measure(0);
  const found: Buffer[] = [];
  for (let at = from; at < to; ) {
    const end = measure(at).to;
    found.push(all.subarray(at, end));
    at = end;
  }
  return found;
}

/** A certificate's issuer and serial number, which say whose signature it is. */
function issuerAndSerial(certificate: X509Certificate): Buffer {
  const [body] = children(certificate.raw);
  const fields = children(body);
  // The version comes first, when it is written at all.
  const [serial, , issuer] = fields[0][0] === CONTEXT_0 ? fields.slice(1) : fields;
  return der(SEQUENCE, issuer, serial);
}

/** Signs `content` without including it. `chain` holds the certificates between the signer's and a root. */
export function signDetached(content: Bytes, { certificate, key, chain = [], at = new Date() }: { certificate: X509Certificate; key: KeyObject | string; chain?: readonly X509Certificate[]; at?: Date }): Buffer {
  const digest = createHash("sha256").update(content).digest();
  const attributes = [
    der(SEQUENCE, CONTENT_TYPE, der(SET, DATA)),
    der(SEQUENCE, SIGNING_TIME, der(SET, utcTime(at))),
    der(SEQUENCE, MESSAGE_DIGEST, der(SET, der(OCTETS, digest))),
  ].sort(Buffer.compare);
  // What is signed is the attributes as a plain set; in the envelope the same bytes wear another tag.
  const signature = sign("sha256", der(SET, ...attributes), typeof key === "string" ? createPrivateKey(key) : key);
  const signer = der(SEQUENCE, VERSION_1, issuerAndSerial(certificate), SHA_256, der(CONTEXT_0, ...attributes), RSA, der(OCTETS, signature));
  const signed = der(SEQUENCE, VERSION_1, der(SET, SHA_256), der(SEQUENCE, DATA), der(CONTEXT_0, certificate.raw, ...chain.map((c) => c.raw)), der(SET, signer));
  return der(SEQUENCE, SIGNED_DATA, der(CONTEXT_0, signed));
}
