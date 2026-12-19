# PewPew for Chrome

Capture an element of a web page, such as a whole `div`, an area, the visible part or the whole page. PewPew shows it as a capture: preview, editor and send to Herdr.

## Install

1. Install the app with `./Scripts/relaunch.sh`, then register the native messaging host once:

   ```sh
   ./Scripts/install-chrome-host.sh
   ```

2. In Chrome open `chrome://extensions`, turn on Developer mode, choose "Load unpacked" and pick this folder.

## Use

Click the PewPew button in the toolbar to open its menu, or use a shortcut:

| Capture | Shortcut |
| --- | --- |
| Element | `⌥⇧P` |
| Area | `⌥⇧A` |
| Visible part | `⌥⇧V` |
| Full page | `⌥⇧F` |

The menu itself has no shortcut by default; set one in `chrome://extensions/shortcuts`.

Choosing the capture that is running again, from the menu or with its shortcut, stops it. Choosing another one replaces it.

### Element


- move the pointer to highlight the element under it;
- `↑` selects the parent element, `↓` goes back to the child;
- click or `↩` captures it, `Esc` cancels.

Embedded pages from another site, such as a Claude artifact or a video player, are picked as a whole. To pick inside them, allow their site in the menu: it lists the embedded sites of the page with an "Allow" button, and Chrome asks to confirm. The access covers that site only and stays until removed in the options.

### Area

Drag a rectangle over the page. While dragging, the wheel scrolls, and so does the pointer held at an edge, so the area can be taller than the window. It scrolls the element under the pointer, such as a feed, or the page. `Esc` cancels.

### Full page

The page is captured from top to bottom in tiles, while it scrolls. Fixed and sticky elements are hidden, so headers do not repeat.

On sites that scroll an element instead of the page, such as LinkedIn, the content of that element is captured. Pages that load more content while scrolling are followed up to the maximum length set in the options, 10000 page pixels by default.

### During a long capture

The toolbar button shows the progress. A click stops the capture and keeps what is captured so far; `Esc` cancels it.

### How elements are captured

Elements are captured whole:

- an element larger than the window, in height or width, is captured in tiles while the page scrolls;
- an element with its own scrollbar, such as a list or a code block, is captured with all of its content (`↕ full content` in the label);
- an element inside a fixed panel, such as a dialog, is captured as it is on screen;
- fixed and sticky elements outside the picked one, such as headers, are hidden during the capture;
- captures over Chrome's image size limit, 32767 pixels on a side, are scaled down to fit.

## Options

Right-click the toolbar button and choose Options, or open the extension's details in `chrome://extensions`. The options page sets:

- the theme of the menu, the options page, the capture overlay and the toolbar icon: the same as PewPew by default, or one of its five themes;
- whether fixed and sticky elements are hidden;
- whether scrolling elements are captured with all of their content;
- a margin of page content around the element;
- the maximum length of a capture, in height and width;
- what happens after the capture: PewPew's own after-capture settings, or the editor.

It also shows the shortcuts, with a link to change them, the sites allowed for embedded pages, each with a button to remove it, and checks the connection to PewPew.

A red `!` on the toolbar button means the capture failed; hover it to read why.
