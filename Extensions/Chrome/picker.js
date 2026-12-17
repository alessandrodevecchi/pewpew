// Capture script, injected into the page when the user starts a capture.
// The mode comes from window.__pewpewMode, set by the background just before:
// - "element": hover highlights the element under the pointer. ArrowUp selects the
//   parent, ArrowDown goes back to the child. Click or Enter captures, Esc cancels.
// - "area": drag a rectangle over the page. Esc cancels.
// - "page": captures the whole page at once.
(async () => {
  if (window.__pewpewPicker) return;
  window.__pewpewPicker = true;
  const mode = window.__pewpewMode || "element";

  const settings = await chrome.storage.sync.get({
    hideFloating: true,
    padding: 0,
    scrollContent: true,
    afterCapture: "app",
  });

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

  // Captures the axes `a` in tiles. For each tile the element's own scroll area and the
  // page move so the tile is on screen, as a tab screenshot shows only what is on
  // screen. With an element, fixed and sticky elements outside it are hidden; an area
  // (el null) is captured as it is.
  async function stitch(a, el) {
    const start = { x: scrollX, y: scrollY, ex: el?.scrollLeft, ey: el?.scrollTop };
    const tiled = a.x.length > innerWidth || a.y.length > innerHeight || a.x.inner || a.y.inner;
    const hidden = [];
    let canvas, ctx, scale, out;
    try {
      if (el && settings.hideFloating) hideFloating(el, tiled, hidden);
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
            throw new Error("the capture could not be scrolled into view");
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
      if (el) {
        el.scrollLeft = start.ex;
        el.scrollTop = start.ey;
      }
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

  const accent = "#ffe600";
  const ink = "#6a12b8";
  const fixed = "position:fixed;pointer-events:none;z-index:2147483647;box-sizing:border-box;";
  const chip =
    `background:${ink};color:${accent};font:600 11px/1.6 ui-monospace,Menlo,monospace;` +
    "padding:1px 6px;border-radius:3px;white-space:nowrap;";

  function makeHint(text) {
    const hint = document.createElement("div");
    hint.style.cssText =
      fixed + chip + "left:50%;bottom:14px;transform:translateX(-50%);padding:4px 10px;";
    hint.textContent = text;
    return hint;
  }

  // The page must not react to the clicks of the capture.
  const swallow = (e) => {
    e.preventDefault();
    e.stopPropagation();
  };
  const swallowed = ["mousedown", "mouseup", "pointerdown", "pointerup", "contextmenu", "click"];

  const done = () => {
    window.__pewpewPicker = false;
  };
  const report = (e) => {
    chrome.runtime.sendMessage({ type: "pewpew-error", message: String(e?.message ?? e) });
  };

  // MARK: Element mode

  function startElement() {
    const box = document.createElement("div");
    const label = document.createElement("div");
    const hint = makeHint("PewPew  ·  ↑ parent  ↓ child  ·  click capture  ·  Esc cancel");
    box.style.cssText =
      fixed +
      `outline:2px solid ${accent};outline-offset:-1px;background:rgba(255,230,0,.14);` +
      "transition:all 60ms ease-out;";
    label.style.cssText = fixed + chip;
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

    function stop() {
      for (const t of swallowed) removeEventListener(t, swallow, true);
      removeEventListener("mousemove", onMove, true);
      removeEventListener("keydown", onKey, true);
      removeEventListener("click", onClick, true);
      removeEventListener("scroll", draw, true);
      box.remove();
      label.remove();
      hint.remove();
    }

    function onKey(e) {
      if (e.key === "Escape") {
        stop();
        done();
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
      if (!el) return done();
      stitch(axes(el), el).catch(report).finally(done);
    }

    for (const t of swallowed) addEventListener(t, swallow, true);
    addEventListener("mousemove", onMove, true);
    addEventListener("keydown", onKey, true);
    addEventListener("click", onClick, true);
    addEventListener("scroll", draw, true);
  }

  // MARK: Area mode

  // A rectangle dragged over the visible part of the page, captured as it is on
  // screen: nothing is hidden.
  function startArea() {
    const shade = document.createElement("div");
    const rect = document.createElement("div");
    const label = document.createElement("div");
    const hint = makeHint("PewPew  ·  drag an area  ·  Esc cancel");
    shade.style.cssText =
      fixed + "inset:0;pointer-events:auto;cursor:crosshair;background:rgba(20,0,40,.28);";
    rect.style.cssText =
      fixed +
      `display:none;outline:2px solid ${accent};outline-offset:-1px;` +
      "box-shadow:0 0 0 100vmax rgba(20,0,40,.28);";
    label.style.cssText = fixed + chip + "display:none;";
    document.documentElement.append(shade, rect, label, hint);

    // Pointer events: the page's mouse events are swallowed, and cancelling pointerdown
    // also suppresses the mouse events that follow it.
    let from = null;
    let area = null;

    function onDown(e) {
      if (e.button !== 0) return;
      from = { x: e.clientX, y: e.clientY };
      shade.style.background = "transparent";
    }
    function onMove(e) {
      if (!from) return;
      const x = Math.max(0, Math.min(from.x, e.clientX));
      const y = Math.max(0, Math.min(from.y, e.clientY));
      const w = Math.min(innerWidth, Math.max(from.x, e.clientX)) - x;
      const h = Math.min(innerHeight, Math.max(from.y, e.clientY)) - y;
      area = { x, y, w, h };
      Object.assign(rect.style, {
        display: "block",
        left: `${x}px`,
        top: `${y}px`,
        width: `${w}px`,
        height: `${h}px`,
      });
      label.textContent = `${Math.round(w)}×${Math.round(h)}`;
      Object.assign(label.style, {
        display: "block",
        left: `${x}px`,
        top: `${y > 22 ? y - 20 : Math.min(y + h + 4, innerHeight - 20)}px`,
      });
    }
    function onUp() {
      if (!from) return;
      from = null;
      stop();
      if (!area || area.w < 4 || area.h < 4) return done();
      const a = {
        pinned: true,
        x: { start: area.x + scrollX, length: area.w, client: area.w, inner: 0 },
        y: { start: area.y + scrollY, length: area.h, client: area.h, inner: 0 },
      };
      // Two frames so the overlay is gone from the screenshot.
      frames()
        .then(() => stitch(a, null))
        .catch(report)
        .finally(done);
    }
    function onKey(e) {
      if (e.key !== "Escape") return;
      e.preventDefault();
      e.stopPropagation();
      stop();
      done();
    }
    function stop() {
      for (const t of swallowed) removeEventListener(t, swallow, true);
      removeEventListener("pointerdown", onDown, true);
      removeEventListener("pointermove", onMove, true);
      removeEventListener("pointerup", onUp, true);
      removeEventListener("keydown", onKey, true);
      shade.remove();
      rect.remove();
      label.remove();
      hint.remove();
    }
    addEventListener("pointerdown", onDown, true);
    addEventListener("pointermove", onMove, true);
    addEventListener("pointerup", onUp, true);
    addEventListener("keydown", onKey, true);
    for (const t of swallowed) addEventListener(t, swallow, true);
  }

  if (mode === "page") {
    const root = document.documentElement;
    stitch(axes(root), root).catch(report).finally(done);
  } else if (mode === "area") {
    startArea();
  } else {
    startElement();
  }
})();
