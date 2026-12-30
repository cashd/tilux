import { afterEach, beforeAll, expect, spyOn, test } from "bun:test";
import { createHash, X509Certificate } from "node:crypto";
import { mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { encode } from "cborg";
import { macPolicy, verify } from "./attest.js";
import app from "./index.js";
import { file, open, type Report, toIssue } from "./reports.js";

// ---- A stand-in for Apple, with its own root certificate

const appId = "TEAM123456.dev.cashd.tilux";
const folder = mkdtempSync(join(tmpdir(), "tilux-attest-"));
const at = (name: string) => join(folder, name);
const sha256 = (...parts: Uint8Array[]) => createHash("sha256").update(Buffer.concat(parts)).digest();
const load = (name: string) => new X509Certificate(readFileSync(at(name)));

function openssl(...args: string[]) {
  const { exitCode, stderr } = Bun.spawnSync(["openssl", ...args], { cwd: folder });
  if (exitCode !== 0) throw new Error(stderr.toString());
}

function certify(name: string, signer: string | null, extensions: string) {
  writeFileSync(at(`${name}.ext`), extensions);
  openssl("req", "-new", "-key", `${name}.key`, "-subj", `/CN=${name}`, "-out", `${name}.csr`);
  const by = signer ? ["-CA", `${signer}.pem`, "-CAkey", `${signer}.key`, "-set_serial", "7"] : ["-signkey", `${name}.key`];
  openssl("x509", "-req", "-in", `${name}.csr`, ...by, "-days", "2", "-extfile", `${name}.ext`, "-out", `${name}.pem`);
}

const newKey = (name: string) => openssl("ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", `${name}.key`);

beforeAll(() => {
  for (const name of ["root", "issuer", "other", "leaf"]) newKey(name);
  certify("root", null, "basicConstraints=critical,CA:TRUE");
  certify("other", null, "basicConstraints=critical,CA:TRUE");
  certify("issuer", "root", "basicConstraints=critical,CA:TRUE");
});

type Wish = { app?: string; category?: number; counter?: number; policy?: Buffer; aaguid?: string; signer?: string };

function attest(signed: string, wish: Wish = {}): Uint8Array {
  // The key's hash is part of what gets signed, so read the key from a first certificate.
  certify("leaf", "issuer", "basicConstraints=CA:FALSE");
  const { x, y } = load("leaf.pem").publicKey.export({ format: "jwk" });
  const point = [Buffer.from(x!, "base64url"), Buffer.from(y!, "base64url")] as const;
  const head = Buffer.alloc(23);
  head.writeUInt8(0xc0, 0);
  head.writeUInt32BE(wish.counter ?? 0, 1);
  head.write(wish.aaguid ?? "appattest", 5);
  head.writeUInt16BE(32, 21);
  const authData = Buffer.concat([
    sha256(Buffer.from(wish.app ?? appId)),
    head,
    sha256(Buffer.from([4]), ...point),
    encode(new Map<number, unknown>([[1, 2], [3, -7], [-1, 1], [-2, point[0]], [-3, point[1]]])),
    encode({ apple_validation_category_01: wish.category ?? 6, apple_bundle_version_01: "0.2.0" }),
  ]);
  const nonce = sha256(authData, sha256(Buffer.from(signed)));
  const policy = wish.policy ?? macPolicy;
  const wrap = (body: Buffer) => `DER:30${hexLength(body.length + 4)}a1${hexLength(body.length + 2)}04${hexLength(body.length)}${body.toString("hex")}`;
  certify("leaf", wish.signer ?? "issuer", `basicConstraints=CA:FALSE\n1.2.840.113635.100.8.2=${wrap(nonce)}\n1.2.840.113635.100.8.6=${wrap(policy)}`);
  const x5c = [load("leaf.pem").raw, load("issuer.pem").raw];
  return encode({ fmt: "apple-appattest", attStmt: { x5c, receipt: Buffer.alloc(1) }, authData });
}

const hexLength = (n: number) => n.toString(16).padStart(2, "0");
const check = (attestation: Uint8Array, signed = "report", now = new Date()) => () =>
  verify(attestation, Buffer.from(signed), appId, now, load("root.pem"));

// ---- Only Tilux gets through

test("accepts what Tilux signed on a Mac with its protections on", () => {
  expect(check(attest("report"))()).toMatchObject({ version: "0.2.0", id: expect.stringMatching(/^[0-9a-f]{64}$/) });
});

test("refuses everything else", () => {
  const good = attest("report");
  expect(check(good, "another report")).toThrow("something else");
  expect(check(good, "report", new Date(Date.now() + 9e8))).toThrow("out of date");
  expect(() => verify(good, Buffer.from("report"), appId)).toThrow("not Apple's");
  expect(check(attest("report", { signer: "other" }))).toThrow("not Apple's");
  expect(check(attest("report", { app: "TEAM123456.com.example.copy" }))).toThrow("another app");
  expect(check(attest("report", { category: 3 }))).toThrow("another way (3)");
  expect(check(attest("report", { counter: 1 }))).toThrow("used before");
  expect(check(attest("report", { aaguid: "appattestdevelop" }))).toThrow("production");
  expect(check(attest("report", { policy: Buffer.from("off") }))).toThrow("protections");
  expect(check(Buffer.from("nonsense"))).toThrow("unreadable");
  expect(check(encode({ fmt: "none" }))).toThrow("not an App Attest object");
});

// ---- What happens to a report

const report: Report = {
  sent: new Date().toISOString(),
  kind: "crash",
  version: "0.1.0",
  macos: "27.3.1",
  mac: "Mac16,1",
  facts: { signal: "6", reason: "``` @someone" },
  stacks: [{ callStackRootFrames: [{ binaryName: "libsystem", offsetIntoBinaryTextSegment: 16, subFrames: [{ binaryName: "tilux", offsetIntoBinaryTextSegment: 4096 }] }] }],
};
const proof = { id: "ab".repeat(32), version: "0.2.0" };

test("a report can't be sent again later", () => {
  const text = JSON.stringify(report);
  const envelope = { attestation: Buffer.from(attest(text)).toString("base64"), report: text };
  const later = (hours: number) => () => open(envelope, appId, new Date(Date.now() + hours * 3.6e6), load("root.pem"));
  expect(later(0)().report).toEqual(report);
  expect(later(2)).toThrow("too old");
});

test("an issue has the stack and nothing that GitHub would act on", () => {
  const { title, body } = toIssue(report, proof);
  expect(title).toMatch(/^Crash in 0\.1\.0 \([0-9a-f]{8}\)$/);
  expect(body).toContain("libsystem + 0x10\ntilux + 0x1000\n");
  expect(body).toContain("scripts/symbols.sh 0.1.0 0x1000");
  expect(body.match(/```/g)).toHaveLength(2);
});

let github = spyOn(globalThis, "fetch");
afterEach(() => github.mockRestore());

async function filed(...answers: unknown[]): Promise<string[]> {
  github = spyOn(globalThis, "fetch");
  for (const answer of answers) github.mockResolvedValueOnce(Response.json(answer));
  await file(report, proof, "someone/reports", "token");
  return github.mock.calls.map(([url, init]) => `${init?.method} ${String(url).split("/issues")[1]}`);
}

test("the same problem goes into one issue, and the same report only once", async () => {
  const { title } = toIssue(report, proof);
  const read = "GET ?state=all&per_page=100";
  const comments = "GET /7/comments?per_page=100";
  expect(await filed([{ number: 6, title: "Other", body: null }], {})).toEqual([read, "POST "]);
  github.mockRestore();
  expect(await filed([{ number: 7, title, body: "" }], [], {})).toEqual([read, comments, "POST /7/comments"]);
  github.mockRestore();
  expect(await filed([{ number: 7, title, body: "" }], [{ body: proof.id }])).toEqual([read, comments]);
});

test("the address refuses made-up reports, and says so when it is not set up", async () => {
  const send = () => app.request("/reports", { method: "POST", body: JSON.stringify({ attestation: "AA==", report: "{}" }) });
  expect((await send()).status).toBe(503);
  Object.assign(process.env, { REPORTS_APP_ID: appId, REPORTS_REPOSITORY: "someone/reports", REPORTS_TOKEN: "token" });
  const quiet = spyOn(console, "warn").mockImplementation(() => {});
  expect((await send()).status).toBe(403);
  quiet.mockRestore();
  for (const name of ["REPORTS_APP_ID", "REPORTS_REPOSITORY", "REPORTS_TOKEN"]) delete process.env[name];
});
