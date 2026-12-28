import { html, raw } from "hono/html";

// A mocked Mac desktop. Radio buttons pick the workspace and the window with the focus, so it works without JavaScript.
// public/demo.js adds the number keys and switches by itself until someone takes over.

type Html = ReturnType<typeof html>;

const workspaces = ["Code", "Talk", "Write"];

export function demo(): Html {
  return html`
    <section class="demo" aria-label="Demo of switching workspaces">
      ${raw(symbols)}
      <div class="screen">
        <div class="mac">
          <div class="menubar" aria-hidden="true">
            <b data-app>Editor</b><span>File</span><span>Edit</span><span>View</span><span>Window</span><span>Help</span>
            <span class="status">
              <span class="tilux">${icon("tilux")}${workspaces.map((_, i) => html`<em>${i + 1}</em>`)}</span>
              ${icon("battery")}${icon("wifi")}${icon("search")}${icon("control")}
              <span class="clock"><span>Mon Dec 28</span> 9:41 AM</span>
            </span>
          </div>
          <div class="workspace code">
            ${mock(1, "Editor", editor, true)} ${mock(1, "Browser", browser)} ${mock(1, "Terminal", terminal)}
          </div>
          <div class="workspace talk">${mock(2, "Messages", messages, true)} ${mock(2, "Calendar", calendar)}</div>
          <div class="workspace write">
            ${mock(3, "Notes", notes, true)} ${mock(3, "Music", music)} ${mock(3, "Photos", photos)}
          </div>
          <div class="dock" aria-hidden="true">${dock}</div>
        </div>
      </div>
      <fieldset class="keys">
        <legend>Workspace</legend>
        ${workspaces.map(
          (name, i) => html`
            <label>
              <input type="radio" name="workspace" value="${i + 1}" ${i === 0 ? "checked" : ""}>
              <kbd class="option">⌥</kbd><kbd>${i + 1}</kbd><span>${name}</span>
            </label>
          `,
        )}
        <button type="button" data-play hidden>Pause</button>
      </fieldset>
    </section>
  `;
}

function mock(workspace: number, app: string, content: Html, focused = false): Html {
  return html`
    <label class="window ${app.toLowerCase()}">
      <input type="radio" name="focus-${workspace}" value="${app}" aria-label="Focus ${app}" ${focused ? "checked" : ""}>
      <span class="app" aria-hidden="true">${content}</span>
    </label>
  `;
}

function icon(name: string): Html {
  return html`<svg class="icon ${name}"><use href="#${name}"></use></svg>`;
}

const lights = html`<span class="lights"><i></i><i></i><i></i></span>`;

const symbols = `<svg class="symbols" aria-hidden="true">
<symbol id="tilux" viewBox="0 0 16 16"><g fill="currentColor" stroke="none"><rect x="1" y="2" width="8" height="12" rx="2"/><rect x="10.5" y="2" width="4.5" height="5.25" rx="1.5" opacity=".6"/><rect x="10.5" y="8.75" width="4.5" height="5.25" rx="1.5" opacity=".6"/></g></symbol>
<symbol id="battery" viewBox="0 0 24 16"><rect x="1" y="3.5" width="19" height="9" rx="2.8" opacity=".5"/><rect x="2.8" y="5.3" width="13" height="5.4" rx="1.4" fill="currentColor" stroke="none"/><path d="M22 6.8v2.4" opacity=".6"/></symbol>
<symbol id="wifi" viewBox="0 0 18 16"><path d="M1.8 6.2a10.3 10.3 0 0 1 14.4 0M4.4 9a6.6 6.6 0 0 1 9.2 0" stroke-width="1.9"/><path d="M9 13.4 6.9 11.3a3 3 0 0 1 4.2 0Z" fill="currentColor" stroke="none"/></symbol>
<symbol id="search" viewBox="0 0 16 16"><circle cx="6.8" cy="6.8" r="4.6"/><path d="m10.4 10.4 3.6 3.6"/></symbol>
<symbol id="control" viewBox="0 0 16 16"><rect x="1.5" y="2" width="13" height="5" rx="2.5"/><rect x="1.5" y="9" width="13" height="5" rx="2.5"/><circle cx="4" cy="4.5" r="1.3" fill="currentColor"/><circle cx="12" cy="11.5" r="1.3" fill="currentColor"/></symbol>
<symbol id="sidebar" viewBox="0 0 18 16"><rect x="1.5" y="2" width="15" height="12" rx="3"/><path d="M6.7 2v12"/></symbol>
<symbol id="back" viewBox="0 0 16 16"><path d="M10 3 5 8l5 5"/></symbol>
<symbol id="forward" viewBox="0 0 16 16"><path d="m6 3 5 5-5 5"/></symbol>
<symbol id="lock" viewBox="0 0 16 16"><rect x="3.5" y="7" width="9" height="7" rx="1.8" fill="currentColor" stroke="none"/><path d="M5.5 7V5a2.5 2.5 0 0 1 5 0v2"/></symbol>
<symbol id="share" viewBox="0 0 16 16"><path d="M8 10V1.8M5.2 4.4 8 1.7l2.8 2.7M5 7H3.4v7.2h9.2V7H11"/></symbol>
<symbol id="plus" viewBox="0 0 16 16"><path d="M8 3v10M3 8h10"/></symbol>
<symbol id="compose" viewBox="0 0 16 16"><path d="M8 3H4.5A1.8 1.8 0 0 0 2.700 4.800v6.700a1.800 1.800 0 0 0 1.800 1.800h6.700a1.800 1.800 0 0 0 1.800-1.800V8M6.500 9.500l.4-1.900 5.800-5.800 1.500 1.500-5.800 5.800Z"/></symbol>
<symbol id="folder" viewBox="0 0 16 16"><path d="M1.500 12V4.500A1.300 1.300 0 0 1 2.800 3.200h3l1.500 1.600h6a1.200 1.200 0 0 1 1.200 1.200v6a1.300 1.300 0 0 1-1.300 1.300H2.800A1.300 1.300 0 0 1 1.500 12Z"/></symbol>
<symbol id="file" viewBox="0 0 16 16"><path d="M3.500 2h5.700L12.500 5.300V14h-9ZM9 2v3.500h3.500"/></symbol>
<symbol id="play" viewBox="0 0 16 16"><path d="M4.500 2.500v11l9-5.500Z" fill="currentColor"/></symbol>
<symbol id="next" viewBox="0 0 20 16"><path d="M2 3.500v9L9.500 8ZM10.500 3.500v9L18 8Z" fill="currentColor"/></symbol>
<symbol id="previous" viewBox="0 0 20 16"><path d="M18 3.500v9L10.500 8ZM9.500 3.500v9L2 8Z" fill="currentColor"/></symbol>
<symbol id="up" viewBox="0 0 16 16"><path d="M8 13V3M3.800 7 8 2.800 12.200 7"/></symbol>
</svg>`;

