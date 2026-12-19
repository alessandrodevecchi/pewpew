// Options page: settings are saved as soon as they change, in chrome.storage.sync.
const DEFAULTS = {
  theme: "app",
  hideFloating: true,
  padding: 0,
  scrollContent: true,
  afterCapture: "app",
  maxLength: 10000,
};
const $ = (id) => document.getElementById(id);

async function load() {
  const s = await chrome.storage.sync.get(DEFAULTS);
  $("theme").value = s.theme;
  $("hideFloating").checked = s.hideFloating;
  $("scrollContent").checked = s.scrollContent;
  $("padding").value = String(s.padding);
  $("maxLength").value = String(s.maxLength);
  $("afterCapture").value = s.afterCapture;
  const keys = await shortcuts();
  const rows = [{ command: "_execute_action", label: "Open the menu" }, ...CAPTURES];
  $("shortcuts").replaceChildren(
    ...rows.map((c) => {
      const row = document.createElement("div");
      row.className = "row";
      const name = document.createElement("strong");
      name.textContent = c.label;
      const span = document.createElement("span");
      span.append(name);
      const kbd = document.createElement("kbd");
      kbd.textContent = keys[c.command] || "Not set";
      row.append(span, kbd);
      return row;
    }),
  );
}

async function save() {
  await chrome.storage.sync.set({
    theme: $("theme").value,
    hideFloating: $("hideFloating").checked,
    scrollContent: $("scrollContent").checked,
    padding: Number($("padding").value),
    maxLength: Math.max(0, Math.round(Number($("maxLength").value) || 0)),
    afterCapture: $("afterCapture").value,
  });
  PEWPEW_THEMES.start();
  $("saved").textContent = "Saved.";
  setTimeout(() => ($("saved").textContent = ""), 1500);
}

async function check() {
  $("status").textContent = "Checking…";
  $("status").className = "";
  try {
    const reply = await chrome.runtime.sendNativeMessage("dev.pewpew.app", { type: "ping" });
    if (!reply?.ok) throw new Error(reply?.error ?? "no answer");
    await PEWPEW_THEMES.remember(reply);
    PEWPEW_THEMES.apply(await PEWPEW_THEMES.current());
    $("status").textContent = "Connected";
    $("status").className = "ok";
    $("statusDetail").textContent = reply.version
      ? `PewPew ${reply.version} is ready.`
      : "PewPew is ready.";
  } catch (e) {
    $("status").textContent = "Not connected";
    $("status").className = "bad";
    $("statusDetail").textContent = e.message;
  }
}

// Sites allowed for embedded pages, each with a button that removes the access.
async function allowed() {
  const { origins = [] } = await chrome.permissions.getAll();
  const box = $("allowed");
  box.replaceChildren();
  for (const pattern of origins) {
    const row = document.createElement("div");
    row.className = "row";
    const name = document.createElement("span");
    name.textContent = pattern.replace(/\/\*$/, "");
    const remove = document.createElement("button");
    remove.type = "button";
    remove.textContent = "Remove";
    remove.addEventListener("click", async () => {
      await chrome.permissions.remove({ origins: [pattern] });
      allowed();
    });
    row.append(name, remove);
    box.append(row);
  }
  if (!origins.length) {
    const row = document.createElement("div");
    row.className = "row";
    row.innerHTML = "<span><small>No sites allowed.</small></span>";
    box.append(row);
  }
}
chrome.permissions.onAdded?.addListener(allowed);
chrome.permissions.onRemoved?.addListener(allowed);
allowed();

for (const [name, t] of Object.entries(PEWPEW_THEMES.themes)) {
  $("theme").append(new Option(t.label, name));
}
for (const id of ["theme", "hideFloating", "scrollContent", "padding", "maxLength", "afterCapture"]) {
  $(id).addEventListener("change", save);
}
$("check").addEventListener("click", check);
$("editShortcut").addEventListener("click", () =>
  chrome.tabs.create({ url: "chrome://extensions/shortcuts" }),
);
// Shortcuts can change in another tab.
document.addEventListener("visibilitychange", () => document.hidden || load());
PEWPEW_THEMES.start();
load().then(check);
