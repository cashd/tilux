import { html, raw } from "hono/html";

// A mocked macOS 27 desktop with Tilux on it. Radio buttons hold the workspace and the window with the focus,
// so it works without JavaScript. public/demo.js adds the number keys, the Dock and the app names in the menu bar.
// One px in public/demo.css is one point on a Mac.

type Html = ReturnType<typeof html>;
type App = keyof typeof apps;

/** The menus between the app's name and Window and Help. */
const apps = {
  Code: "File Edit Selection View Go Run Terminal",
  Safari: "File Edit View History Bookmarks",
  Terminal: "Shell Edit View",
  Messages: "File Edit View Conversations",
  Calendar: "File Edit View",
  Finder: "File Edit View Go",
  Notes: "File Edit Format View",
};

const workspaces: { hint: string; apps: App[] }[] = [
  { hint: "Code", apps: ["Code", "Safari", "Terminal"] },
  { hint: "Plan", apps: ["Messages", "Calendar"] },
  { hint: "Write", apps: ["Notes", "Finder"] },
];

export function demo(): Html {
  return html`
    <section class="demo" aria-label="Demo of switching workspaces">
      ${raw(symbols)}
      <fieldset class="keys">
        <legend>Try it: switch workspaces</legend>
        ${workspaces.map(
          ({ hint }, i) => html`
            <label>
              <input type="radio" name="workspace" id="workspace-${i + 1}" value="${i + 1}" ${i === 0 ? "checked" : ""}>
              <kbd class="option">⌥</kbd><kbd>${i + 1}</kbd><span>${hint}</span>
            </label>
          `,
        )}
      </fieldset>
      <div class="screen">
        <div class="mac">
          ${menuBar()}
          ${workspaces.map(
            ({ apps }, i) => html`
              <div class="workspace w${i + 1}">${apps.map((app, at) => mock(i + 1, app, at === 0))}</div>
            `,
          )}
          ${dock()}
        </div>
      </div>
    </section>
  `;
}

function menuBar(): Html {
  return html`
    <div class="menubar">
      <span class="menus" aria-hidden="true">
        ${icon("apple")}<b data-app>Code</b><span data-menus>${apps.Code}</span><span>Window</span><span>Help</span>
      </span>
      <details class="tilux">
        <summary aria-label="Tilux">${workspaces.map((_, i) => html`<span class="n${i + 1}">${i + 1}</span>`)}</summary>
        <div class="panel">
          ${workspaces.map(
            ({ apps }, i) => html`
              <label class="n${i + 1}" for="workspace-${i + 1}">
                <b>${i + 1}</b>${apps.map((app) => image(app))}
              </label>
            `,
          )}
          <hr>
          <div aria-hidden="true"><span>${icon("gear")}Settings</span><span>Quit</span></div>
        </div>
      </details>
      <span class="status" aria-hidden="true">
        ${icon("battery")}${icon("wifi")}${icon("search")}${icon("control")}
        <span class="clock"><span>Mon Dec 28</span>9:41 AM</span>
      </span>
    </div>
  `;
}

function dock(): Html {
  const others = ["Slack", "Figma", "Linear", "Spotify"];
  const item = (name: string) => html`
    <span data-name="${name === "Code" ? "Visual Studio Code" : name}" data-open="${name in apps ? name : ""}">${image(name)}</span>
  `;
  return html`
    <div class="dock" aria-hidden="true">
      ${["Finder", "Safari", "Messages", "Calendar", "Notes", "Code", "Terminal", ...others].map(item)}
      <hr>
      ${item("Trash")}
    </div>
  `;
}

function mock(workspace: number, app: App, focused: boolean): Html {
  return html`
    <label class="window ${app.toLowerCase()}">
      <input type="radio" name="focus-${workspace}" value="${app}" data-menus="${apps[app]}" aria-label="Focus ${app}" ${focused ? "checked" : ""}>
      <span class="app" aria-hidden="true">${windows[app]}</span>
    </label>
  `;
}