// k: keyword, s: string, n: number, c: comment, f: function
const code = [
  `<u class="k">import</u> { price } <u class="k">from</u> <u class="s">"./price"</u>;`,
  ``,
  `<u class="c">// What we pour on opening day.</u>`,
  `<u class="k">export const</u> menu = [`,
  `  { name: <u class="s">"Flat white"</u>, cost: <u class="n">4.5</u> },`,
  `  { name: <u class="s">"Filter"</u>, cost: <u class="n">3.8</u> },`,
  `  { name: <u class="s">"Cold brew"</u>, cost: <u class="n">4.9</u> },`,
  `  { name: <u class="s">"Cardamom bun"</u>, cost: <u class="n">3.2</u> },`,
  `];`,
  ``,
  `<u class="k">export function</u> <u class="f">list</u>() {`,
  `  <u class="k">return</u> menu.<u class="f">map</u>((item) =&gt; ({`,
  `    ...item,`,
  `    label: <u class="f">price</u>(item.cost),`,
  `  }));`,
  `}`,
  ``,
  `<u class="k">export function</u> <u class="f">cheapest</u>() {`,
  `  <u class="k">return</u> menu.<u class="f">reduce</u>((a, b) =&gt;`,
  `    a.cost &lt; b.cost ? a : b,`,
  `  );`,
  `}`,
];

const editor = html`
  <span class="side">
    <span class="bar">${lights}</span>
    <small>Harbor</small>
    <span class="item">${icon("folder")}public</span>
    <span class="item">${icon("folder")}src</span>
    <span class="item in">${icon("file")}index.ts</span>
    <span class="item in on">${icon("file")}menu.ts</span>
    <span class="item in">${icon("file")}price.ts</span>
    <span class="item in">${icon("file")}style.css</span>
    <span class="item">${icon("file")}package.json</span>
    <span class="item">${icon("file")}README.md</span>
  </span>
  <span class="pane">
    <span class="bar tabs"><span class="phone">${lights}</span><span class="tab on">menu.ts</span><span class="tab">price.ts</span></span>
    <span class="source">${code.map((line, i) => html`<span><i>${i + 1}</i>${raw(line)}</span>`)}</span>
    <span class="foot"><span>main</span><span>Line 7, Column 14</span><span>TypeScript</span></span>
  </span>
`;

const browser = html`
  <span class="bar">
    ${lights}<span class="capsule">${icon("back")}${icon("forward")}</span>
    <span class="address">${icon("lock")}harbor.coffee</span>
    <span class="capsule">${icon("share")}${icon("plus")}</span>
  </span>
  <span class="page">
    <span class="hero"><b>Harbor Coffee</b><span>Opens Thursday at eight</span></span>
    <span class="menu">
      <span><b>Flat white</b><i>4.50</i></span><span><b>Filter</b><i>3.80</i></span>
      <span><b>Cold brew</b><i>4.90</i></span><span><b>Cardamom bun</b><i>3.20</i></span>
    </span>
  </span>
`;

