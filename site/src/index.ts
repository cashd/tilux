import { Hono } from "hono";
import { bodyLimit } from "hono/body-limit";
import { secureHeaders } from "hono/secure-headers";
import { NotGenuine } from "./attest.js";
import { home, notFound } from "./page.js";
import { allReleases, downloadUrl, listReleases, type Release } from "./releases.js";
import { file, open } from "./reports.js";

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

app.post("/reports", bodyLimit({ maxSize: 512 * 1024 }), async (c) => {
  const { REPORTS_APP_ID, REPORTS_REPOSITORY, REPORTS_TOKEN } = process.env;
  if (!REPORTS_APP_ID || !REPORTS_REPOSITORY || !REPORTS_TOKEN) return c.text("Reports are not set up", 503);
  try {
    const { report, proof } = open(await c.req.json(), REPORTS_APP_ID);
    await file(report, proof, REPORTS_REPOSITORY, REPORTS_TOKEN);
    return c.body(null, 204);
  } catch (error) {
    if (error instanceof NotGenuine || error instanceof SyntaxError) {
      console.warn(`Refused a report: ${error.message}`);
      return c.text("Refused", 403);
    }
    console.error(error);
    return c.text("Try again later", 502);
  }
});

app.notFound((c) => c.html(notFound(), 404));

export default app;