function image(name: string): Html {
  return html`<img src="/mac/${name === "Code" ? "vscode" : name.toLowerCase()}.svg" alt="" draggable="false">`;
}

function icon(name: string): Html {
  return html`<svg class="icon i-${name}"><use href="#${name}"></use></svg>`;
}

/** Toolbar buttons that share one piece of glass. */
function buttons(...names: string[]): Html {
  return html`<span class="glass">${names.map(icon)}</span>`;
}

const lights = html`<span class="lights"><i></i><i></i><i></i></span>`;

const symbols = `<svg class="symbols" aria-hidden="true">
<symbol id="apple" viewBox="0 0 16 18"><path fill="currentColor" stroke="none" d="M13.1 9.5c0-2 1.6-2.9 1.7-3-.9-1.4-2.4-1.5-2.9-1.6-1.2-.1-2.4.7-3 .7s-1.6-.7-2.6-.7C5 4.9 3.7 5.7 3 6.9c-1.4 2.5-.4 6.1 1 8.1.7 1 1.5 2.1 2.5 2 1-.04 1.4-.6 2.6-.6s1.6.6 2.6.6c1.1 0 1.8-1 2.4-2 .8-1.1 1.1-2.2 1.1-2.3 0 0-2.1-.8-2.1-3.2ZM11.1 3.6c.5-.7.9-1.6.8-2.5-.8 0-1.8.5-2.3 1.2-.5.6-1 1.5-.8 2.4.9.1 1.8-.4 2.3-1.1Z"/></symbol>
<symbol id="battery" viewBox="0 0 27 13"><rect x=".6" y=".6" width="23" height="11.8" rx="3.8" stroke-width="1.1" opacity=".45"/><rect x="2.1" y="2.1" width="17" height="8.8" rx="2.5" fill="currentColor" stroke="none"/><path fill="currentColor" stroke="none" opacity=".5" d="M25 4.4c.9.4 1.5 1.2 1.5 2.1S25.9 8.2 25 8.6Z"/></symbol>
<symbol id="wifi" viewBox="0 0 18 13"><path stroke-width="2" stroke-linecap="butt" d="M1.3 4.9a11 11 0 0 1 15.4 0M4 7.8a7.1 7.1 0 0 1 10 0"/><path fill="currentColor" stroke="none" d="M9 12.7 6.2 9.9a4 4 0 0 1 5.6 0Z"/></symbol>
<symbol id="search" viewBox="0 0 16 16"><circle cx="6.7" cy="6.7" r="4.9"/><path d="m10.4 10.4 4 4"/></symbol>
<symbol id="control" viewBox="0 0 16 16"><rect x="1" y="1.7" width="14" height="5.4" rx="2.7" stroke-width="1.3"/><circle cx="3.9" cy="4.4" r="1.5" fill="currentColor" stroke="none"/><rect x=".4" y="8.7" width="15.2" height="6.6" rx="3.3" fill="currentColor" stroke="none"/><circle class="hole" cx="12.2" cy="12" r="1.9" stroke="none"/></symbol>
<symbol id="gear" viewBox="0 0 16 16"><circle cx="8" cy="8" r="5.1" stroke-width="1.3"/><circle cx="8" cy="8" r="2" stroke-width="1.2"/><path stroke-width="1.7" stroke-linecap="butt" d="M8 .8v2M8 13.2v2M.8 8h2M13.2 8h2M2.9 2.9l1.4 1.4M11.7 11.7l1.4 1.4M2.9 13.1l1.4-1.4M11.7 4.3l1.4-1.4"/></symbol>
<symbol id="sidebar" viewBox="0 0 18 16"><rect x="1" y="1.8" width="16" height="12.4" rx="3"/><path d="M6.7 2v12M3.3 5h1.2M3.3 7.5h1.2" /></symbol>
<symbol id="back" viewBox="0 0 16 16"><path stroke-width="1.7" d="M10.3 2.5 4.9 8l5.4 5.5"/></symbol>
<symbol id="forward" viewBox="0 0 16 16"><path stroke-width="1.7" d="M5.7 2.5 11.1 8l-5.4 5.5"/></symbol>
<symbol id="reload" viewBox="0 0 16 16"><path d="M13.3 8.6a5.4 5.4 0 1 1-1.7-4.5l1.2 1.1M13 1.9v3.5H9.5"/></symbol>
<symbol id="site" viewBox="0 0 16 16"><rect x="1.5" y="2" width="13" height="8.5" rx="1.8"/><path d="M1.7 13.7h12.6"/></symbol>
<symbol id="share" viewBox="0 0 16 16"><path d="M8 9.8V.9M5.2 3.5 8 .7l2.8 2.8M5.3 6H4a1.5 1.5 0 0 0-1.5 1.5v6A1.5 1.5 0 0 0 4 15h8a1.5 1.5 0 0 0 1.5-1.5v-6A1.5 1.5 0 0 0 12 6h-1.3"/></symbol>
<symbol id="plus" viewBox="0 0 16 16"><path stroke-width="1.6" d="M8 2v12M2 8h12"/></symbol>
<symbol id="tabs" viewBox="0 0 16 16"><rect x="1.2" y="4.7" width="10.2" height="10.2" rx="2.3"/><path d="M4.7 2.5c.3-.8 1-1.3 1.9-1.3h5.9c1.3 0 2.3 1 2.3 2.3v5.9c0 .9-.5 1.6-1.3 1.9"/></symbol>
<symbol id="compose" viewBox="0 0 16 16"><path d="M7.8 2.5H4.3a2.3 2.3 0 0 0-2.3 2.3v6.9A2.3 2.3 0 0 0 4.3 14h6.9a2.3 2.3 0 0 0 2.3-2.3V8.2M6.3 9.7l.4-2 6.2-6.2c.4-.4 1-.4 1.4 0l.2.2c.4.4.4 1 0 1.4L8.3 9.3Z"/></symbol>
<symbol id="filter" viewBox="0 0 16 16"><path stroke-width="1.6" d="M1.8 4.3h12.4M4 8h8M6.2 11.7h3.6"/></symbol>
<symbol id="video" viewBox="0 0 20 16"><rect x="1" y="3" width="11.8" height="10" rx="2.6"/><path d="m12.8 7 4.8-3v8l-4.8-3"/></symbol>
<symbol id="wave" viewBox="0 0 16 16"><path stroke-width="1.5" d="M2 6.7v2.6M5 4v8M8 1.8v12.4M11 4.5v7M14 6.7v2.6"/></symbol>
<symbol id="calendars" viewBox="0 0 16 16"><rect x="1.3" y="2.2" width="13.4" height="12.2" rx="2.6"/><path d="M1.5 5.9h13M4.3 8.8h1M7.5 8.8h1M10.7 8.8h1M4.3 11.5h1M7.5 11.5h1"/></symbol>
<symbol id="grid" viewBox="0 0 16 16"><rect x="1.7" y="1.7" width="5" height="5" rx="1.3"/><rect x="9.3" y="1.7" width="5" height="5" rx="1.3"/><rect x="1.7" y="9.3" width="5" height="5" rx="1.3"/><rect x="9.3" y="9.3" width="5" height="5" rx="1.3"/></symbol>
<symbol id="more" viewBox="0 0 16 16"><g fill="currentColor" stroke="none"><circle cx="2.8" cy="8" r="1.3"/><circle cx="8" cy="8" r="1.3"/><circle cx="13.2" cy="8" r="1.3"/></g></symbol>
<symbol id="recents" viewBox="0 0 16 16"><circle cx="8" cy="8" r="6.7"/><path d="M8 4v4.3H4.9"/></symbol>
<symbol id="people" viewBox="0 0 22 16"><circle cx="6.3" cy="5" r="2.5"/><circle cx="15.2" cy="4.7" r="2.8"/><path d="M8.5 14.2H1.9c-.6 0-.9-.4-.9-.9 0-2.3 2.4-4 5.3-4 1 0 2 .2 2.8.6M10.4 14.2h9.7c.6 0 .9-.4.9-.9 0-2.5-2.7-4.3-5.8-4.3s-5.7 1.8-5.7 4.3c0 .5.3.9.9.9Z"/></symbol>
<symbol id="apps" viewBox="0 0 16 16"><path stroke-width="1.8" d="M9.3 1.9 3.8 11.6M6.7 1.9l5.7 10M1.3 10.9h8M12 10.9h2.7M2.9 13.3l-.5.9M13.1 13.3l.5.9"/></symbol>
<symbol id="desktop" viewBox="0 0 18 16"><rect x="1" y="2" width="16" height="12" rx="2.4"/><path d="M1.2 4.9h15.6"/><path stroke-width="2" d="M4.9 11.2h8.2"/></symbol>
<symbol id="file" viewBox="0 0 16 16"><path d="M9 1.3H4.9a1.9 1.9 0 0 0-1.9 1.9v9.6a1.9 1.9 0 0 0 1.9 1.9h6.2a1.9 1.9 0 0 0 1.9-1.9V5.4ZM8.8 1.5v3c0 .7.5 1.2 1.2 1.2h2.9"/></symbol>
<symbol id="down" viewBox="0 0 16 16"><circle cx="8" cy="8" r="6.7"/><path d="M8 4.5v7M5.2 8.9 8 11.7l2.8-2.8"/></symbol>
<symbol id="cloud" viewBox="0 0 20 16"><path d="M5.2 13.5a3.9 3.9 0 0 1-.6-7.7A5.5 5.5 0 0 1 15 6.6a3.5 3.5 0 0 1 .1 6.9Z"/></symbol>
<symbol id="disk" viewBox="0 0 16 16"><path d="m1.2 9.3 1.9-5.2c.3-.9 1-1.4 1.9-1.4h6c.9 0 1.6.5 1.9 1.4l1.9 5.2v2.2a1.9 1.9 0 0 1-1.9 1.9H3.1a1.9 1.9 0 0 1-1.9-1.9ZM1.5 9h13M11.5 11.3h.6"/></symbol>
<symbol id="folder" viewBox="0 0 16 16"><path d="M1.3 11.7V4.3c0-1 .7-1.7 1.7-1.7h2.5c.5 0 .9.2 1.2.5l.8.8c.3.3.7.5 1.2.5H13c1 0 1.7.7 1.7 1.7v5.6c0 1-.7 1.7-1.7 1.7H3c-1 0-1.7-.7-1.7-1.7ZM1.5 7h13"/></symbol>
<symbol id="format" viewBox="0 0 20 16"><path stroke-width="1.5" d="m1.3 13 4.2-10.5L9.7 13M2.7 9.6h5.6M17.6 13V6.7"/><circle cx="14.7" cy="9.9" r="2.9" stroke-width="1.5"/></symbol>
<symbol id="checklist" viewBox="0 0 16 16"><circle cx="3.2" cy="4.2" r="1.9"/><circle cx="3.2" cy="11.8" r="1.9"/><path d="M8 4.2h6.5M8 11.8h6.5"/></symbol>
<symbol id="table" viewBox="0 0 16 16"><rect x="1.3" y="2.3" width="13.4" height="11.4" rx="2.3"/><path d="M1.5 6.1h13M1.5 9.9h13M8 2.5v11"/></symbol>
<symbol id="files" viewBox="0 0 24 24"><path stroke-width="1.5" d="M14.5 2.8H9.3c-.9 0-1.6.7-1.6 1.6v11.7c0 .9.7 1.6 1.6 1.6h8.9c.9 0 1.6-.7 1.6-1.6V8.1ZM14.3 3v5.3h5.3M7.5 6.8H5.8c-.9 0-1.6.7-1.6 1.6v11.2c0 .9.7 1.6 1.6 1.6h8.6c.9 0 1.6-.7 1.6-1.6v-1.7"/></symbol>
<symbol id="find" viewBox="0 0 24 24"><circle cx="14" cy="9.8" r="6.3" stroke-width="1.5"/><path stroke-width="1.5" d="m9.5 14.3-6.3 6.3"/></symbol>
<symbol id="branch" viewBox="0 0 24 24"><g stroke-width="1.5"><circle cx="7" cy="5.2" r="2.4"/><circle cx="7" cy="18.8" r="2.4"/><circle cx="17.5" cy="8.7" r="2.4"/><path d="M7 7.6v8.8M17.5 11.1c0 3.2-3 3.5-5.5 3.5-3 0-5 .8-5 1.8"/></g></symbol>
<symbol id="debug" viewBox="0 0 24 24"><path stroke-width="1.5" d="M8.5 10V4.3l11.7 7.5-8 5.2"/><circle cx="7.5" cy="16" r="3.6" stroke-width="1.5"/><path stroke-width="1.5" d="M1.8 13.5 4 14.5M1.5 17h2.4M2.3 20.7l2.1-1.5M13.2 13.5 11 14.5M12.7 20.7l-2.1-1.5M4 15.7h7"/></symbol>
<symbol id="blocks" viewBox="0 0 24 24"><path stroke-width="1.5" d="M4 6.7h7v7H4zM4 13.7h7v7H4zM11 13.7h7v7h-7zM14 3.3h6.7V10H14z"/></symbol>
<symbol id="person" viewBox="0 0 24 24"><circle cx="12" cy="12" r="8.8" stroke-width="1.5"/><circle cx="12" cy="9.7" r="3.1" stroke-width="1.5"/><path stroke-width="1.5" d="M6 18.3c.9-2.6 3.2-4 6-4s5.1 1.4 6 4"/></symbol>
<symbol id="open" viewBox="0 0 16 16"><path d="m4 6 4 4 4-4"/></symbol>
<symbol id="closed" viewBox="0 0 16 16"><path d="m6 4 4 4-4 4"/></symbol>
<symbol id="error" viewBox="0 0 16 16"><circle cx="8" cy="8" r="6" stroke-width="1.1"/><path stroke-width="1.1" d="m5.8 5.8 4.4 4.4M10.2 5.8l-4.4 4.4"/></symbol>
<symbol id="warning" viewBox="0 0 16 16"><path stroke-width="1.1" d="M8 2.2 14.5 13.7h-13ZM8 6.5v3.6M8 11.9v.1"/></symbol>
</svg>`;

