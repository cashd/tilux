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
    { name: `Tilux-${version}.zip.sha256`, size: 90 },
    { name: `Tilux-${version}.zip`, size: 2_000_000, digest: `sha256:${"a".repeat(64)}` },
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
  expect(releases[0]).toMatchObject({ date: "2027-01-02", notes: ["Add <b>things</b>"], sha256: "a".repeat(64) });
});

test("the page offers the newest version and escapes its notes", async () => {
  answer(Response.json([release("0.1.0"), release("0.2.0")]));
  const response = await app.request("/");
  const html = await response.text();
  expect(html).toContain('href="/download/0.2.0">Download for Mac');
  expect(html).toContain("&lt;b&gt;things");
  expect(html).not.toContain("@cashd");
  expect(response.headers.get("vercel-cdn-cache-control")).toContain("max-age=300");
});

test("the page still works, uncached, when GitHub does not", async () => {
  answer(new Response("", { status: 500 }));
  const response = await app.request("/");
  expect(response.status).toBe(200);
  expect(await response.text()).toContain("https://github.com/cashd/tilux/releases");
  expect(response.headers.get("vercel-cdn-cache-control")).toBeNull();
});

const file = (version: string) => `https://github.com/cashd/tilux/releases/download/v${version}/Tilux-${version}.zip`;

test("/download leads to the newest version", async () => {
  answer(Response.json([release("0.1.0"), release("0.2.0")]));
  const response = await app.request("/download");
  expect(response.status).toBe(302);
  expect(response.headers.get("location")).toBe(file("0.2.0"));
});

test("/download leads to GitHub when there is no version or no answer", async () => {
  for (const response of [Response.json([]), new Response("", { status: 403 })]) {
    answer(response);
    expect((await app.request("/download")).headers.get("location")).toBe("https://github.com/cashd/tilux/releases");
    github.mockRestore();
  }
});

test("a certain version needs no request, and anything else is not found", async () => {
  expect((await app.request("/download/0.1.0")).headers.get("location")).toBe(file("0.1.0"));
  expect((await app.request("/download/latest")).status).toBe(404);
});
