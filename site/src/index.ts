import { Hono } from "hono";
import { secureHeaders } from "hono/secure-headers";
import { home, notFound } from "./page.js";
import { downloadUrl, listReleases, type Release } from "./releases.js";

const app = new Hono();

app.use(
  secureHeaders({
    contentSecurityPolicy: {
      defaultSrc: ["'self'"],
      objectSrc: ["'none'"],
      baseUri: ["'none'"],
      formAction: ["'none'"],
      frameAncestors: ["'none'"],
    },
  }),
);

app.get("/", async (c) => {
  let releases: Release[] | null = null;
  try {
    releases = await listReleases();
    // Vercel's CDN answers almost every visit. A new version shows up within five minutes.
    c.header("Vercel-CDN-Cache-Control", "max-age=300, stale-while-revalidate=86400");
  } catch (error) {
    console.error(error);
  }
  return c.html(home(releases));
});

app.get("/download/:version?", async (c) => {
  const wanted = c.req.param("version");
  const releases = await listReleases();
  const release = wanted ? releases.find((r) => r.version === wanted) : releases[0];
  if (!release) return c.html(notFound(), 404);
  const url = await downloadUrl(release);
  // GitHub's address works for a few minutes, so sharing it for one is safe and keeps us far below its rate limit.
  c.header("Vercel-CDN-Cache-Control", "max-age=60");
  c.header("Cache-Control", "no-store");
  return c.redirect(url, 302);
});

app.notFound((c) => c.html(notFound(), 404));

app.onError((error, c) => {
  console.error(error);
  return c.text("The download could not be started. Please try again in a minute.", 502);
});

export default app;
