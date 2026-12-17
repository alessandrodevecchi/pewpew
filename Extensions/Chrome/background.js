// Starts the element picker and hands the captured PNG to the PewPew app through
// Chrome native messaging (host "dev.pewpew.app", installed by
// Scripts/install-chrome-host.sh).
const HOST = "dev.pewpew.app";

async function startPicker(tab) {
  if (!tab?.id) return;
  try {
    await chrome.scripting.executeScript({ target: { tabId: tab.id }, files: ["picker.js"] });
  } catch (e) {
    // chrome:// pages and the Web Store do not allow scripts.
    flag(tab.id, `Cannot pick on this page: ${e.message}`);
  }
}

chrome.action.onClicked.addListener(startPicker);

chrome.commands.onCommand.addListener(async (command, tab) => {
  if (command !== "pick-element") return;
  tab ??= (await chrome.tabs.query({ active: true, currentWindow: true }))[0];
  startPicker(tab);
});

// The picker asks for one screenshot of the visible tab per slice, then sends the
// joined PNG. Chrome allows about two tab screenshots per second.
let lastShot = 0;
chrome.runtime.onMessage.addListener((msg, sender, reply) => {
  if (!sender.tab) return;
  if (msg?.type === "pewpew-shot") {
    shot(sender.tab).then(reply, (e) => {
      flag(sender.tab.id, e.message);
      reply(null);
    });
    return true; // reply is async
  }
  if (msg?.type === "pewpew-send") send(sender.tab, msg.png, msg.action);
  if (msg?.type === "pewpew-error") flag(sender.tab.id, msg.message);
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
    chrome.action.setBadgeText({ tabId: tab.id, text: "" });
  } catch (e) {
    flag(tab.id, e.message);
  }
}

function flag(tabId, message) {
  console.warn("PewPew:", message);
  chrome.action.setBadgeBackgroundColor({ tabId, color: "#d02020" });
  chrome.action.setBadgeText({ tabId, text: "!" });
  chrome.action.setTitle({ tabId, title: `PewPew: ${message}` });
}
