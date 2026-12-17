// Element picker, injected into the page when the user starts a capture.
// Hover highlights the element under the pointer. ArrowUp selects the parent,
// ArrowDown goes back to the child. Click or Enter captures, Esc cancels.
(async () => {
  if (window.__pewpewPicker) return;
  window.__pewpewPicker = true;

  const settings = await chrome.storage.sync.get({
    hideFloating: true,
    padding: 0,
    scrollContent: true,
    afterCapture: "app",
  });

  const accent = "#ffe600";
  const ink = "#6a12b8";
  const box = document.createElement("div");
  const label = document.createElement("div");
  const hint = document.createElement("div");
  const fixed = "position:fixed;pointer-events:none;z-index:2147483647;box-sizing:border-box;";
  box.style.cssText =
    fixed +
    `outline:2px solid ${accent};outline-offset:-1px;background:rgba(255,230,0,.14);` +
    "transition:all 60ms ease-out;";
  const chip =
    `background:${ink};color:${accent};font:600 11px/1.6 ui-monospace,Menlo,monospace;` +
    "padding:1px 6px;border-radius:3px;white-space:nowrap;";
  label.style.cssText = fixed + chip;
  hint.style.cssText =
    fixed + chip + "left:50%;bottom:14px;transform:translateX(-50%);padding:4px 10px;";
  hint.textContent = "PewPew  ·  ↑ parent  ↓ child  ·  click capture  ·  Esc cancel";
  document.documentElement.append(box, label, hint);

  let hovered = null; // element under the pointer
  let current = null; // element that will be captured
  const children = []; // stack for ArrowDown

  function describe(el) {
    const tag = el.tagName.toLowerCase();
    const id = el.id ? `#${el.id}` : "";
    const cls =
      typeof el.className === "string" && el.className.trim()
        ? "." + el.className.trim().split(/\s+/).slice(0, 2).join(".")
        : "";
    const { width, height } = captureSize(el);
    const scroll = scrollsInside(el) ? "  ↕ full content" : "";
    return `${tag}${id}${cls}  ${Math.round(width)}×${Math.round(height)}${scroll}`;
  }

  function draw() {
    if (!current) return;
    const r = current.getBoundingClientRect();
    Object.assign(box.style, {
      left: `${r.left}px`,
      top: `${r.top}px`,
      width: `${r.width}px`,
      height: `${r.height}px`,
    });
    label.textContent = describe(current);
    const top = r.top > 22 ? r.top - 20 : Math.min(r.bottom + 4, innerHeight - 20);
    Object.assign(label.style, { left: `${Math.max(r.left, 4)}px`, top: `${Math.max(top, 2)}px` });
  }

  function onMove(e) {
    const el = document.elementFromPoint(e.clientX, e.clientY);
    if (!el || el === hovered) return;
    hovered = el;
    current = el;
    children.length = 0;
    draw();
  }

  // The page must not react to the click that picks the element.
  const swallow = (e) => {
    e.preventDefault();
    e.stopPropagation();
  };
  const swallowed = ["mousedown", "mouseup", "pointerdown", "pointerup", "contextmenu"];

  function stop() {
    for (const t of swallowed) removeEventListener(t, swallow, true);
    removeEventListener("mousemove", onMove, true);
    removeEventListener("keydown", onKey, true);
    removeEventListener("click", onClick, true);
    removeEventListener("scroll", draw, true);
    box.remove();
    label.remove();
    hint.remove();
    window.__pewpewPicker = false;
  }

  function onKey(e) {
    if (e.key === "Escape") {
      stop();
    } else if (
      e.key === "ArrowUp" &&
      current?.parentElement &&
      current !== document.documentElement
    ) {
      children.push(current);
      current = current.parentElement;
      draw();
    } else if (e.key === "ArrowDown" && children.length) {
      current = children.pop();
      draw();
    } else if (e.key === "Enter" && current) {
      capture();
    } else {
      return;
    }
    e.preventDefault();
    e.stopPropagation();
  }

  function onClick(e) {
    e.preventDefault();
    e.stopPropagation();
    capture();
  }

  function capture() {
    const el = current;
    stop();
    if (!el) return;
    stitch(el).catch((e) =>
      chrome.runtime.sendMessage({ type: "pewpew-error", message: String(e) }),
    );
  }

  // MARK: Geometry

  const isPage = (el) => el === document.documentElement || el === document.body;

  // An element with its own scrollbar, captured with all of its content.
  function scrollsInside(el) {
    if (!settings.scrollContent || isPage(el)) return false;
    const s = getComputedStyle(el);
    const y = /(auto|scroll|overlay)/.test(s.overflowY) && el.scrollHeight > el.clientHeight + 1;
    const x = /(auto|scroll|overlay)/.test(s.overflowX) && el.scrollWidth > el.clientWidth + 1;
    return x || y;
  }

  function isPinned(el) {
    for (let n = el; n && n !== document.documentElement; n = n.parentElement) {
      if (getComputedStyle(n).position === "fixed") return true;
    }
    return false;
  }

  // What is captured, per axis, in page coordinates:
  // start: page position of the first captured pixel; length: captured length;
  // client: visible length of the element's own scroll area (= length when it has none);
  // inner: how far the element itself scrolls (0 when it has none).
  function axes(el) {
    const r = el.getBoundingClientRect();
    if (isPage(el)) {
      const root = document.scrollingElement || document.documentElement;
      return {
        x: { start: 0, length: root.scrollWidth, client: root.scrollWidth, inner: 0 },
        y: { start: 0, length: root.scrollHeight, client: root.scrollHeight, inner: 0 },
      };
    }
    if (scrollsInside(el)) {
      return {
        x: {
          start: r.left + scrollX + el.clientLeft,
          length: el.scrollWidth,
          client: el.clientWidth,
          inner: el.scrollWidth - el.clientWidth,
        },
        y: {
          start: r.top + scrollY + el.clientTop,
          length: el.scrollHeight,
          client: el.clientHeight,
          inner: el.scrollHeight - el.clientHeight,
        },
        pinned: isPinned(el),
      };
    }
    if (isPinned(el)) {
      // Inside a fixed panel, such as a dialog: the page scroll does not move it, so it
      // is captured as it is on screen.
      const x0 = Math.max(0, r.left),
        y0 = Math.max(0, r.top);
      const w = Math.min(innerWidth, r.right) - x0,
        h = Math.min(innerHeight, r.bottom) - y0;
      return {
        pinned: true,
        x: { start: x0 + scrollX, length: w, client: w, inner: 0 },
        y: { start: y0 + scrollY, length: h, client: h, inner: 0 },
      };
    }
    const pad = Number(settings.padding) || 0;
    const root = document.scrollingElement || document.documentElement;
    const x0 = Math.max(0, r.left + scrollX - pad);
    const y0 = Math.max(0, r.top + scrollY - pad);
    const x1 = Math.min(root.scrollWidth, r.right + scrollX + pad);
    const y1 = Math.min(root.scrollHeight, r.bottom + scrollY + pad);
    return {
      x: { start: x0, length: x1 - x0, client: x1 - x0, inner: 0 },
      y: { start: y0, length: y1 - y0, client: y1 - y0, inner: 0 },
    };
  }

  function captureSize(el) {
    const a = axes(el);
    return { width: a.x.length, height: a.y.length };
  }

  // MARK: Capture

  const frames = () => new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r)));
  const loadImage = (src) =>
    new Promise((ok, fail) => {
      const img = new Image();
      img.onload = () => ok(img);
      img.onerror = () => fail(new Error("the tab screenshot could not be read"));
      img.src = src;
    });

  // Content at `offset` along one axis: the element's own scroll area moves first, as
  // far as it goes, then the page. Returns the page position of that content.
  function pagePoint(axis, offset) {
    return axis.start + (offset - Math.min(offset, axis.inner));
  }

  // Captures the element in tiles. For each tile the element's own scroll area and the
  // page move so the tile is on screen, as a tab screenshot shows only what is on
  // screen. Fixed and sticky elements outside the picked one are hidden.
  async function stitch(el) {
    const start = { x: scrollX, y: scrollY, ex: el.scrollLeft, ey: el.scrollTop };
    const a = axes(el);
    const tiled = a.x.length > innerWidth || a.y.length > innerHeight || a.x.inner || a.y.inner;
    const hidden = [];
    let canvas, ctx, scale, out;
    try {
      if (settings.hideFloating) hideFloating(el, tiled, hidden);
      for (let y = 0; y < a.y.length - 0.5;) {
        let rowHeight = 0;
        for (let x = 0; x < a.x.length - 0.5;) {
          if (a.x.inner) el.scrollLeft = Math.min(x, a.x.inner);
          if (a.y.inner) el.scrollTop = Math.min(y, a.y.inner);
          if (!a.pinned) scrollTo(pagePoint(a.x, x), pagePoint(a.y, y));
          await frames();
          // Where the tile is now on screen and how much of it is visible.
          const atX = pagePoint(a.x, x) - scrollX;
          const atY = pagePoint(a.y, y) - scrollY;
          const w = Math.min(
            a.x.length - x,
            a.x.client - (x - Math.min(x, a.x.inner)),
            innerWidth - atX,
          );
          const h = Math.min(
            a.y.length - y,
            a.y.client - (y - Math.min(y, a.y.inner)),
            innerHeight - atY,
          );
          if (w <= 0 || h <= 0 || atX < 0 || atY < 0) {
            throw new Error("the element could not be scrolled into view");
          }
          const shot = await loadImage(await chrome.runtime.sendMessage({ type: "pewpew-shot" }));
          if (!canvas) {
            scale = shot.width / innerWidth; // screen pixels per CSS pixel, zoom included
            out = fitCanvas(a.x.length * scale, a.y.length * scale);
            canvas = document.createElement("canvas");
            canvas.width = Math.round(a.x.length * scale * out);
            canvas.height = Math.round(a.y.length * scale * out);
            ctx = canvas.getContext("2d");
          }
          const s = scale;
          const o = scale * out;
          ctx.drawImage(shot, atX * s, atY * s, w * s, h * s, x * o, y * o, w * o, h * o);
          x += w;
          rowHeight = h;
        }
        y += rowHeight;
      }
    } finally {
      for (const [node, value, priority] of hidden) {
        node.style.setProperty("visibility", value, priority);
      }
      el.scrollLeft = start.ex;
      el.scrollTop = start.ey;
      scrollTo(start.x, start.y);
    }
    const png = canvas.toDataURL("image/png").split(",")[1];
    chrome.runtime.sendMessage({ type: "pewpew-send", png, action: settings.afterCapture });
  }

  // Chrome refuses canvases over 32767 pixels on a side or about 268 million pixels:
  // very long captures are scaled down to fit.
  function fitCanvas(w, h) {
    return Math.min(1, 32767 / w, 32767 / h, Math.sqrt(268e6 / (w * h)));
  }

  // Fixed elements are always hidden. Sticky ones outside the picked element are too;
  // sticky ones inside it only when the capture takes several tiles, where they would
  // repeat on each tile.
  function hideFloating(target, tiled, hidden) {
    for (const node of document.querySelectorAll("body *")) {
      if (node.contains(target)) continue;
      const pos = getComputedStyle(node).position;
      const inside = target.contains(node);
      if (pos === "fixed" || (pos === "sticky" && (!inside || tiled))) {
        const style = node.style;
        hidden.push([
          node,
          style.getPropertyValue("visibility"),
          style.getPropertyPriority("visibility"),
        ]);
        style.setProperty("visibility", "hidden", "important");
      }
    }
  }

  for (const t of swallowed) addEventListener(t, swallow, true);
  addEventListener("mousemove", onMove, true);
  addEventListener("keydown", onKey, true);
  addEventListener("click", onClick, true);
  addEventListener("scroll", draw, true);
})();
