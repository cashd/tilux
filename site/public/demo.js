// 1, 2 and 3 switch the workspace in the demo.
addEventListener("keydown", (event) => {
  if (event.metaKey || event.ctrlKey || event.repeat) return;
  // `code`, because Option turns the digits into other characters.
  const digit = /^(?:Digit|Numpad)([123])$/.exec(event.code)?.[1];
  const workspace = digit && document.querySelector(`input[name="workspace"][value="${digit}"]`);
  if (workspace) workspace.checked = true;
});
