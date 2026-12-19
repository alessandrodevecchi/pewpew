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
  const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
  const active = await activeMode(tab);
  const list = document.getElementById("captures");
  const template = document.getElementById("item");
  for (const c of CAPTURES) {
    const item = template.content.cloneNode(true);
    const button = item.querySelector("button");
    item.querySelector("svg").innerHTML = ICONS[c.mode];
    // The capture already running: choosing it again stops it.
    item.querySelector(".label").textContent = c.mode === active ? `Stop ${c.label.toLowerCase()}` : c.label;
    item.querySelector("kbd").textContent = keys[c.command];
    button.addEventListener("click", () => start(c.mode));
    list.append(item);
  }
  list.querySelector("button")?.focus();
  embedded(tab);
}

// The capture running in the tab, or null. Pages without scripts (chrome://) have none.
async function activeMode(tab) {
  try {
    const [first] = await chrome.scripting.executeScript({
      target: { tabId: tab.id },
      func: () => window.__pewpewActive ?? null,
    });
    return first?.result ?? null;
  } catch {
    return null;
  }
}

// Embedded pages of other sites (iframes, such as an artifact or a video), which the
// extension can only enter once the user allows their site, one site at a time.
async function embedded(tab) {
  let found = [];
  try {
    const results = await chrome.scripting.executeScript({
      target: { tabId: tab.id, allFrames: true },
      func: () =>
        [...document.querySelectorAll("iframe, frame")]
          .filter((f) => {
            const r = f.getBoundingClientRect();
            return r.width * r.height >= 10000 && !f.contentDocument;
          })
          .map((f) => {
            try {
              return new URL(f.src, location.href).origin;
            } catch {
              return null;
            }
          })
          .filter((o) => o && /^https?:/.test(o)),
    });
    found = [...new Set(results.flatMap((r) => r.result ?? []))];
  } catch {
    return;
  }
  const missing = [];
  for (const origin of found) {
    if (!(await chrome.permissions.contains({ origins: [`${origin}/*`] }))) missing.push(origin);
  }
  if (!missing.length) return;
  const list = document.getElementById("sites");
  for (const origin of missing) {
    const li = document.createElement("li");
    const button = document.createElement("button");
    button.type = "button";
    button.title = `Let PewPew pick elements in pages from ${origin}`;
    const host = document.createElement("span");
    host.className = "host";
    host.textContent = new URL(origin).host;
    const allow = document.createElement("span");
    allow.className = "allow";
    allow.textContent = "Allow";
    button.append(host, allow);
    // Chrome asks the user to confirm. The access stays until removed in the options.
    button.addEventListener("click", async () => {
      if (await chrome.permissions.request({ origins: [`${origin}/*`] })) li.remove();
      if (!list.children.length) document.getElementById("embedded").hidden = true;
    });
    li.append(button);
    list.append(li);
  }
  document.getElementById("embedded").hidden = false;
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