const source = `import { serve } from "bun";
import { price } from "./price";

type Item = { name: string; cost: number };

// What we pour on opening day.
export const menu: Item[] = [
  { name: "Flat white", cost: 4.5 },
  { name: "Filter", cost: 3.8 },
  { name: "Cold brew", cost: 4.9 },
  { name: "Cardamom bun", cost: 3.2 },
];

export function list(items = menu) {
  return items.map((item) => ({
    ...item,
    label: price(item.cost),
  }));
}

export function cheapest(items = menu) {
  return items.reduce((a, b) => (a.cost < b.cost ? a : b));
}

serve({
  port: 3000,
  routes: {
    "/menu": () => Response.json(list()),
    "/today": () => Response.json(cheapest()),
  },
});`;

/** Marks the parts of a line of TypeScript the way the editor's default theme does. */
function highlight(line: string): Html {
  const parts = /(\/\/.*)|("[^"]*")|\b(import|from|export|return)\b|\b(const|function|type)\b|\b(string|number|Item|Response)\b|\b(\d[\d.]*)\b|(\w+)(?=\()|(\w+)|([^\w"]+?)/g;
  const kinds = ["comment", "string", "flow", "keyword", "type", "number", "call", "name", "mark"];
  return html`${[...line.matchAll(parts)].map(([text, ...groups]) => {
    return html`<u class="${kinds[groups.findIndex((group) => group !== undefined)]}">${text}</u>`;
  })}`;
}

