// The PewPew app's themes, for the popup, the options page and the capture overlay.
// "app" follows the theme chosen in PewPew; the native host reports it.
self.PEWPEW_THEMES ??= (() => {
  const sans = "-apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif";
  const themes = {
    system: {
      label: "System",
      font: sans,
      light: { bg: "#ffffff", text: "#1d1d1f", muted: "#6e6e73", line: "#e5e5ea", hover: "#f2f2f7", ink: "#007aff", onInk: "#ffffff" },
      dark: { bg: "#1e1e1e", text: "#f5f5f7", muted: "#98989d", line: "#3a3a3c", hover: "#2c2c2e", ink: "#0a84ff", onInk: "#ffffff" },
      overlay: { accent: "#007aff", fill: "rgba(0,122,255,.12)", chip: "#1d1d1f", chipText: "#ffffff", dim: "rgba(0,0,0,.25)" },
    },
    nock: {
      label: "Nock",
      font: sans,
      light: { bg: "#f6f6f8", text: "#1d1d1f", muted: "#6e6e73", line: "#dcdce0", hover: "#e9e9ee", ink: "#0063d1", onInk: "#ffffff" },
      dark: { bg: "#232326", text: "#f5f5f7", muted: "#98989d", line: "#3a3a3e", hover: "#303034", ink: "#3b8cff", onInk: "#ffffff" },
      overlay: { accent: "#0063d1", fill: "rgba(0,99,209,.1)", chip: "rgba(30,30,32,.88)", chipText: "#ffffff", dim: "rgba(0,0,0,.2)" },
    },
    quiver: {
      label: "Quiver",
      font: "'New York', 'Iowan Old Style', Georgia, serif",
      light: { bg: "#fffaf2", text: "#291c12", muted: "#7a5a3a", line: "#e3cfb3", hover: "#f5e8d4", ink: "#a33b29", onInk: "#fff6e6" },
      overlay: { accent: "#a33b29", fill: "rgba(163,59,41,.12)", chip: "#291c12", chipText: "#fff6e6", dim: "rgba(41,28,18,.3)" },
    },
    tracer: {
      label: "Tracer",
      font: "ui-monospace, Menlo, monospace",
      light: { bg: "#05120d", text: "#d6ffe8", muted: "#6fbf95", line: "#1f6b4a", hover: "#0b2a1d", ink: "#38ff9c", onInk: "#05120d" },
      overlay: { accent: "#38ff9c", fill: "rgba(56,255,156,.12)", chip: "#05120d", chipText: "#38ff9c", dim: "rgba(2,12,8,.4)" },
    },
    pewpew: {
      label: "PewPew",
      font: `ui-rounded, ${sans}`,
      light: { bg: "#12021f", text: "#fff2a8", muted: "#c9a6ef", line: "#3b1a5c", hover: "#2a0d45", ink: "#ffe600", onInk: "#12021f" },
      overlay: { accent: "#ffe600", fill: "rgba(255,230,0,.14)", chip: "#6a12b8", chipText: "#ffe600", dim: "rgba(20,0,40,.28)" },
    },
  };

  // The chosen theme name: the extension's own choice, or the app's last reported theme.
  async function current() {
    const { theme } = await chrome.storage.sync.get({ theme: "app" });
    if (themes[theme]) return theme;
    const { appTheme } = await chrome.storage.local.get({ appTheme: "pewpew" });
    return themes[appTheme] ? appTheme : "pewpew";
  }

  // Remembers the theme the app reports in a host reply.
  async function remember(reply) {
    if (reply?.theme && themes[reply.theme]) await chrome.storage.local.set({ appTheme: reply.theme });
  }

  // Colors as CSS variables on the page. Themes without a dark look keep one look.
  function apply(name) {
    const t = themes[name] ?? themes.pewpew;
    const dark = matchMedia("(prefers-color-scheme: dark)").matches && t.dark;
    const colors = dark ? t.dark : t.light;
    const root = document.documentElement;
    for (const [key, value] of Object.entries(colors)) root.style.setProperty(`--${key}`, value);
    root.style.setProperty("--font", t.font);
    root.style.colorScheme = dark || ["tracer", "pewpew"].includes(name) ? "dark" : "light";
    root.dataset.theme = name;
  }

  // Applies the stored theme at once, then asks the app whether its theme changed.
  async function start() {
    apply(await current());
    const { theme } = await chrome.storage.sync.get({ theme: "app" });
    if (theme !== "app" || !chrome.runtime.sendNativeMessage) return;
    try {
      await remember(await chrome.runtime.sendNativeMessage("dev.pewpew.app", { type: "ping" }));
      apply(await current());
    } catch {
      // PewPew is not reachable: the last known theme stays.
    }
  }

  // The toolbar button shows the theme's icon (icons/ is written by
  // `PewPew --extension-icons Extensions/Chrome/icons`).
  async function showIcon() {
    const name = await current();
    await chrome.action?.setIcon({ path: { 16: `icons/${name}-16.png`, 32: `icons/${name}-32.png` } });
  }

  return { themes, current, remember, apply, start, showIcon };
})();
