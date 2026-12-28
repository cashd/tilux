import { Hono } from "hono";
import { secureHeaders } from "hono/secure-headers";
import { home, notFound } from "./page.js";
import { allReleases, downloadUrl, listReleases, type Release } from "./releases.js";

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

app.get("/download", async (c) => {
  try {
    const latest = (await listReleases())[0];
    c.header("Vercel-CDN-Cache-Control", "max-age=300, stale-while-revalidate=86400");
    return c.redirect(latest ? downloadUrl(latest.version) : allReleases);
  } catch (error) {
    console.error(error);
    return c.redirect(allReleases);
  }
});

app.get("/download/:version{[0-9]+\\.[0-9]+\\.[0-9]+}", (c) => c.redirect(downloadUrl(c.req.param("version"))));

app.notFound((c) => c.html(notFound(), 404));

export default app;