const files = [
  ["closed", "", "node_modules"],
  ["closed", "", "public"],
  ["open", "", "src"],
  ["ts in", "TS", "index.ts"],
  ["ts in on", "TS", "menu.ts"],
  ["ts in", "TS", "price.ts"],
  ["css in", "#", "style.css"],
  ["json", "{}", "package.json"],
  ["md", "M↓", "README.md"],
  ["json", "{}", "tsconfig.json"],
] as const;

const people = [
  ["m", "Mira", "9:40 AM", "That was quick! See you at the pier."],
  ["j", "Jonas", "9:12 AM", "I'll bring the chairs tomorrow morning"],
  ["r", "Roastery", "Yesterday", "Your order is on its way and should be there before noon"],
  ["p", "Pia", "Yesterday", "See you at the opening"],
  ["o", "Ole", "Saturday", "The sign is ready. Do you want to pick it up or should I drop it off?"],
  ["n", "Noor", "Friday", "Two greens to try, both look good in the evening"],
  ["t", "Theo", "Friday", "Thanks!"],
] as const;

const hours = ["8 AM", "9 AM", "10 AM", "11 AM", "Noon", "1 PM", "2 PM", "3 PM", "4 PM"];

// Color, day (2 is Monday), row, rows, title, time
const events = [
  ["green", 2, 3, 1, "Call the roaster", "10 AM"],
  ["blue", 2, 6, 1, "Lunch with Mira", "1 PM"],
  ["purple", 3, 2, 2, "Print the menus", "9 AM"],
  ["blue", 3, 7, 1, "Pick up cups", "2 PM"],
  ["orange", 4, 4, 2, "Tasting with the team", "11 AM"],
  ["green", 4, 8, 1, "Chairs from next door", "3 PM"],
  ["orange", 5, 1, 4, "Doors open", "8 AM"],
  ["purple", 6, 3, 2, "Breakfast", "10 AM"],
] as const;

