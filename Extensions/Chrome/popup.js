// Popup menu of the toolbar button: one item per capture, with its shortcut.
const ICONS = {
  element:
    '<rect x="2.5" y="2.5" width="11" height="11" rx="1.5"/><rect x="5" y="5" width="6" height="4" rx=".5" fill="currentColor" stroke="none"/>',
  area: '<path d="M2.5 5V2.5H5M11 2.5h2.5V5M13.5 11v2.5H11M5 13.5H2.5V11"/>',
  visible: '<rect x="1.5" y="3" width="13" height="10" rx="1.5"/><path d="M1.5 6h13"/>',
  page: '<path d="M4 1.5h5.5L12.5 4.5v10h-8.5z"/><path d="M6 7.5h4.5M6 10h4.5M6 12.5h3"/>',
};

async function render() {
  const keys = await shortcuts();
  const list = document.getElementById("captures");
  const template = document.getElementById("item");
  for (const c of CAPTURES) {
    const item = template.content.cloneNode(true);
    const button = item.querySelector("button");
    item.querySelector("svg").innerHTML = ICONS[c.mode];
    item.querySelector(".label").textContent = c.label;
    item.querySelector("kbd").textContent = keys[c.command];
    button.addEventListener("click", () => start(c.mode));
    list.append(item);
  }
  list.querySelector("button")?.focus();
}

async function start(mode) {
  const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
  // The popup closes before the capture, so it is never in the screenshot.
  await chrome.runtime.sendMessage({ type: "pewpew-run", mode, tab }).catch(() => {});
  window.close();
}

document.getElementById("options").addEventListener("click", () => {
  chrome.runtime.openOptionsPage();
  window.close();
});

// Arrow keys move between items, as in a native menu.
document.addEventListener("keydown", (e) => {
  if (e.key !== "ArrowDown" && e.key !== "ArrowUp") return;
  const items = [...document.querySelectorAll("button")];
  const at = items.indexOf(document.activeElement);
  const next = (at + (e.key === "ArrowDown" ? 1 : -1) + items.length) % items.length;
  items[next].focus();
  e.preventDefault();
});

PEWPEW_THEMES.start();
render();
