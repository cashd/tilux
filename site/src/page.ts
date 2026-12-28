import { html } from "hono/html";
import type { Release } from "./releases.js";
import { conditions, type Stat, stats } from "./stats.js";

// `html` escapes every value it is given.
type Html = ReturnType<typeof html>;

const description =
  "Tilux is a tiling window manager for macOS. Your windows arrange themselves, and every workspace is one key away.";

function layout(title: string, main: Html): Html {
  return html`<!doctype html>
<html lang="en">
  <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>${title}</title>
    <meta name="description" content="${description}">
    <meta property="og:title" content="${title}">
    <meta property="og:description" content="${description}">
    <meta name="theme-color" content="#eef1f4" media="(prefers-color-scheme: light)">
    <meta name="theme-color" content="#11161b" media="(prefers-color-scheme: dark)">
    <link rel="icon" href="/icon.svg" type="image/svg+xml">
    <link rel="preload" href="/rubik.woff2" as="font" type="font/woff2" crossorigin>
    <link rel="stylesheet" href="/style.css">
    <script src="/demo.js" defer></script>
  </head>
  <body>
    <header>
      <a class="brand" href="/"><img src="/icon.svg" alt="" width="32" height="32">Tilux</a>
      <a href="/#versions">Versions</a>
    </header>
    <main>${main}</main>
    <footer>
      <p>
        Free, under the MIT license. Written in <a href="https://github.com/anomalyco/blood">Blood</a>. Thanks to
        <a href="https://github.com/nikitabobko/AeroSpace">AeroSpace</a> for the config format and the workspace model.
      </p>
    </footer>
  </body>
</html>`;
}

/** `releases` is null when GitHub could not be reached. */
export function home(releases: Release[] | null): Html {
  return layout(
    "Tilux, a tiling window manager for macOS",
    html`
      <section class="intro">
        <h1>Your next workspace is already there.</h1>
        <div>
          <p>
            Tilux is a tiling window manager for macOS. Your windows arrange themselves, and every workspace is one key
            away.
          </p>
          ${download(releases)}
        </div>
      </section>
      ${desktop()} ${stats.length > 0 ? measurements() : ""} ${versions(releases)}
    `,
  );
}

export function notFound(): Html {
  return layout(
    "Page not found, Tilux",
    html`
      <section class="intro">
        <h1>Nothing on this workspace.</h1>
        <div>
          <p>This page or version does not exist.</p>
          <a class="button" href="/">Go to Tilux</a>
        </div>
      </section>
    `,
  );
}

function download(releases: Release[] | null): Html {
  const latest = releases?.[0];
  const needs = "Needs an Apple silicon Mac with macOS 26 or later.";
  if (!latest) return html`<p class="small">${releases ? "The first version is not out yet. " : ""}${needs}</p>`;
  return html`
    <a class="button" href="/download/${latest.version}">Download Tilux ${latest.version}</a>
    <p class="small">${megabytes(latest.size)}. ${needs}</p>
  `;
}

// The demo works without JavaScript: radio buttons pick the workspace and the window with the focus.
// demo.js adds the number keys.
function desktop(): Html {
  return html`
    <section class="desktop" aria-label="Try it">
      <fieldset class="menubar">
        <legend>Workspace</legend>
        ${[1, 2, 3].map(
          (n) => html`
            <label>
              <input type="radio" name="workspace" value="${n}" aria-label="Workspace ${n}" ${n === 1 ? "checked" : ""}>
              ${n}
            </label>
          `,
        )}
      </fieldset>
      <div class="workspace tall-left">
        ${pane(1, "Windows tile themselves", "Open an app and it takes its place next to the others. Close it and they fill the gap. Nothing overlaps and nothing needs dragging.", true)}
        ${pane(1, "One has the focus", "Click a window to focus it, or use the keyboard.")}
        ${pane(1, html`Now <span class="with-keys">press</span><span class="with-touch">tap</span> 2`, "On your Mac it is Option and 2.")}
      </div>
      <div class="workspace columns">
        ${pane(2, "This one was waiting", "A hidden window already has the size it will need. A switch only moves windows and never resizes them, so apps don't have to lay out their content again.", true)}
        ${pane(2, "Apps remember their place", "Restart Tilux and every window returns to its workspace. Restart your Mac and each app opens on the one where you last used it.")}
      </div>
      <div class="workspace tall-right">
        ${pane(3, "Bring your AeroSpace config", "Tilux reads the file you have and never writes to it. New here? A short guided setup gives you a first set of shortcuts.")}
        ${pane(3, "Nothing goes online", "Tilux has no code that uses the network. It receives only your shortcuts, not your other typing.")}
        ${pane(3, "A plain text file", html`<pre>${config}</pre>`, true)}
      </div>
    </section>
  `;
}

const config = `[border]
enabled = true
style = 'glass'

[mode.main.binding]
alt-h = 'focus left'
alt-l = 'focus right'
alt-1 = 'workspace 1'
alt-2 = 'workspace 2'
alt-f = 'fullscreen'`;

function pane(workspace: number, title: string | Html, text: string | Html, focused = false): Html {
  return html`
    <label class="window">
      <input type="radio" name="focus-${workspace}" ${focused ? "checked" : ""}>
      <h2>${title}</h2>
      <div>${text}</div>
    </label>
  `;
}

function measurements(): Html {
  return html`
    <section class="stats">
      <h2>Small enough to forget</h2>
      <dl>
        ${stats.map(
          (stat) => html`
            <div>
              <dt>${stat.label}</dt>
              <dd>
                ${bar("Tilux", stat, stat.tilux)}
                ${stat.aerospace === undefined ? "" : bar("AeroSpace", stat, stat.aerospace)}
              </dd>
            </div>
          `,
        )}
      </dl>
      <p class="small">${conditions}</p>
    </section>
  `;
}

function bar(name: string, stat: Stat, value: number): Html {
  return html`
    <p class="bar">
      <span>${name}</span>
      ${
        stat.aerospace === undefined
          ? html`<span></span>`
          : html`<meter min="0" max="${Math.max(stat.tilux, stat.aerospace)}" value="${value}" aria-hidden="true"></meter>`
      }
      <b>${value} ${stat.unit}</b>
    </p>
  `;
}

function versions(releases: Release[] | null): Html {
  return html`
    <section class="versions" id="versions">
      <h2>Versions</h2>
      ${releases === null ? html`<p>The list of versions can't be loaded right now. Try again in a minute.</p>` : ""}
      ${releases?.length === 0 ? html`<p>The first version is not out yet. Every version will be listed here.</p>` : ""}
      ${releases?.length ? html`<ol>${releases.map(version)}</ol>` : ""}
    </section>
  `;
}

function version(release: Release): Html {
  return html`
    <li>
      <h3>${release.version}</h3>
      <div>
        <time datetime="${release.date}">${longDate(release.date)}</time>
        ${release.notes.length ? html`<ul>${release.notes.map((note) => html`<li>${note}</li>`)}</ul>` : ""}
        ${release.sha256 ? html`<details><summary>Checksum (SHA-256)</summary><code>${release.sha256}</code></details>` : ""}
      </div>
      <a href="/download/${release.version}" aria-label="Download Tilux ${release.version}">Download</a>
    </li>
  `;
}

function megabytes(bytes: number): string {
  return `${(bytes / 1e6).toFixed(1)} MB`;
}

function longDate(date: string): string {
  return new Date(date).toLocaleDateString("en", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" });
}