const places = [
  ["", ["recents", "Recents"], ["people", "Shared"]],
  ["Favorites", ["apps", "Applications"], ["desktop", "Desktop"], ["file", "Documents"], ["down", "Downloads"], ["folder on", "harbor"]],
  ["Locations", ["cloud", "iCloud Drive"], ["disk", "Macintosh HD"]],
] as const;

const windows: Record<App, Html> = {
  Code: html`
    <span class="titlebar">
      ${lights}<span class="arrows">${icon("back")}${icon("forward")}</span>
      <span class="command">${icon("search")}harbor</span>${icon("sidebar")}
    </span>
    <span class="body">
      <span class="activity">
        ${icon("files")}${icon("find")}${icon("branch")}${icon("debug")}${icon("blocks")}${icon("person")}${icon("gear")}
      </span>
      <span class="explorer">
        <span class="heading">Explorer${icon("more")}</span>
        <span class="row root">${icon("open")}<b>harbor</b></span>
        ${files.map(
          ([kind, mark, name]) => html`
            <span class="row ${kind}">${mark ? html`<i>${mark}</i>` : icon(kind)}${name}</span>
          `,
        )}
      </span>
      <span class="editor">
        <span class="tabs">
          <span class="row ts on"><i>TS</i>menu.ts<em>×</em></span><span class="row ts"><i>TS</i>price.ts</span>
          <span class="row css"><i>#</i>style.css</span>
        </span>
        <span class="crumbs">src${icon("closed")}<i class="ts">TS</i>menu.ts${icon("closed")}list</span>
        <span class="lines">
          ${source.split("\n").map((line, i) => html`<span class="${i === 14 ? "on" : ""}"><i>${i + 1}</i>${highlight(line)}</span>`)}
        </span>
      </span>
    </span>
    <span class="statusbar">
      <span>${icon("branch")}main</span><span>${icon("error")}0 ${icon("warning")}0</span>
      <span class="push">Ln 15, Col 30</span><span class="wide">Spaces: 2</span><span class="wide">UTF-8</span><span>TypeScript</span>
    </span>
  `,

  Safari: html`
    <span class="toolbar">
      ${lights}${buttons("back", "forward")}
      <span class="glass address">${icon("site")}<span>harbor.coffee</span>${icon("reload")}</span>
      ${buttons("share", "plus", "tabs")}
    </span>
    <span class="page">
      <span class="top"><b>Harbor</b><span>Menu</span><span>Visit</span><span>Beans</span></span>
      <span class="hero"><b>Coffee by the water</b><span>Open from Thursday, eight in the morning.</span></span>
      <span class="menu">
        <span>Flat white<i>4.50</i></span><span>Cold brew<i>4.90</i></span>
        <span>Filter<i>3.80</i></span><span>Cardamom bun<i>3.20</i></span>
      </span>
    </span>
  `,

  Terminal: html`
    <span class="titlebar">${lights}<b><img src="/mac/folder.svg" alt="">harbor — bun run dev — 80×18</b></span>
    <span class="shell">
      <span>Last login: Mon Dec 28 08:57:12 on ttys001</span>
      <span><b>~/harbor</b> <u>main</u> % bun run dev</span>
      <span>$ bun --watch src/menu.ts</span>
      <span>Listening on http://localhost:3000</span>
      <span><s>09:38:02</s> GET /menu   200  1 ms</span>
      <span><s>09:40:17</s> changed src/menu.ts, restarted</span>
      <span><s>09:40:18</s> GET /menu   200  1 ms</span>
      <span><s>09:40:21</s> GET /today  200  0 ms</span>
      <span><i class="caret"></i></span>
    </span>
  `,

  Messages: html`
    <span class="side">
      <span class="toolbar">${lights}<span class="push">${buttons("filter")}${buttons("compose")}</span></span>
      <span class="searchfield">${icon("search")}Search</span>
      ${people.map(
        ([tone, name, time, text], i) => html`
          <span class="person ${i === 0 ? "on" : ""}">
            <span class="face ${tone}">${name[0]}</span>
            <span><b>${name}</b><i>${time}</i><span>${text}</span></span>
          </span>
        `,
      )}
    </span>
    <span class="main">
      <span class="toolbar">
        <span class="phone">${lights}</span>
        <span class="to"><span class="face m">M</span><span class="glass">Mira</span></span>
        <span class="push">${buttons("video")}</span>
      </span>
      <span class="talk">
        <i><b>Yesterday</b> 4:12 PM</i>
        <span class="me">Do you still have the photo of the boat?</span>
        <span class="me tail">It would be perfect for the top of the page</span>
        <span>Yes! Give me a minute</span>
        <span class="tail">Sent. It's from last summer</span>
        <span class="me tail">Love it, thank you</span>
        <i class="later"><b>Today</b> 9:32 AM</i>
        <span>Morning! The new menu page looks great.</span>
        <span class="tail">Can we add cold brew before Thursday?</span>
        <span class="me">On it</span>
        <span class="me tail">It's in, have a look</span>
        <i class="read">Read 9:39 AM</i>
        <span>That was quick!</span>
        <span class="tail">See you at the pier.</span>
      </span>
      <span class="compose">${buttons("plus")}<span class="glass">iMessage${icon("wave")}</span></span>
    </span>
  `,

  Calendar: html`
    <span class="toolbar">
      ${lights}${buttons("calendars", "plus")}
      <span class="glass segments"><i>Day</i><i class="on">Week</i><i>Month</i><i>Year</i></span>
      ${buttons("search")}
    </span>
    <span class="month"><span><b>December</b> 2026</span><span class="glass">${icon("back")}<i>Today</i>${icon("forward")}</span></span>
    <span class="days">
      <i></i>${["Mon", "Tue", "Wed", "Thu", "Fri"].map((day, i) => html`<i class="${i ? "" : "today"}">${day} <b>${(i + 27) % 31 + 1}</b></i>`)}
    </span>
    <span class="grid">
      ${hours.map((hour) => html`<i>${hour}</i>`)}
      ${events.map(
        ([color, day, row, rows, title, time]) => html`
          <span class="event ${color} day${day} from${row} for${rows}"><b>${title}</b><span>${time}</span></span>
        `,
      )}
      <span class="now"></span>
    </span>
  `,

  Notes: html`
    <span class="side">
      <span class="toolbar">${lights}<span class="push">${buttons("more")}</span></span>
      <span class="name"><b>Harbor</b><span>12 notes</span></span>
      <small>Today</small>
      <span class="note on"><b>Opening week</b><span><i>9:36 AM</i>Keep the first menu short</span><span>${icon("folder")}Harbor</span></span>
      <span class="note"><b>Suppliers</b><span><i>8:50 AM</i>Milk, oats, beans</span><span>${icon("folder")}Harbor</span></span>
      <small>Previous 7 Days</small>
      <span class="note"><b>Names for the bun</b><span><i>Friday</i>The Pier, the Knot</span><span>${icon("folder")}Harbor</span></span>
      <span class="note"><b>Paint colors</b><span><i>Thursday</i>Two greens to try</span><span>${icon("folder")}Harbor</span></span>
      <span class="note"><b>Playlist</b><span><i>Tuesday</i>Slow until ten</span><span>${icon("folder")}Harbor</span></span>
    </span>
    <span class="main">
      <span class="toolbar">
        <span class="phone">${lights}</span>${buttons("compose")}
        <span class="push">${buttons("format", "checklist", "table")}${buttons("share")}</span>
      </span>
      <span class="paper">
        <i>December 28, 2026 at 9:36 AM</i>
        <b>Opening week</b>
        <span>Keep the first menu short. Three coffees, one thing to eat, and a card that says what comes next.</span>
        <b>Before Thursday</b>
        <span class="todo done">Print the menu</span>
        <span class="todo done">Order cups</span>
        <span class="todo">Borrow chairs from next door</span>
        <span class="todo">Write the sign for the window</span>
        <b>Ask Mira</b>
        <span>Does the playlist work for the morning?</span>
      </span>
    </span>
  `,

  Finder: html`
    <span class="side">
      <span class="toolbar">${lights}</span>
      ${places.map(
        ([title, ...rows]) => html`
          ${title ? html`<small>${title}</small>` : ""}
          ${rows.map(([name, label]) => {
            const [symbol = "", on = ""] = name.split(" ");
            return html`<span class="place ${on}">${icon(symbol)}${label}</span>`;
          })}
        `,
      )}
    </span>
    <span class="main">
      <span class="toolbar">
        <span class="phone">${lights}</span>${buttons("back", "forward")}<b>harbor</b>
        <span class="push">${buttons("grid")}${buttons("search")}</span>
      </span>
      <span class="items">
        ${[
          ["folder", "Menus"],
          ["folder", "Photos"],
          ["folder", "public"],
          ["folder", "src"],
          ["text", "Budget.txt"],
          ["code", "build.ts"],
          ["text", "Opening.txt"],
          ["text", "README.md"],
        ].map(([file, name], i) => html`<span class="${i === 0 ? "on" : ""}"><img src="/mac/${file}.svg" alt=""><i>${name}</i></span>`)}
      </span>
    </span>
  `,
};
