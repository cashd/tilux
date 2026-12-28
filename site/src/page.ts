import { html } from "hono/html";
import { allReleases, type Release } from "./releases.js";
import { conditions, type Stat, stats } from "./stats.js";

// `html` escapes every value it is given.
type Html = ReturnType<typeof html>;

const description =
  "Tilux is a tiling window manager for macOS. Your windows arrange themselves, and every workspace is one key away.";

// From GitHub's Octicons, MIT license.
const githubMark =
  "M10.226 17.284c-2.965-.36-5.054-2.493-5.054-5.256 0-1.123.404-2.336 1.078-3.144-.292-.741-.247-2.314.09-2.965.898-.112 2.111.36 2.83 1.01.853-.269 1.752-.404 2.853-.404 1.1 0 1.999.135 2.807.382.696-.629 1.932-1.1 2.83-.988.315.606.36 2.179.067 2.942.72.854 1.101 2 1.101 3.167 0 2.763-2.089 4.852-5.098 5.234.763.494 1.28 1.572 1.28 2.807v2.336c0 .674.561 1.056 1.235.786 4.066-1.55 7.255-5.615 7.255-10.646C23.5 6.188 18.334 1 11.978 1 5.62 1 .5 6.188.5 12.545c0 4.986 3.167 9.12 7.435 10.669.606.225 1.19-.18 1.19-.786V20.63a2.9 2.9 0 0 1-1.078.224c-1.483 0-2.359-.808-2.987-2.313-.247-.607-.517-.966-1.034-1.033-.27-.023-.359-.135-.359-.27 0-.27.45-.471.898-.471.652 0 1.213.404 1.797 1.235.45.651.921.943 1.483.943.561 0 .92-.202 1.437-.719.382-.381.674-.718.944-.943";

const source = "https://github.com/cashd/tilux";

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
      <nav>
        <a href="/#versions">Versions</a>
        <a class="logo" href="${source}" aria-label="Tilux on GitHub" title="GitHub">
          <svg viewBox="0 0 24 24" width="24" height="24" aria-hidden="true"><path d="${githubMark}"></path></svg>
        </a>
      </nav>
    </header>
    <main>${main}</main>
    <footer>
      <p class="credit">
        <span>Created by <a href="https://www.cashd.dev">Cash DeLeon</a></span>
        <a href="${source}">Tilux on GitHub</a>
      </p>
      <p>
        Free, under the MIT license. Written in <a href="https://github.com/anomalyco/blood">Blood</a>. Thanks to
        <a href="https://github.com/nikitabobko/AeroSpace">AeroSpace</a> for the workspace model.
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
        <p>
          Tilux is a tiling window manager for macOS. Your windows arrange themselves, and every workspace is one key
          away.
        </p>
        ${download(releases)}
      </section>
      ${desktop()} ${measurements()} ${versions(releases)}
    `,
  );
}

export function notFound(): Html {
  return layout(
    "Page not found, Tilux",
    html`
      <section class="intro">
        <h1>Nothing on this workspace.</h1>
        <p>This page or version does not exist.</p>
        <a class="button" href="/">Go to Tilux</a>
      </section>
    `,
  );
}

function download(releases: Release[] | null): Html {
  const latest = releases?.[0];
  const needs = "For Apple silicon Macs with macOS 26 or later";
  if (latest) {
    return html`
      <div class="download">
        <a class="button" href="/download/${latest.version}">Download for Mac</a>
        <p class="small">Version ${latest.version}, ${megabytes(latest.size)}. ${needs}.</p>
      </div>
    `;
  }
  if (releases) {
    return html`
      <div class="download">
        <p class="button soon">Download coming soon</p>
        <p class="small">${needs}. Can't wait? <a href="${source}#start">Build it from source</a>.</p>
      </div>
    `;
  }
  // The list could not be loaded, but /download may still know the way.
  return html`
    <div class="download">
      <a class="button" href="/download">Download for Mac</a>
      <p class="small">${needs}.</p>
    </div>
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
        ${pane(3, "Coming from AeroSpace?", "The first start moves your settings over and leaves your old file as it is. New here? A short guided setup gives you a first set of shortcuts.")}
        ${pane(3, "Nothing goes online", "Tilux has no code that uses the network. It receives only your shortcuts, not your other typing.")}
        ${pane(3, "A plain text file", html`<pre>${config}</pre>`, true)}
      </div>
    </section>
  `;
}

const config = `[gaps]
windows = 8
edges = 8

[keys]
alt-h = "focus left"
alt-l = "focus right"
alt-1 = "workspace 1"
alt-2 = "workspace 2"
alt-shift-2 = "send 2"`;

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
              <dd>${"value" in stat ? html`<b class="figure">${stat.value}</b>` : comparison(stat)}</dd>
            </div>
          `,
        )}
      </dl>
      <p class="small">${conditions}</p>
    </section>
  `;
}

function comparison(stat: Extract<Stat, { unit: string }>): Html {
  const max = Math.max(stat.tilux, stat.aerospace);
  const bar = (name: string, value: number) => html`
    <p class="bar">
      <span>${name}</span>
      <svg aria-hidden="true"><rect width="${(100 * value) / max}%" height="100%" rx="7"></rect></svg>
      <b>${value} ${stat.unit}</b>
    </p>
  `;
  return html`${bar("Tilux", stat.tilux)} ${bar("AeroSpace", stat.aerospace)}`;
}

function versions(releases: Release[] | null): Html {
  return html`
    <section class="versions" id="versions">
      <h2>Versions</h2>
      ${releases === null ? html`<p>The list can't be loaded right now. Every version is also <a href="${allReleases}">on GitHub</a>.</p>` : ""}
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
