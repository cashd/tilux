// The demo switches workspaces by itself until someone uses it. 1, 2 and 3 work too.
const demo = document.querySelector(".demo");
if (demo) {
  const workspaces = [...demo.querySelectorAll('[name="workspace"]')];
  const appName = demo.querySelector("[data-app]");
  const button = demo.querySelector("[data-play]");
  let timer;

  const showApp = () => {
    const current = workspaces.find((input) => input.checked).value;
    appName.textContent = demo.querySelector(`[name="focus-${current}"]:checked`).value;
  };
  const go = (index) => {
    workspaces[index].checked = true;
    showApp();
  };
  const pause = () => {
    clearInterval(timer);
    timer = undefined;
  };
  const play = () => {
    pause();
    timer = setInterval(() => go((workspaces.findIndex((input) => input.checked) + 1) % workspaces.length), 2400);
  };

  let wanted = !matchMedia("(prefers-reduced-motion: reduce)").matches;
  let visible = false;
  const update = () => {
    button.textContent = wanted ? "Pause" : "Play";
    if (wanted && visible) play();
    else pause();
  };
  const takeOver = () => {
    wanted = false;
    update();
  };

  button.hidden = false;
  button.addEventListener("click", () => {
    wanted = !wanted;
    update();
  });
  demo.addEventListener("change", () => {
    takeOver();
    showApp();
  });
  addEventListener("keydown", (event) => {
    if (event.metaKey || event.ctrlKey || event.repeat) return;
    // `code`, because Option turns the digits into other characters.
    const digit = /^(?:Digit|Numpad)([123])$/.exec(event.code)?.[1];
    if (!digit) return;
    takeOver();
    go(digit - 1);
  });
  new IntersectionObserver(
    ([entry]) => {
      visible = entry.isIntersecting;
      update();
    },
    { threshold: 0.4 },
  ).observe(demo);
  showApp();
}
