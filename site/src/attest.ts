// Proves that a report comes from Tilux itself, on a real Mac. Apple's App Attest makes a key in the Mac's Secure Enclave
// and signs a certificate for it. The certificate names the app that asked and holds a hash of the report, so a
// copy of the app with changes, a script or a changed report can't get a valid one.
//
// The steps are Apple's: https://developer.apple.com/documentation/devicecheck/validating-apps-that-connect-to-your-server
import { createHash, X509Certificate } from "node:crypto";
import { decode, decodeFirst } from "cborg";

// https://www.apple.com/certificateauthority/Apple_App_Attestation_Root_CA.pem
export const appleRoot = new X509Certificate(`-----BEGIN CERTIFICATE-----
MIICITCCAaegAwIBAgIQC/O+DvHN0uD7jG5yH2IXmDAKBggqhkjOPQQDAzBSMSYwJAYDVQQDDB1B
cHBsZSBBcHAgQXR0ZXN0YXRpb24gUm9vdCBDQTETMBEGA1UECgwKQXBwbGUgSW5jLjETMBEGA1UE
CAwKQ2FsaWZvcm5pYTAeFw0yMDAzMTgxODMyNTNaFw00NTAzMTUwMDAwMDBaMFIxJjAkBgNVBAMM
HUFwcGxlIEFwcCBBdHRlc3RhdGlvbiBSb290IENBMRMwEQYDVQQKDApBcHBsZSBJbmMuMRMwEQYD
VQQIDApDYWxpZm9ybmlhMHYwEAYHKoZIzj0CAQYFK4EEACIDYgAERTHhmLW07ATaFQIEVwTtT4dy
ctdhNbJhFs/Ii2FdCgAHGbpphY3+d8qjuDngIN3WVhQUBHAoMeQ/cLiP1sOUtgjqK9auYen1mMEv
Rq9Sk3Jm5X8U62H+xTD3FE9TgS41o0IwQDAPBgNVHRMBAf8EBTADAQH/MB0GA1UdDgQWBBSskRBT
M72+aEH/pwyp5frq5eWKoTAOBgNVHQ8BAf8EBAMCAQYwCgYIKoZIzj0EAwMDaAAwZQIwQgFGnByv
siVbpTKwSga0kP0e8EeDS4+sQmTvb7vn53O5+FRXgeLhpJ06ysC5PrOyAjEAp5U4xDgEgllF7En3
VcE3iexZZtKeYnpqtijVoyFraWVIyd/dganmrduC1bmTBGwD
-----END CERTIFICATE-----`);

/** What the key's policy must be on a Mac: System Integrity Protection and full security are on. */
export const macPolicy = Buffer.from("MEAMAjExMDowCQwCb2uhAwEB/zAJDAJvYaEDAQH/MAsMBG9kZWyhAwEB/zAVDARvc2duoAYMBHJzZWMwBaYDAgEB", "base64");
const production = Buffer.from("appattest\0\0\0\0\0\0\0");
const developerId = 6;

export class NotGenuine extends Error {}

function check(fine: unknown, why: string): asserts fine {
  if (!fine) throw new NotGenuine(why);
}

const sha256 = (...parts: Uint8Array[]) => createHash("sha256").update(Buffer.concat(parts)).digest();

export type Proof = {
  /** Identifies this one proof. The app makes a new one for each report. */
  id: string;
  /** The version of Tilux, according to macOS. */
  version: string;
};

/** Throws `NotGenuine` unless the app `appId` (team and bundle ID) attested exactly these `signed` bytes. */
export function verify(attestation: Uint8Array, signed: Uint8Array, appId: string, now = new Date(), root = appleRoot): Proof {
  let certificates: X509Certificate[];
  let auth: Buffer;
  try {
    const { fmt, attStmt, authData } = decode(attestation);
    check(fmt === "apple-appattest" && authData instanceof Uint8Array && attStmt.x5c.length === 2, "not an App Attest object");
    certificates = attStmt.x5c.map((der: Uint8Array) => new X509Certificate(der));
    auth = Buffer.from(authData);
  } catch (error) {
    throw error instanceof NotGenuine ? error : new NotGenuine("unreadable attestation");
  }

  const [leaf, issuer] = certificates as [X509Certificate, X509Certificate];
  check(issuer.ca && issuer.checkIssued(root) && issuer.verify(root.publicKey), "issuer is not Apple's");
  check(!leaf.ca && leaf.checkIssued(issuer) && leaf.verify(issuer.publicKey), "certificate is not Apple's");
  for (const { validFrom, validTo } of [leaf, issuer]) {
    check(new Date(validFrom) <= now && now <= new Date(validTo), "certificate is out of date");
  }

  // From here on, the certificate can be trusted. It has to be about these bytes.
  const nonce = extension(leaf, "2a864886f763640802");
  check(nonce && octets(nonce)?.equals(sha256(auth, sha256(signed))), "certificate is for something else");
  const policy = extension(leaf, "2a864886f763640806");
  check(policy && (octets(policy) ?? policy).equals(macPolicy), "the Mac's protections are not all on");

  check(auth.length > 87, "authenticator data is too short");
  check(auth.subarray(0, 32).equals(sha256(Buffer.from(appId))), "another app");
  check(auth.readUInt32BE(33) === 0, "the key was used before");
  check(auth.subarray(37, 53).equals(production), "not the production environment");
  const { x, y } = leaf.publicKey.export({ format: "jwk" });
  check(x && y, "unexpected kind of key");
  const id = sha256(Buffer.from([4]), Buffer.from(x, "base64url"), Buffer.from(y, "base64url"));
  check(auth.readUInt16BE(53) === 32 && auth.subarray(55, 87).equals(id), "another key");

  let facts: Map<unknown, unknown>;
  try {
    const [, rest] = decodeFirst(auth.subarray(87), { useMaps: true });
    facts = decode(rest, { useMaps: true });
  } catch {
    throw new NotGenuine("unreadable facts about the app");
  }
  const category = facts.get("apple_validation_category_01");
  check(category === developerId, `signed in another way (${String(category)})`);
  const version = facts.get("apple_bundle_version_01");
  check(typeof version === "string", "no version");
  return { id: id.toString("hex"), version };
}

// ---- Just enough DER to read an extension of a certificate that Apple signed

type Element = { tag: number; body: Buffer };

function elements(der: Buffer): Element[] {
  const out: Element[] = [];
  for (let at = 0; at < der.length; ) {
    const tag = der.readUInt8(at++);
    let length = der.readUInt8(at++);
    if (length > 0x80) {
      const size = length & 0x7f;
      length = der.readUIntBE(at, size);
      at += size;
    }
    out.push({ tag, body: der.subarray(at, at + length) });
    at += length;
  }
  return out;
}

const constructed = ({ tag }: Element) => (tag & 0x20) !== 0;

/** The value of the extension with this identifier, given in hex. */
function extension(certificate: X509Certificate, oid: string): Buffer | null {
  const signed = elements(elements(certificate.raw)[0]!.body)[0]!;
  const list = elements(signed.body).find(({ tag }) => tag === 0xa3);
  for (const { body } of list ? elements(elements(list.body)[0]!.body) : []) {
    const parts = elements(body);
    if (parts[0]?.tag === 0x06 && parts[0].body.toString("hex") === oid) return parts.at(-1)!.body;
  }
  return null;
}

/** The first octet string inside. */
function octets(der: Buffer): Buffer | null {
  for (const element of elements(der)) {
    if (element.tag === 0x04) return element.body;
    const inside = constructed(element) ? octets(element.body) : null;
    if (inside) return inside;
  }
  return null;
}
