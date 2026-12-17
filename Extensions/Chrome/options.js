// Options page: settings are saved as soon as they change, in chrome.storage.sync.
const DEFAULTS = { hideFloating: true, padding: 0, scrollContent: true, afterCapture: "app", maxLength: 10000 };
const $ = (id) => document.getElementById(id);

async function load() {
  const s = await chrome.storage.sync.get(DEFAULTS);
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
    hideFloating: $("hideFloating").checked,
    scrollContent: $("scrollContent").checked,
    padding: Number($("padding").value),
    maxLength: Math.max(0, Math.round(Number($("maxLength").value) || 0)),
    afterCapture: $("afterCapture").value,
  });
  $("saved").textContent = "Saved.";
  setTimeout(() => ($("saved").textContent = ""), 1500);
}

async function check() {
  $("status").textContent = "Checking…";
  $("status").className = "";
  try {
    const reply = await chrome.runtime.sendNativeMessage("dev.pewpew.app", { type: "ping" });
    if (!reply?.ok) throw new Error(reply?.error ?? "no answer");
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

for (const id of ["hideFloating", "scrollContent", "padding", "maxLength", "afterCapture"]) {
  $(id).addEventListener("change", save);
}
$("check").addEventListener("click", check);
$("editShortcut").addEventListener("click", () =>
  chrome.tabs.create({ url: "chrome://extensions/shortcuts" }),
);
// Shortcuts can change in another tab.
document.addEventListener("visibilitychange", () => document.hidden || load());
load().then(check);
