// Runs the captures chosen in the popup or by shortcut, and hands each PNG to the
// PewPew app through Chrome native messaging (host "dev.pewpew.app", installed by
// Scripts/install-chrome-host.sh).
importScripts("themes.js");

const HOST = "dev.pewpew.app";
const MODES = ["element", "page", "visible", "area"];

// mode: "element", "page" or "area" run picker.js in the page; "visible" takes one
// screenshot of what is on screen. Element mode also runs in the embedded pages of
// sites the user allowed. Starting the capture that is already running stops it;
// starting another one replaces it.
async function run(mode, tab) {
  if (!tab?.id || !MODES.includes(mode)) return;
  try {
    const active = await activeMode(tab.id);
    if (active) {
      await stopAll(tab.id);
      if (active === mode) return;
    }
    if (mode === "visible") {
      const { afterCapture } = await chrome.storage.sync.get({ afterCapture: "app" });
      const png = (await shot(tab)).split(",")[1];
      await send(tab, png, afterCapture);
      return;
    }
    const target = { tabId: tab.id, allFrames: mode === "element" };
    await chrome.scripting.executeScript({
      target,
      func: (m) => {
        window.__pewpewMode = m;
      },
      args: [mode],
    });
    await chrome.scripting.executeScript({ target, files: ["themes.js", "picker.js"] });
  } catch (e) {
    // chrome:// pages and the Web Store do not allow scripts or screenshots.
    flag(tab.id, `Cannot capture this page: ${e.message}`);
  }
}

// The capture running in the tab's page, or null.
async function activeMode(tabId) {
  const [first] = await chrome.scripting.executeScript({
    target: { tabId },
    func: () => window.__pewpewActive ?? null,
  });
  return first?.result ?? null;
}

// Stops the pickers in every frame the extension can reach. A capture that is
// scrolling keeps what it has so far.
async function stopAll(tabId) {
  await chrome.scripting
    .executeScript({ target: { tabId, allFrames: true }, func: () => window.__pewpewStop?.() })
    .catch(() => {});
}

chrome.commands.onCommand.addListener(async (command, tab) => {
  const mode = command.replace(/^capture-/, "");
  tab ??= (await chrome.tabs.query({ active: true, currentWindow: true }))[0];
  run(mode, tab);
});

// The picker asks for one screenshot of the visible tab per slice, then sends the
// joined PNG. Chrome allows about two tab screenshots per second.
let lastShot = 0;
chrome.runtime.onMessage.addListener((msg, sender, reply) => {
  if (msg?.type === "pewpew-run") {
    // From the popup, which has no tab of its own.
    run(msg.mode, msg.tab);
    return;
  }
  if (!sender.tab) return;
  if (msg?.type === "pewpew-shot") {
    if (msg.progress != null) progress(sender.tab.id, msg.progress);
    shot(sender.tab).then(reply, (e) => {
      flag(sender.tab.id, e.message);
      reply(null);
    });
    return true; // reply is async
  }
  if (msg?.type === "pewpew-stop-all") {
    stopAll(sender.tab.id).then(() => reply(true));
    return true;
  }
  if (msg?.type === "pewpew-send") send(sender.tab, msg.png, msg.action);
  if (msg?.type === "pewpew-error") flag(sender.tab.id, msg.message);
  if (msg?.type === "pewpew-cancel") chrome.action.setBadgeText({ tabId: sender.tab.id, text: "" });
});

async function shot(tab) {
  const wait = lastShot + 550 - Date.now();
  if (wait > 0) await new Promise((r) => setTimeout(r, wait));
  lastShot = Date.now();
  return chrome.tabs.captureVisibleTab(tab.windowId, { format: "png" });
}

// action: "app" follows PewPew's after-capture settings, "edit" opens the editor.
async function send(tab, png, action = "app") {
  try {
    const reply = await chrome.runtime.sendNativeMessage(HOST, {
      type: "capture",
      png,
      action,
      url: tab.url,
      title: tab.title,
    });
    if (!reply?.ok) throw new Error(reply?.error ?? "PewPew did not answer");
    // The reply carries the app's theme, used by the menu and the capture overlay.
    if (reply.theme) chrome.storage.local.set({ appTheme: reply.theme });
    chrome.action.setBadgeText({ tabId: tab.id, text: "" });
  } catch (e) {
    flag(tab.id, e.message);
  }
}

// Percentage of a long capture done, on the toolbar button.
function progress(tabId, percent) {
  chrome.action.setBadgeBackgroundColor({ tabId, color: "#6a12b8" });
  chrome.action.setBadgeTextColor?.({ tabId, color: "#ffe600" });
  chrome.action.setBadgeText({ tabId, text: `${percent}%` });
}

function flag(tabId, message) {
  console.warn("PewPew:", message);
  chrome.action.setBadgeBackgroundColor({ tabId, color: "#d02020" });
  chrome.action.setBadgeText({ tabId, text: "!" });
  chrome.action.setTitle({ tabId, title: `PewPew: ${message}` });
}

// The toolbar icon follows the theme: the extension's own choice or the app's last one.
chrome.runtime.onStartup.addListener(() => PEWPEW_THEMES.showIcon());
chrome.runtime.onInstalled.addListener(() => PEWPEW_THEMES.showIcon());
chrome.storage.onChanged.addListener((changes) => {
  if (changes.theme || changes.appTheme) PEWPEW_THEMES.showIcon();
});
