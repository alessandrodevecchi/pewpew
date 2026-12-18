// The captures the extension offers, shared by the popup and the options page.
// command: the shortcut's name in manifest.json.
const CAPTURES = [
  { mode: "element", command: "capture-element", label: "Capture element" },
  { mode: "area", command: "capture-area", label: "Capture area" },
  { mode: "visible", command: "capture-visible", label: "Capture visible part" },
  { mode: "page", command: "capture-page", label: "Capture full page" },
];

// Chrome writes Mac shortcuts with symbols already (⌥⇧P); other systems get
// "Alt+Shift+P".
async function shortcuts() {
  const all = await chrome.commands.getAll();
  return Object.fromEntries(all.map((c) => [c.name, c.shortcut || ""]));
}
