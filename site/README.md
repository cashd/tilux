# Tilux site

The page where people get Tilux. A small [Hono](https://hono.dev) app in TypeScript 7 on Vercel. The demo works without JavaScript.

```sh
bun install
bun run dev      # http://localhost:3000, with made-up versions (add ?empty for none)
bun run check    # types and tests
```

## Versions

The list comes from this repository's GitHub Releases. Publish a release with `Tilux-x.y.z.zip` attached, as the release
workflow does, and it shows up within five minutes. Drafts and prereleases stay hidden.

- `/download` leads to the newest version and `/download/0.1.0` to a certain one. The files come from GitHub.
- GitHub allows 60 requests an hour from one address without a token. The page is cached for five minutes, but Vercel's
  addresses are shared. If the list fails to load often, set `GITHUB_TOKEN` in Vercel to a token without any permissions.

## Crash reports

Tilux posts them to `/reports`. `src/attest.ts` checks Apple's proof that a real Tilux wrote the report, and `src/reports.ts` saves it
in a Postgres database, for example the free one from Neon in Vercel's Marketplace. The first report makes the table `reports` and the view
`problems`, which counts the reports of each problem. Without these two in Vercel, `/reports` answers 503:

- `DATABASE_URL`: comes with the database once it is connected to the project.
- `REPORTS_APP_ID`: Apple's team ID, a dot and `dev.cashd.tilux`.

To name the functions in a report, give the numbers after `tilux +` to `scripts/symbols.sh`.

## Demo

`src/demo.ts` and `public/demo.css` draw a macOS 27 desktop, where one px is one point on a Mac. The Tilux menu bar item and
panel copy `app/native/panel.m`, so change them together. `public/mac/license.txt` says where the app logos come from.

## Numbers

`src/stats.ts` holds the measurements on the page. Add only what was measured, say how in
`conditions`, and measure again for each release.
