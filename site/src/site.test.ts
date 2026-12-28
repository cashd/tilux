import { afterEach, expect, spyOn, test } from "bun:test";
import app from "./index.js";
import { toReleases } from "./releases.js";

const release = (version: string, extra = {}) => ({
  tag_name: `v${version}`,
  draft: false,
  prerelease: false,
  published_at: "2027-01-02T03:04:05Z",
  body: "## What's Changed\n* Add <b>things</b> by @cashd in https://github.com/cashd/tilux/pull/1\n\n**Full Changelog**: https://github.com/x",
  assets: [
    { id: 8, name: `Tilux-${version}.zip.sha256`, size: 90 },
    { id: 7, name: `Tilux-${version}.zip`, size: 2_000_000, digest: `sha256:${"a".repeat(64)}` },
  ],
  ...extra,
});

let github = spyOn(globalThis, "fetch");
afterEach(() => github.mockRestore());

function answer(...responses: Response[]) {
  github = spyOn(globalThis, "fetch");
  for (const response of responses) github.mockResolvedValueOnce(response);
}

test("lists finished releases, newest version first", () => {
  const releases = toReleases([
    release("0.9.0"),
    release("0.10.0"),
    release("0.11.0", { draft: true }),
    release("0.12.0", { prerelease: true }),
    release("0.13.0", { assets: [] }),
  ]);
  expect(releases.map((r) => r.version)).toEqual(["0.10.0", "0.9.0"]);
  expect(releases[0]).toMatchObject({ assetId: 7, date: "2027-01-02", notes: ["Add <b>things</b>"], sha256: "a".repeat(64) });
});

test("the page offers the newest version and escapes its notes", async () => {
  answer(Response.json([release("0.1.0"), release("0.2.0")]));
  const response = await app.request("/");
  const html = await response.text();
  expect(html).toContain("Download Tilux 0.2.0");
  expect(html).toContain("&lt;b&gt;things");
  expect(html).not.toContain("@cashd");
  expect(response.headers.get("vercel-cdn-cache-control")).toContain("max-age=300");
});

test("the page still works, uncached, when GitHub does not", async () => {
  answer(new Response("", { status: 500 }));
  const response = await app.request("/");
  expect(response.status).toBe(200);
  expect(await response.text()).toContain("loaded right now");
  expect(response.headers.get("vercel-cdn-cache-control")).toBeNull();
});

test("a download goes to the address GitHub signs", async () => {
  const signed = "https://release-assets.githubusercontent.com/file?sig=1";
  const redirect = () => new Response(null, { status: 302, headers: { location: signed } });
  for (const [path, version] of [["/download", "0.2.0"], ["/download/0.1.0", "0.1.0"]] as const) {
    const assets = (v: string, id: number) => ({ assets: [{ id, name: `Tilux-${v}.zip`, size: 1 }] });
    answer(Response.json([release("0.1.0", assets("0.1.0", 1)), release("0.2.0", assets("0.2.0", 2))]), redirect());
    const response = await app.request(path);
    expect(response.status).toBe(302);
    expect(response.headers.get("location")).toBe(signed);
    expect(String(github.mock.calls[1]?.[0])).toEndWith(`/assets/${version === "0.1.0" ? 1 : 2}`);
    github.mockRestore();
  }
});

test("an unknown version is not found", async () => {
  answer(Response.json([release("0.1.0")]));
  expect((await app.request("/download/9.9.9")).status).toBe(404);
});
