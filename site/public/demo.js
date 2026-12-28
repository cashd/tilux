// The demo works without this. It adds the number keys, the Dock, and the menus of the app with the focus.
const demo = document.querySelector(".demo");
if (demo) {
  const pick = (name, value) => demo.querySelector(`[name="${name}"][value="${value}"]`);
  const checked = (name) => demo.querySelector(`[name="${name}"]:checked`);
  const panel = demo.querySelector(".tilux");

  const update = () => {
    const app = checked(`focus-${checked("workspace").value}`);
    demo.querySelector("[data-app]").textContent = app.value;
    demo.querySelector("[data-menus]").textContent = app.dataset.menus;
    panel.open = false;
  };
  const go = (workspace) => {
    pick("workspace", workspace).checked = true;
    update();
  };

  demo.addEventListener("change", update);
  demo.querySelector(".dock").addEventListener("click", (event) => {
    const app = event.target.closest("[data-open]")?.dataset.open;
    if (!app) return;
    const focus = demo.querySelector(`[name^="focus-"][value="${app}"]`);
    focus.checked = true;
    go(focus.name.at(-1));
  });
  document.addEventListener("click", (event) => {
    if (!panel.contains(event.target)) panel.open = false;
  });
  addEventListener("keydown", (event) => {
    if (event.metaKey || event.ctrlKey || event.repeat) return;
    if (event.key === "Escape") panel.open = false;
    // `code`, because Option turns the digits into other characters.
    const digit = /^(?:Digit|Numpad)([123])$/.exec(event.code)?.[1];
    if (digit) go(digit);
  });
  update();
}
