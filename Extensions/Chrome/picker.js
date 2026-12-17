// Element picker, injected into the page when the user starts a capture.
// Hover highlights the element under the pointer. ArrowUp selects the parent,
// ArrowDown goes back to the child. Click captures, Esc cancels.
(() => {
  if (window.__pewpewPicker) return;
  window.__pewpewPicker = true;

  const accent = "#ffe600";
  const ink = "#6a12b8";
  const box = document.createElement("div");
  const label = document.createElement("div");
  for (const el of [box, label]) {
    el.style.cssText =
      "position:fixed;pointer-events:none;z-index:2147483647;box-sizing:border-box;";
  }
  box.style.cssText +=
    `outline:2px solid ${accent};outline-offset:-1px;background:rgba(255,230,0,.14);` +
    "transition:all 60ms ease-out;";
  label.style.cssText +=
    `background:${ink};color:${accent};font:600 11px/1.6 ui-monospace,Menlo,monospace;` +
    "padding:1px 6px;border-radius:3px;white-space:nowrap;";
  document.documentElement.append(box, label);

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
    const r = el.getBoundingClientRect();
    return `${tag}${id}${cls}  ${Math.round(r.width)}×${Math.round(r.height)}`;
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
    Object.assign(label.style, { left: `${Math.max(r.left, 4)}px`, top: `${top}px` });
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
    window.__pewpewPicker = false;
  }

  function onKey(e) {
    if (e.key === "Escape") {
      stop();
    } else if (e.key === "ArrowUp" && current?.parentElement && current !== document.body) {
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
    if (el) stitch(el).catch((e) => console.warn("PewPew:", e));
  }

  const frames = () => new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r)));
  const loadImage = (src) =>
    new Promise((ok, fail) => {
      const img = new Image();
      img.onload = () => ok(img);
      img.onerror = fail;
      img.src = src;
    });

  // Scrolls the element through the viewport and joins the visible slices, as a
  // screenshot of the tab can only show what is on screen. Fixed and sticky elements
  // outside the picked one are hidden, so headers neither cover nor repeat in it.
  async function stitch(el) {
    const startX = scrollX,
      startY = scrollY;
    const r = el.getBoundingClientRect();
    const pageTop = r.top + scrollY;
    const left = Math.max(0, r.left);
    const width = Math.min(r.right, innerWidth) - left;
    const height = r.height;
    const hidden = [];
    let canvas,
      ctx,
      scale,
      y = 0;
    try {
      hideFloating(el, hidden);
      while (y < height - 0.5) {
        scrollTo(startX, pageTop + y);
        await frames();
        const top = pageTop + y - scrollY; // where the slice starts in the viewport
        const slice = Math.min(height - y, innerHeight - top);
        if (slice <= 0) break;
        const shot = await loadImage(await chrome.runtime.sendMessage({ type: "pewpew-shot" }));
        if (!canvas) {
          scale = shot.width / innerWidth; // screen pixels per CSS pixel, zoom included
          canvas = document.createElement("canvas");
          canvas.width = Math.round(width * scale);
          canvas.height = Math.round(height * scale);
          ctx = canvas.getContext("2d");
        }
        ctx.drawImage(
          shot,
          Math.round(left * scale),
          Math.round(top * scale),
          Math.round(width * scale),
          Math.round(slice * scale),
          0,
          Math.round(y * scale),
          Math.round(width * scale),
          Math.round(slice * scale),
        );
        y += slice;
      }
    } finally {
      for (const [node, value] of hidden) node.style.visibility = value;
      scrollTo(startX, startY);
    }
    const png = canvas.toDataURL("image/png").split(",")[1];
    chrome.runtime.sendMessage({ type: "pewpew-send", png });
  }

  function hideFloating(target, hidden) {
    for (const node of document.querySelectorAll("body *")) {
      const pos = getComputedStyle(node).position;
      if (
        (pos === "fixed" || pos === "sticky") &&
        !node.contains(target) &&
        !target.contains(node)
      ) {
        hidden.push([node, node.style.visibility]);
        node.style.visibility = "hidden";
      }
    }
  }

  for (const t of swallowed) addEventListener(t, swallow, true);
  addEventListener("mousemove", onMove, true);
  addEventListener("keydown", onKey, true);
  addEventListener("click", onClick, true);
  addEventListener("scroll", draw, true);
})();
