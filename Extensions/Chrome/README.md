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

### Element


- move the pointer to highlight the element under it;
- `↑` selects the parent element, `↓` goes back to the child;
- click or `↩` captures it, `Esc` cancels.

### Area

Drag a rectangle over the visible part of the page. `Esc` cancels.

### Full page

The page is captured from top to bottom in tiles, while it scrolls. Fixed and sticky elements are hidden, so headers do not repeat.

### How elements are captured

Elements are captured whole:

- an element larger than the window, in height or width, is captured in tiles while the page scrolls;
- an element with its own scrollbar, such as a list or a code block, is captured with all of its content (`↕ full content` in the label);
- an element inside a fixed panel, such as a dialog, is captured as it is on screen;
- fixed and sticky elements outside the picked one, such as headers, are hidden during the capture;
- captures over Chrome's image size limit, 32767 pixels on a side, are scaled down to fit.

## Options

Right-click the toolbar button and choose Options, or open the extension's details in `chrome://extensions`. The options page sets:

- whether fixed and sticky elements are hidden;
- whether scrolling elements are captured with all of their content;
- a margin of page content around the element;
- what happens after the capture: PewPew's own after-capture settings, or the editor.

It also shows the shortcuts, with a link to change them, and checks the connection to PewPew.

A red `!` on the toolbar button means the capture failed; hover it to read why.
