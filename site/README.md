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

- `/download` gives the newest version, `/download/0.1.0` a certain one. Both lead to a short-lived address at GitHub, so
  the files don't pass through Vercel.
- While the repository is private, the site needs `GITHUB_TOKEN` in Vercel: a fine-grained token for this repository only,
  with read access to Contents. Once it is public, remove the token.

## Numbers

`src/stats.ts` holds the measurements on the page. The section is hidden while the list is empty. Add only what was
measured, and say how in `conditions`.
