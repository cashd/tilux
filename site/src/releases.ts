// Versions come straight from the GitHub Releases of the app, so publishing one there is all it takes to list it here.

export type Release = {
  version: string;
  date: string;
  notes: string[];
  size: number;
  sha256: string | null;
};

type GitHubRelease = {
  tag_name: string;
  draft: boolean;
  prerelease: boolean;
  published_at: string | null;
  body: string | null;
  assets: { name: string; size: number; digest?: string | null }[];
};

const repository = "cashd/tilux";
const pageSize = 100;

export const allReleases = `https://github.com/${repository}/releases`;

export function downloadUrl(version: string): string {
  return `${allReleases}/download/v${version}/Tilux-${version}.zip`;
}

export async function listReleases(): Promise<Release[]> {
  const found: GitHubRelease[] = [];
  for (let page = 1; ; page++) {
    const response = await fetch(`https://api.github.com/repos/${repository}/releases?per_page=${pageSize}&page=${page}`, {
      headers: {
        accept: "application/vnd.github+json",
        "user-agent": "tilux-site",
        // Optional. GitHub allows few requests without one.
        ...(process.env.GITHUB_TOKEN && { authorization: `Bearer ${process.env.GITHUB_TOKEN}` }),
      },
      signal: AbortSignal.timeout(8000),
    });
    if (!response.ok) throw new Error(`GitHub answered ${response.status} for the list of releases`);
    const batch = (await response.json()) as GitHubRelease[];
    found.push(...batch);
    if (batch.length < pageSize) return toReleases(found);
  }
}

export function toReleases(found: GitHubRelease[]): Release[] {
  const releases: Release[] = [];
  for (const release of found) {
    const version = /^v(\d+\.\d+\.\d+)$/.exec(release.tag_name)?.[1];
    const zip = release.assets.find((asset) => asset.name === `Tilux-${version}.zip`);
    if (!version || !zip || !release.published_at || release.draft || release.prerelease) continue;
    releases.push({
      version,
      date: release.published_at.slice(0, 10),
      notes: toNotes(release.body ?? ""),
      size: zip.size,
      sha256: /^sha256:([0-9a-f]{64})$/.exec(zip.digest ?? "")?.[1] ?? null,
    });
  }
  return releases.sort((a, b) => compareVersions(b.version, a.version));
}

function compareVersions(a: string, b: string): number {
  return a.localeCompare(b, "en", { numeric: true });
}

/** The list items of GitHub's generated notes, without the authors and links to pull requests. */
function toNotes(body: string): string[] {
  return body
    .split(/\r?\n/)
    .flatMap((line) => /^[*-] (.+)$/.exec(line.trim())?.[1] ?? [])
    .filter((note) => !/ made their first contribution in /.test(note))
    .map((note) => note.replace(/ by @\S+ in https:\/\/\S+$/, ""));
}
