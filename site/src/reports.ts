// Takes crash and freeze reports from Tilux and saves them in a Postgres database. The view `problems` counts the reports of
// each problem. The app side is `app/native/report.m`.
import { createHash } from "node:crypto";
import { neon } from "@neondatabase/serverless";
import { NotGenuine, type Proof, verify } from "./attest.js";

type Frame = { binaryName?: string; binaryUUID?: string; offsetIntoBinaryTextSegment?: number; subFrames?: Frame[] };

export type Report = {
  sent: string;
  kind: "crash" | "hang";
  /** The version that had the problem, which can be older than the one that reports it. */
  version: string;
  macos: string;
  mac: string;
  /** What macOS says about it, as names and short values. */
  facts: Record<string, string>;
  stacks: { callStackRootFrames?: Frame[] }[];
};

const oneHour = 60 * 60 * 1000;

/** Opens the envelope: a proof, and the report as the exact text that it is about. */
export function open(envelope: unknown, appId: string, now = new Date(), root?: Parameters<typeof verify>[4]): { report: Report; proof: Proof } {
  const { attestation, report: text } = (envelope ?? {}) as Record<string, unknown>;
  if (typeof attestation !== "string" || typeof text !== "string") throw new NotGenuine("incomplete");
  const proof = verify(Buffer.from(attestation, "base64"), Buffer.from(text), appId, now, root);
  // Tilux wrote the report, so its shape is as expected. The time keeps an old one from being sent again.
  const report = JSON.parse(text) as Report;
  if (!(Math.abs(now.getTime() - Date.parse(report.sent)) < oneHour)) throw new NotGenuine("too old, or the clock is wrong");
  return { report, proof };
}

function frames(report: Report): Frame[] {
  const out: Frame[] = [];
  const walk = (list: Frame[] = []) => {
    for (const frame of list) {
      if (out.length >= 100) return;
      out.push(frame);
      walk(frame.subFrames);
    }
  };
  for (const stack of report.stacks) walk(stack.callStackRootFrames);
  return out;
}

const hex = (n = 0) => `0x${n.toString(16)}`;

export type Statement = [text: string, values?: unknown[]];

const setup: Statement[] = [
  [`create table if not exists reports (
    id text primary key,
    received timestamptz not null default now(),
    problem text not null,
    kind text not null,
    version text not null,
    macos text not null,
    mac text not null,
    facts jsonb not null,
    stack text not null
  )`],
  // Reports that ended in the same places of the same version are one problem.
  [`create or replace view problems as
    select problem, kind, version, count(*)::int as reports, min(received) as first, max(received) as last,
      array_agg(distinct macos) as macos, array_agg(distinct mac) as macs, (array_agg(stack order by received desc))[1] as stack
    from reports group by problem, kind, version order by last desc`],
];

/** What to run, in one transaction. The first report makes the table. */
export function toStatements(report: Report, proof: Proof): Statement[] {
  const all = frames(report);
  const place = (frame: Frame) => `${frame.binaryName ?? "?"} + ${hex(frame.offsetIntoBinaryTextSegment)}`;
  const own = all.filter((frame) => frame.binaryName === "tilux").map(place);
  const problem = createHash("sha256").update(JSON.stringify([report.kind, report.version, own.slice(0, 8)])).digest("hex").slice(0, 8);
  const row = [proof.id, problem, report.kind, report.version, report.macos, report.mac, JSON.stringify(report.facts), all.map(place).join("\n")];
  return [
    ...setup,
    // An answer that got lost makes the app send the same report again.
    [
      `insert into reports (id, problem, kind, version, macos, mac, facts, stack)
        values ($1, $2, $3, $4, $5, $6, $7::jsonb, $8) on conflict (id) do nothing`,
      row,
    ],
  ];
}

export async function save(report: Report, proof: Proof, database: string): Promise<void> {
  const sql = neon(database);
  await sql.transaction(toStatements(report, proof).map(([text, values]) => sql.query(text, values)));
}