const terminal = html`
  <span class="bar">${lights}<b>harbor — bun run dev — 72×18</b></span>
  <span class="shell">
    <span><u class="s">~/harbor</u> <u class="f">main</u> bun run dev</span>
    <span>Listening on http://localhost:3000</span>
    <span><u class="c">9:38</u> built in 14 ms</span>
    <span><u class="c">9:40</u> changed src/menu.ts</span>
    <span><u class="c">9:40</u> built in 6 ms</span>
    <span><i class="caret"></i></span>
  </span>
`;

const people = [
  ["m", "Mira", "That was quick!", "9:40"],
  ["j", "Jonas", "I'll bring the chairs", "9:12"],
  ["r", "Roastery", "Your order is on its way", "Sun"],
  ["p", "Pia", "See you at the opening", "Sat"],
  ["o", "Ole", "The sign is ready", "Fri"],
];

const messages = html`
  <span class="side">
    <span class="bar">${lights}</span>
    ${people.map(
      ([tone, name, text, time], i) => html`
        <span class="person ${i === 0 ? "on" : ""}">
          <span class="face ${tone}">${name?.[0]}</span>
          <span><b>${name}</b><i>${time}</i><span>${text}</span></span>
        </span>
      `,
    )}
  </span>
  <span class="pane">
    <span class="bar"><span class="phone">${lights}</span><span class="face m">M</span><b>Mira</b></span>
    <span class="talkto">
      <i>Today 9:32 AM</i>
      <span>Morning! The new menu page looks great.</span>
      <span>Can we add cold brew before Thursday?</span>
      <span class="me">On it</span>
      <span class="me">Already in, have a look</span>
      <span>That was quick!</span>
    </span>
    <span class="write-field"><span class="round">${icon("plus")}</span><span>Message</span><span class="round blue">${icon("up")}</span></span>
  </span>
`;

const days = ["Mon 28", "Tue 29", "Wed 30", "Thu 31", "Fri 1"];
const hours = ["8 AM", "9 AM", "10 AM", "11 AM", "Noon", "1 PM", "2 PM", "3 PM"];

const calendar = html`
  <span class="bar">
    ${lights}<b>December 2026</b>
    <span class="segments"><i>Day</i><i class="on">Week</i><i>Month</i></span>
  </span>
  <span class="week">
    <span class="days"><i></i>${days.map((day, i) => html`<i class="${i === 0 ? "today" : ""}">${day}</i>`)}</span>
    <span class="grid">
      ${hours.map((hour) => html`<i>${hour}</i>`)}
      <span class="event green mon-10">Call the roaster</span>
      <span class="event blue mon-1">Lunch with Mira</span>
      <span class="event purple tue-9">Print menus</span>
      <span class="event blue wed-11">Tasting with the team</span>
      <span class="event green wed-2">Pick up cups</span>
      <span class="event orange thu-8">Doors open</span>
      <span class="event purple fri-10">Breakfast</span>
    </span>
  </span>
`;

const notes = html`
  <span class="side">
    <span class="bar">${lights}</span>
    <small>Today</small>
    <span class="note on"><b>Opening week</b><span>9:36 AM  Keep the first menu short</span></span>
    <span class="note"><b>Suppliers</b><span>8:50 AM  Milk, oats, beans</span></span>
    <small>Last week</small>
    <span class="note"><b>Names for the bun</b><span>Friday  The Pier, the Knot</span></span>
    <span class="note"><b>Paint colors</b><span>Thursday  Two greens to try</span></span>
  </span>
  <span class="pane">
    <span class="bar"><span class="phone">${lights}</span><span class="push capsule">${icon("compose")}${icon("share")}</span></span>
    <span class="paper">
      <b>Opening week</b>
      <span>Keep the first menu short. Three coffees, two things to eat, and a card that says what comes next.</span>
      <b class="sub">Before Thursday</b>
      <span class="todo done">Print the menu</span>
      <span class="todo done">Order cups</span>
      <span class="todo">Borrow chairs from next door</span>
      <span class="todo">Write the sign for the window</span>
      <b class="sub">Ask Mira</b>
      <span>Does the playlist work for the morning? It might be too slow.</span>
    </span>
  </span>
`;

const music = html`
  <span class="bar">${lights}</span>
  <span class="player">
    <span class="cover"></span>
    <span class="track">
      <b>Low Tide</b><span>The Quiet Pier</span>
      <span class="progress"></span>
      <span class="times"><i>1:24</i><i>-2:17</i></span>
      <span class="controls">${icon("previous")}${icon("play")}${icon("next")}</span>
    </span>
  </span>
`;

const photos = html`
  <span class="bar">${lights}<b>Harbor</b></span>
  <span class="album"><i class="sea"></i><i class="cup"></i><i class="wall"></i><i class="hill"></i><i class="dusk"></i><i class="bun"></i></span>
`;

const dock = [
  ["editor-icon", "{ }"],
  ["terminal-icon", ">_"],
  ["browser-icon", ""],
  ["messages-icon", ""],
  ["calendar-icon", "28"],
  ["notes-icon", ""],
  ["music-icon", "♪"],
  ["photos-icon", ""],
].map(([name, text]) => html`<span class="${name}">${text}</span>`);
