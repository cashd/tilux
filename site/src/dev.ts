// Local preview: bun run dev. Without GITHUB_TOKEN it shows made-up versions.
import { file } from "bun";
import app from "./index.js";
import { home } from "./page.js";
import { toReleases } from "./releases.js";

const samples = toReleases(
  ["0.2.0", "0.1.1", "0.1.0"].map((version, i) => ({
    tag_name: `v${version}`,
    draft: false,
    prerelease: false,
    published_at: `2027-0${3 - i}-14T12:00:00Z`,
    body: "* Sample note about a change by @someone in https://example.com/1\n* Another sample note",
    assets: [{ id: i, name: `Tilux-${version}.zip`, size: 1_234_567, digest: `sha256:${"0".repeat(64)}` }],
  })),
);

export default {
  port: 3000,
  async fetch(request: Request) {
    const url = new URL(request.url);
    const asset = file(`public${url.pathname}`);
    if (url.pathname !== "/" && (await asset.exists())) return new Response(asset);
    if (url.pathname === "/" && !process.env.GITHUB_TOKEN) {
      const releases = url.searchParams.has("empty") ? [] : samples;
      return new Response(String(home(releases)), { headers: { "content-type": "text/html" } });
    }
    return app.fetch(request);
  },
};
