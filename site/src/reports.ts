// Takes crash and freeze reports from Tilux and files them as issues in a private GitHub repository. Reports of the
// same problem go into one issue. The app side is `app/native/report.m`.
import { createHash } from "node:crypto";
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
const plain = (text: unknown) => String(text).replace(/[^\x20-\x7e]|`/g, " ").slice(0, 500);

export function toIssue(report: Report, proof: Proof): { title: string; body: string } {
  const all = frames(report);
  const own = all.filter((frame) => frame.binaryName === "tilux").map((frame) => hex(frame.offsetIntoBinaryTextSegment));
  const same = createHash("sha256").update(JSON.stringify([report.kind, report.version, own.slice(0, 8)])).digest("hex").slice(0, 8);
  const lines = [
    `Tilux ${report.version} on macOS ${report.macos}, ${report.mac}`,
    ...Object.entries(report.facts).map(([name, value]) => `${name}: ${value}`),
    "",
    ...all.map((frame) => `${frame.binaryName ?? "?"} + ${hex(frame.offsetIntoBinaryTextSegment)}`),
  ];
  const names = own.length ? `\nFunction names: \`scripts/symbols.sh ${plain(report.version)} ${own.join(" ")}\`\n` : "";
  return {
    title: `${report.kind === "hang" ? "Freeze" : "Crash"} in ${plain(report.version)} (${same})`,
    body: `\`\`\`\n${lines.map(plain).join("\n")}\n\`\`\`\n${names}\nSent by Tilux ${plain(proof.version)}, proof ${proof.id}\n`,
  };
}

export async function file(report: Report, proof: Proof, repository: string, token: string): Promise<void> {
  const github = async (path: string, body?: object) => {
    const response = await fetch(`https://api.github.com/repos/${repository}/issues${path}`, {
      method: body ? "POST" : "GET",
      headers: { accept: "application/vnd.github+json", "user-agent": "tilux-site", authorization: `Bearer ${token}` },
      ...(body && { body: JSON.stringify(body) }),
      signal: AbortSignal.timeout(8000),
    });
    if (!response.ok) throw new Error(`GitHub answered ${response.status} for a report`);
    return response.json();
  };
  const { title, body } = toIssue(report, proof);
  const recent = (await github("?state=all&per_page=100")) as { number: number; title: string; body: string | null }[];
  const known = recent.find((issue) => issue.title === title);
  if (!known) {
    await github("", { title, body });
    return;
  }
  // An answer that got lost makes the app send the same report again.
  const comments = (await github(`/${known.number}/comments?per_page=100`)) as { body: string }[];
  if ([known, ...comments].some((entry) => entry.body?.includes(proof.id))) return;
  // Enough to see that it happens a lot.
  if (comments.length < 50) await github(`/${known.number}/comments`, { body });
}
