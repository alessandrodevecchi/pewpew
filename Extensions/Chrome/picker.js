// Capture script, injected into the page when the user starts a capture.
// The mode comes from window.__pewpewMode, set by the background just before:
// - "element": hover highlights the element under the pointer. ArrowUp selects the
//   parent, ArrowDown goes back to the child. Click or Enter captures, Esc cancels.
// - "area": drag a rectangle. The wheel, or the pointer at an edge, scrolls while
//   dragging. Esc cancels.
// - "page": captures the whole page at once.
// While a capture scrolls, a click stops it and keeps what is captured so far; Esc
// cancels it.
// Element mode also runs in the embedded pages the extension may open (iframes of
// sites the user allowed): each frame highlights what is under the pointer in it, and
// a frame asks its parent where it sits in the tab before a capture.
(async () => {
  if (window.__pewpewPicker) return;
  window.__pewpewPicker = true;
  const mode = window.__pewpewMode || "element";
  window.__pewpewActive = mode;
  const isTop = window === window.top;

  const settings = await chrome.storage.sync.get({
    hideFloating: true,
    padding: 0,
    scrollContent: true,
    afterCapture: "app",
    maxLength: 10000,
  });

  // MARK: Geometry

  const isPage = (el) => el === document.documentElement || el === document.body;
  const root = () => document.scrollingElement || document.documentElement;

  // An element with its own scrollbar and content hidden behind it.
  function scrolls(el) {
    const s = getComputedStyle(el);
    const y = /(auto|scroll|overlay)/.test(s.overflowY) && el.scrollHeight > el.clientHeight + 1;
    const x = /(auto|scroll|overlay)/.test(s.overflowX) && el.scrollWidth > el.clientWidth + 1;
    return x || y;
  }

  // An element captured with all of its content.
  function scrollsInside(el) {
    return settings.scrollContent && !isPage(el) && scrolls(el);
  }

  // The element that scrolls the page's content, or null when the document does.
  // Some sites, such as LinkedIn, keep the document still and scroll a large element
  // inside it instead.
  function mainScroller() {
    if (root().scrollHeight > innerHeight + 1) return null;
    let best = null;
    let bestArea = innerWidth * innerHeight * 0.3;
    for (const el of [document.body, ...document.body.querySelectorAll("*")]) {
      if (el.scrollHeight <= el.clientHeight + 1 || !scrolls(el)) continue;
      const r = el.getBoundingClientRect();
      const w = Math.min(r.right, innerWidth) - Math.max(r.left, 0);
      const h = Math.min(r.bottom, innerHeight) - Math.max(r.top, 0);
      if (w > 0 && h > 0 && w * h > bestArea) {
        best = el;
        bestArea = w * h;
      }
    }
    return best;
  }

  function isPinned(el) {
    for (let n = el; n && n !== document.documentElement; n = n.parentElement) {
      if (getComputedStyle(n).position === "fixed") return true;
    }
    return false;
  }

  // What is captured, per axis:
  // start: page position of the element's visible area (or of the first pixel);
  // origin: content offset, inside the element's own scroll area, of the first pixel;
  // length: captured length;
  // client: visible length of the element's own scroll area (= length when it has none);
  // inner: how far the element itself scrolls (0 when it has none).
  // pinned: the page scroll does not move it, so the page is not scrolled.

  // The content of a scrolling element, from `from` (content offset) and `size` long.
  function contentAxes(el, from = { x: 0, y: 0 }, size = null) {
    const r = el.getBoundingClientRect();
    return {
      x: {
        start: r.left + scrollX + el.clientLeft,
        origin: from.x,
        length: size ? size.w : el.scrollWidth,
        client: el.clientWidth,
        inner: el.scrollWidth - el.clientWidth,
      },
      y: {
        start: r.top + scrollY + el.clientTop,
        origin: from.y,
        length: size ? size.h : el.scrollHeight,
        client: el.clientHeight,
        inner: el.scrollHeight - el.clientHeight,
      },
      pinned: isPinned(el),
    };
  }

  // A plain rectangle in page coordinates.
  function boxAxes(x, y, w, h, pinned = false) {
    return {
      pinned,
      x: { start: x, origin: 0, length: w, client: w, inner: 0 },
      y: { start: y, origin: 0, length: h, client: h, inner: 0 },
    };
  }

  function axes(el) {
    const r = el.getBoundingClientRect();
    if (isPage(el)) {
      return boxAxes(0, 0, root().scrollWidth, root().scrollHeight);
    }
    if (scrollsInside(el)) return contentAxes(el);
    if (isPinned(el)) {
      // Inside a fixed panel, such as a dialog: captured as it is on screen.
      const x0 = Math.max(0, r.left);
      const y0 = Math.max(0, r.top);
      const w = Math.min(innerWidth, r.right) - x0;
      const h = Math.min(innerHeight, r.bottom) - y0;
      return boxAxes(x0 + scrollX, y0 + scrollY, w, h, true);
    }
    const pad = Number(settings.padding) || 0;
    const x0 = Math.max(0, r.left + scrollX - pad);
    const y0 = Math.max(0, r.top + scrollY - pad);
    const x1 = Math.min(root().scrollWidth, r.right + scrollX + pad);
    const y1 = Math.min(root().scrollHeight, r.bottom + scrollY + pad);
    return boxAxes(x0, y0, x1 - x0, y1 - y0);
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

  class Cancelled extends Error {}

  // MARK: Frames

  // Where this frame's viewport sits in the tab, in CSS pixels: x, y of its top left
  // corner, clip (the part of the tab that shows it) and the tab's width. The top frame
  // answers at once; an embedded frame asks its parent, which asks its own. Each parent
  // first scrolls the frame into view, until restoreParents() puts the scroll back.
  function frameOffset() {
    if (isTop) {
      return Promise.resolve({
        x: 0,
        y: 0,
        clip: { x0: 0, y0: 0, x1: innerWidth, y1: innerHeight },
        tabWidth: innerWidth,
      });
    }
    return new Promise((ok, fail) => {
      const id = Math.random().toString(36).slice(2);
      const timer = setTimeout(() => {
        removeEventListener("message", onReply);
        fail(new Error("the embedded page's position in the tab is unknown"));
      }, 1500);
      function onReply(e) {
        if (e.source !== window.parent || e.data?.pewpew !== "offset-reply" || e.data.id !== id) return;
        clearTimeout(timer);
        removeEventListener("message", onReply);
        ok(e.data.offset);
      }
      addEventListener("message", onReply);
      window.parent.postMessage({ pewpew: "offset", id }, "*");
    });
  }

  function restoreParents() {
    if (!isTop) window.parent.postMessage({ pewpew: "restore" }, "*");
  }

  // Answers the frames embedded in this one, for as long as the page lives: the
  // pickers of the parents stop before a frame starts its capture.
  if (!window.__pewpewRelay) {
    window.__pewpewRelay = true;
    let saved = null; // scroll position before a frame was scrolled into view
    addEventListener("message", async (e) => {
      const frame = [...document.querySelectorAll("iframe, frame")].find((f) => f.contentWindow === e.source);
      if (!frame) return;
      if (e.data?.pewpew === "restore") {
        if (saved) scrollTo({ left: saved.x, top: saved.y, behavior: "instant" });
        saved = null;
        restoreParents();
        return;
      }
      if (e.data?.pewpew !== "offset") return;
      let r = frame.getBoundingClientRect();
      if (r.top < 0 || r.left < 0 || r.bottom > innerHeight || r.right > innerWidth) {
        saved ??= { x: scrollX, y: scrollY };
        frame.scrollIntoView({ block: r.height > innerHeight ? "start" : "nearest", inline: "nearest", behavior: "instant" });
        r = frame.getBoundingClientRect();
      }
      const st = getComputedStyle(frame);
      const left = r.left + frame.clientLeft + parseFloat(st.paddingLeft);
      const top = r.top + frame.clientTop + parseFloat(st.paddingTop);
      const width = frame.clientWidth - parseFloat(st.paddingLeft) - parseFloat(st.paddingRight);
      const height = frame.clientHeight - parseFloat(st.paddingTop) - parseFloat(st.paddingBottom);
      try {
        const mine = await frameOffset();
        const x = mine.x + left;
        const y = mine.y + top;
        const clip = {
          x0: Math.max(mine.clip.x0, x),
          y0: Math.max(mine.clip.y0, y),
          x1: Math.min(mine.clip.x1, x + width),
          y1: Math.min(mine.clip.y1, y + height),
        };
        const offset = { x, y, clip, tabWidth: mine.tabWidth };
        e.source.postMessage({ pewpew: "offset-reply", id: e.data.id, offset }, "*");
      } catch {
        // The parent did not answer: the frame's own request times out.
      }
    });
  }

  // Content at `offset` along one axis: the element's own scroll area moves first, as
  // far as it goes, then the page. Returns the page position of that content.
  function pagePoint(axis, offset) {
    const c = axis.origin + offset;
    return axis.start + (c - Math.min(c, axis.inner));
  }

  // Visible length, from `offset`, of the element's own scroll area once scrolled.
  function visibleIn(axis, offset) {
    const c = axis.origin + offset;
    return axis.client - (c - Math.min(c, axis.inner));
  }

  // Captures the axes `a` in tiles. For each tile the element's own scroll area and the
  // page move so the tile is on screen, as a tab screenshot shows only what is on
  // screen. With `el`, fixed and sticky elements outside it are hidden (sticky ones
  // inside it too when it takes several tiles). `grow`, when given, returns the current
  // height: pages that load more content while scrolling are followed, up to the
  // maximum length.
  async function stitch(a, el, grow = null) {
    const max = Number(settings.maxLength) || Infinity;
    a.x.length = Math.min(a.x.length, max);
    a.y.length = Math.min(a.y.length, max);
    const start = { x: scrollX, y: scrollY, ex: el?.scrollLeft, ey: el?.scrollTop };
    // The part of this frame's viewport the tab shows: all of it in the top frame.
    const at = await frameOffset();
    const vx0 = Math.max(0, at.clip.x0 - at.x);
    const vy0 = Math.max(0, at.clip.y0 - at.y);
    const vx1 = Math.min(innerWidth, at.clip.x1 - at.x);
    const vy1 = Math.min(innerHeight, at.clip.y1 - at.y);
    const tiled = a.x.length > vx1 - vx0 || a.y.length > vy1 - vy0 || a.x.inner || a.y.inner;
    const hidden = [];
    let canvas, ctx, scale, out;
    let stopped = false;
    let cancelled = false;
    const onPress = (e) => {
      swallow(e);
      if (e.type === "pointerdown") stopped = true;
    };
    const onKey = (e) => {
      if (e.key !== "Escape") return;
      swallow(e);
      cancelled = true;
    };
    const pressed = ["pointerdown", "mousedown", "mouseup", "click"];
    for (const t of pressed) addEventListener(t, onPress, true);
    addEventListener("keydown", onKey, true);
    // The toolbar menu or shortcut, used again, stops like a click.
    window.__pewpewStop = () => {
      stopped = true;
    };
    let y = 0;
    try {
      if (el && settings.hideFloating) hideFloating(el, tiled, hidden);
      while (y < a.y.length - 0.5 && !(stopped && y > 0)) {
        let rowHeight = 0;
        for (let x = 0; x < a.x.length - 0.5;) {
          if (cancelled) throw new Cancelled();
          if (a.x.inner) el.scrollLeft = Math.min(a.x.origin + x, a.x.inner);
          if (a.y.inner) el.scrollTop = Math.min(a.y.origin + y, a.y.inner);
          if (!a.pinned) scrollTo(pagePoint(a.x, x) - vx0, pagePoint(a.y, y) - vy0);
          await frames();
          // Where the tile is now on screen and how much of it is visible.
          const atX = pagePoint(a.x, x) - scrollX;
          const atY = pagePoint(a.y, y) - scrollY;
          const w = Math.min(a.x.length - x, visibleIn(a.x, x), vx1 - atX);
          const h = Math.min(a.y.length - y, visibleIn(a.y, y), vy1 - atY);
          if (w <= 0 || h <= 0 || atX < vx0 - 0.5 || atY < vy0 - 0.5) {
            throw new Error("the capture could not be scrolled into view");
          }
          const progress = Math.round((100 * y) / a.y.length);
          const data = await chrome.runtime.sendMessage({ type: "pewpew-shot", progress });
          if (cancelled) throw new Cancelled();
          const shot = await loadImage(data);
          if (!canvas) {
            scale = shot.width / at.tabWidth; // screen pixels per CSS pixel, zoom included
            out = fitCanvas(a.x.length * scale, a.y.length * scale);
            canvas = document.createElement("canvas");
            canvas.width = Math.round(a.x.length * scale * out);
            canvas.height = Math.round(a.y.length * scale * out);
            ctx = canvas.getContext("2d");
          }
          const s = scale;
          const o = scale * out;
          ctx.drawImage(shot, (at.x + atX) * s, (at.y + atY) * s, w * s, h * s, x * o, y * o, w * o, h * o);
          x += w;
          rowHeight = h;
        }
        y += rowHeight;
        if (grow && y >= a.y.length - 0.5) {
          // At the bottom, pages that load more content usually start now: wait up to a
          // second for it, then extend the capture and its canvas.
          let height = Math.min(grow(), max);
          for (let i = 0; i < 10 && height <= a.y.length + 0.5 && !stopped && !cancelled; i++) {
            await new Promise((r) => setTimeout(r, 100));
            height = Math.min(grow(), max);
          }
          if (height > a.y.length + 0.5 && !stopped && !cancelled) {
            canvas = grown(canvas, Math.round(height * scale * out));
            ctx = canvas.getContext("2d");
            // Stops at Chrome's canvas limit.
            a.y.length = Math.min(height, canvas.height / (scale * out));
            // A scrolling element scrolls further; the document's box gets taller.
            if (a.y.inner) a.y.inner = el.scrollHeight - el.clientHeight;
            else a.y.client = a.y.length;
          }
        }
      }
    } catch (e) {
      if (!(e instanceof Cancelled)) throw e;
      chrome.runtime.sendMessage({ type: "pewpew-cancel" });
      return;
    } finally {
      restoreParents();
      for (const t of pressed) removeEventListener(t, onPress, true);
      removeEventListener("keydown", onKey, true);
      for (const [node, value, priority] of hidden) {
        node.style.setProperty("visibility", value, priority);
      }
      if (el) {
        el.scrollLeft = start.ex;
        el.scrollTop = start.ey;
      }
      scrollTo(start.x, start.y);
    }
    // Stopped by a click: keep the rows captured so far.
    if (y < a.y.length - 0.5) {
      const part = document.createElement("canvas");
      part.width = canvas.width;
      part.height = Math.round(y * scale * out);
      part.getContext("2d").drawImage(canvas, 0, 0);
      canvas = part;
    }
    const png = canvas.toDataURL("image/png").split(",")[1];
    chrome.runtime.sendMessage({ type: "pewpew-send", png, action: settings.afterCapture });
  }

  // A taller copy of `canvas`. The scale chosen for the first height is kept, so the
  // height stops at Chrome's canvas limit.
  function grown(canvas, height) {
    const next = document.createElement("canvas");
    next.width = canvas.width;
    next.height = Math.min(height, 32767, Math.floor(268e6 / canvas.width));
    next.getContext("2d").drawImage(canvas, 0, 0);
    return next;
  }

  // Chrome refuses canvases over 32767 pixels on a side or about 268 million pixels:
  // very long captures are scaled down to fit.
  function fitCanvas(w, h) {
    return Math.min(1, 32767 / w, 32767 / h, Math.sqrt(268e6 / (w * h)));
  }

  // Fixed elements are always hidden. Sticky ones outside the target are too; sticky
  // ones inside it only when the capture takes several tiles, where they would repeat
  // on each tile.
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

  // MARK: Overlay

  // Colors of the theme: the extension's choice or the app's (themes.js).
  const themes = self.PEWPEW_THEMES;
  const theme = themes ? themes.themes[await themes.current()] : null;
  const look = theme?.overlay ?? {
    accent: "#ffe600",
    fill: "rgba(255,230,0,.14)",
    chip: "#6a12b8",
    chipText: "#ffe600",
    dim: "rgba(20,0,40,.28)",
  };
  const accent = look.accent;
  const fixed = "position:fixed;pointer-events:none;z-index:2147483647;box-sizing:border-box;";
  const chip =
    `background:${look.chip};color:${look.chipText};font:600 11px/1.6 ${theme?.font ?? "ui-monospace,Menlo,monospace"};` +
    "padding:1px 6px;border-radius:3px;white-space:nowrap;";

  function makeHint(text) {
    const hint = document.createElement("div");
    hint.style.cssText =
      fixed + chip + "left:50%;bottom:14px;transform:translateX(-50%);padding:4px 10px;";
    hint.textContent = text;
    return hint;
  }

  // The page must not react to the clicks of the capture.
  function swallow(e) {
    e.preventDefault();
    e.stopPropagation();
  }
  const swallowed = ["mousedown", "mouseup", "pointerdown", "pointerup", "contextmenu", "click"];

  const done = () => {
    window.__pewpewPicker = false;
    window.__pewpewActive = null;
    window.__pewpewStop = null;
  };
  // Stops the pickers in every frame of the tab, this one included.
  const stopAll = () => chrome.runtime.sendMessage({ type: "pewpew-stop-all" });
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
      `outline:2px solid ${accent};outline-offset:-1px;background:${look.fill};` +
      "transition:all 60ms ease-out;";
    label.style.cssText = fixed + chip;
    // One hint for the tab, from the top frame.
    document.documentElement.append(box, label, ...(isTop ? [hint] : []));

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
      // An embedded page of another site, which the picker cannot enter yet.
      const sealed = /^i?frame$/i.test(current.tagName) && !current.contentDocument;
      label.textContent = describe(current) + (sealed ? "  ·  to pick inside, allow its site in the PewPew menu" : "");
      const top = r.top > 22 ? r.top - 20 : Math.min(r.bottom + 4, innerHeight - 20);
      Object.assign(label.style, { left: `${Math.max(r.left, 4)}px`, top: `${Math.max(top, 2)}px` });
    }

    // The pointer is in an embedded frame: its picker highlights, this one hides.
    function hide() {
      hovered = current = null;
      children.length = 0;
      box.style.width = box.style.height = "0px";
      label.textContent = "";
      label.style.left = "-9999px";
    }
    // The embedded frame the pointer is in, which gets the keys: they reach the page
    // that has the focus, usually the top one.
    let inside = null;
    function onInside(e) {
      if (e.data?.pewpew === "key" && e.source === window.parent) {
        handleKey(e.data.key);
        return;
      }
      if (e.data?.pewpew !== "inside" || ![...childWindows()].includes(e.source)) return;
      hide();
      inside = e.source;
      if (!isTop) window.parent.postMessage({ pewpew: "inside" }, "*");
    }
    function* childWindows() {
      for (let i = 0; i < window.frames.length; i++) yield window.frames[i];
    }

    function onMove(e) {
      if (!isTop && !hovered) window.parent.postMessage({ pewpew: "inside" }, "*");
      inside = null;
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
      removeEventListener("message", onInside);
      document.documentElement.removeEventListener("mouseleave", hide);
      box.remove();
      label.remove();
      hint.remove();
    }
    window.__pewpewStop = () => {
      stop();
      done();
    };

    function onKey(e) {
      if (handleKey(e.key)) {
        e.preventDefault();
        e.stopPropagation();
      }
    }

    // Returns whether the key belongs to the picker.
    function handleKey(key) {
      if (!["Escape", "ArrowUp", "ArrowDown", "Enter"].includes(key)) return false;
      if (key === "Escape") {
        stopAll();
      } else if (!current && inside) {
        inside.postMessage({ pewpew: "key", key }, "*");
      } else if (
        key === "ArrowUp" &&
        current?.parentElement &&
        current !== document.documentElement
      ) {
        children.push(current);
        current = current.parentElement;
        draw();
      } else if (key === "ArrowDown" && children.length) {
        current = children.pop();
        draw();
      } else if (key === "Enter" && current) {
        capture();
      }
      return true;
    }

    function onClick(e) {
      e.preventDefault();
      e.stopPropagation();
      capture();
    }

    async function capture() {
      const el = current;
      stop();
      if (!el) return done();
      window.__pewpewStop = null;
      // The other frames remove their highlight before the screenshots.
      await stopAll().catch(() => {});
      window.__pewpewPicker = true;
      window.__pewpewActive = mode;
      stitch(axes(el), el).catch(report).finally(done);
    }

    for (const t of swallowed) addEventListener(t, swallow, true);
    addEventListener("mousemove", onMove, true);
    addEventListener("keydown", onKey, true);
    addEventListener("click", onClick, true);
    addEventListener("scroll", draw, true);
    addEventListener("message", onInside);
    if (!isTop) document.documentElement.addEventListener("mouseleave", hide);
  }

  // MARK: Area mode

  // A rectangle dragged over the page. It can grow past the window: the wheel scrolls
  // while dragging, and so does the pointer held at an edge. The scroll happens in the
  // scrolling element under the pointer, or in the page.
  function startArea() {
    const shade = document.createElement("div");
    const rect = document.createElement("div");
    const label = document.createElement("div");
    const hint = makeHint("PewPew  ·  drag an area, scroll to extend it  ·  Esc cancel");
    const dim = look.dim;
    shade.style.cssText = fixed + `inset:0;pointer-events:auto;cursor:crosshair;background:${dim};`;
    rect.style.cssText =
      fixed +
      `display:none;outline:2px solid ${accent};outline-offset:-1px;` +
      `box-shadow:0 0 0 100vmax ${dim};`;
    label.style.cssText = fixed + chip + "display:none;";
    const ours = [shade, rect, label, hint];
    document.documentElement.append(...ours);

    let scroller = null; // element scrolled while dragging; null for the page
    let from = null; // drag start, in the scroller's content coordinates
    let pointer = null; // last pointer position, in window coordinates
    let area = null; // { x, y, w, h } in the scroller's content coordinates
    let edgeLoop = 0;

    // The scrolling element under a window point, or null for the page.
    function scrollerAt(x, y) {
      for (const node of document.elementsFromPoint(x, y)) {
        if (ours.includes(node)) continue;
        for (let n = node; n && !isPage(n); n = n.parentElement) {
          if (scrolls(n)) return n;
        }
        break;
      }
      return root().scrollHeight > innerHeight + 1 ? null : mainScroller();
    }

    // The scroller's visible area, in window coordinates.
    function view(s) {
      if (!s) return { left: 0, top: 0, right: innerWidth, bottom: innerHeight };
      const r = s.getBoundingClientRect();
      const left = Math.max(0, r.left + s.clientLeft);
      const top = Math.max(0, r.top + s.clientTop);
      return {
        left,
        top,
        right: Math.min(innerWidth, r.left + s.clientLeft + s.clientWidth),
        bottom: Math.min(innerHeight, r.top + s.clientTop + s.clientHeight),
      };
    }

    // Window point to the scroller's content coordinates, and back.
    function toContent(s, p) {
      if (!s) return { x: p.x + scrollX, y: p.y + scrollY };
      const r = s.getBoundingClientRect();
      return {
        x: p.x - r.left - s.clientLeft + s.scrollLeft,
        y: p.y - r.top - s.clientTop + s.scrollTop,
      };
    }
    function toWindow(s, c) {
      if (!s) return { x: c.x - scrollX, y: c.y - scrollY };
      const r = s.getBoundingClientRect();
      return {
        x: c.x + r.left + s.clientLeft - s.scrollLeft,
        y: c.y + r.top + s.clientTop - s.scrollTop,
      };
    }

    function update() {
      if (!from || !pointer) return;
      const v = view(scroller);
      const p = {
        x: Math.max(v.left, Math.min(v.right, pointer.x)),
        y: Math.max(v.top, Math.min(v.bottom, pointer.y)),
      };
      const to = toContent(scroller, p);
      const x = Math.max(0, Math.min(from.x, to.x));
      const y = Math.max(0, Math.min(from.y, to.y));
      area = { x, y, w: Math.max(from.x, to.x) - x, h: Math.max(from.y, to.y) - y };
      // Drawn clipped to the visible area; the label gives the whole size.
      const tl = toWindow(scroller, { x, y });
      const left = Math.max(v.left, tl.x);
      const top = Math.max(v.top, tl.y);
      const right = Math.min(v.right, tl.x + area.w);
      const bottom = Math.min(v.bottom, tl.y + area.h);
      Object.assign(rect.style, {
        display: "block",
        left: `${left}px`,
        top: `${top}px`,
        width: `${Math.max(0, right - left)}px`,
        height: `${Math.max(0, bottom - top)}px`,
      });
      label.textContent = `${Math.round(area.w)}×${Math.round(area.h)}`;
      Object.assign(label.style, {
        display: "block",
        left: `${left}px`,
        top: `${top > 22 ? top - 20 : Math.min(bottom + 4, innerHeight - 20)}px`,
      });
    }

    // The pointer held near an edge scrolls, faster the closer it is.
    function edgeScroll() {
      if (!from || !pointer) return;
      const v = view(scroller);
      const zone = 28;
      const speed = (d) => Math.round(Math.min(1, Math.max(0, (zone - d) / zone)) * 24);
      const dy = speed(v.bottom - pointer.y) - speed(pointer.y - v.top);
      const dx = speed(v.right - pointer.x) - speed(pointer.x - v.left);
      if (dx || dy) {
        if (scroller) scroller.scrollBy(dx, dy);
        else scrollBy(dx, dy);
        update();
      }
      edgeLoop = requestAnimationFrame(edgeScroll);
    }

    function onDown(e) {
      if (e.button !== 0) return;
      pointer = { x: e.clientX, y: e.clientY };
      scroller = scrollerAt(e.clientX, e.clientY);
      from = toContent(scroller, pointer);
      shade.style.background = "transparent";
      edgeLoop = requestAnimationFrame(edgeScroll);
    }
    function onMove(e) {
      pointer = { x: e.clientX, y: e.clientY };
      update();
    }
    function onWheel(e) {
      // The shade covers the page, so the wheel is passed on by hand: to the element
      // being dragged in, or to the one under the pointer.
      e.preventDefault();
      const s = from ? scroller : scrollerAt(e.clientX, e.clientY);
      const unit = e.deltaMode === 1 ? 16 : e.deltaMode === 2 ? innerHeight : 1;
      if (s) s.scrollBy(e.deltaX * unit, e.deltaY * unit);
      else scrollBy(e.deltaX * unit, e.deltaY * unit);
    }
    function onUp() {
      if (!from) return;
      from = null;
      stop();
      if (!area || area.w < 4 || area.h < 4) return done();
      const v = view(scroller);
      const tl = toWindow(scroller, area);
      const onScreen =
        tl.x >= v.left - 0.5 &&
        tl.y >= v.top - 0.5 &&
        tl.x + area.w <= v.right + 0.5 &&
        tl.y + area.h <= v.bottom + 0.5;
      // On screen as a whole: captured as it is, without scrolling or hiding anything.
      // Otherwise in tiles, scrolling the element or the page.
      const a = onScreen
        ? boxAxes(tl.x + scrollX, tl.y + scrollY, area.w, area.h, true)
        : scroller
          ? contentAxes(scroller, area, area)
          : boxAxes(area.x, area.y, area.w, area.h);
      const target = onScreen ? null : scroller || document.documentElement;
      // Two frames so the overlay is gone from the screenshot.
      frames()
        .then(() => stitch(a, target))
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
      cancelAnimationFrame(edgeLoop);
      for (const t of swallowed) removeEventListener(t, swallow, true);
      removeEventListener("pointerdown", onDown, true);
      removeEventListener("pointermove", onMove, true);
      removeEventListener("pointerup", onUp, true);
      removeEventListener("wheel", onWheel, { capture: true });
      removeEventListener("scroll", update, true);
      removeEventListener("keydown", onKey, true);
      for (const node of ours) node.remove();
    }
    window.__pewpewStop = () => {
      stop();
      done();
    };
    // Pointer events: the page's mouse events are swallowed, and cancelling pointerdown
    // also suppresses the mouse events that follow it.
    addEventListener("pointerdown", onDown, true);
    addEventListener("pointermove", onMove, true);
    addEventListener("pointerup", onUp, true);
    addEventListener("wheel", onWheel, { capture: true, passive: false });
    addEventListener("scroll", update, true);
    addEventListener("keydown", onKey, true);
    for (const t of swallowed) addEventListener(t, swallow, true);
  }

  if (mode === "page") {
    // The whole document, or the content of the element that scrolls instead of it.
    const scroller = mainScroller();
    const target = scroller || document.documentElement;
    const height = scroller ? () => scroller.scrollHeight : () => root().scrollHeight;
    stitch(scroller ? contentAxes(scroller) : axes(target), target, height)
      .catch(report)
      .finally(done);
  } else if (mode === "area") {
    startArea();
  } else {
    startElement();
  }
})();
