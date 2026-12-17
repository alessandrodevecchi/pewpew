# PewPew for Chrome

Pick an element on a web page, such as a whole `div`, and PewPew shows it as a capture: preview, editor and send to Herdr.

## Install

1. Install the app with `./Scripts/relaunch.sh`, then register the native messaging host once:

   ```sh
   ./Scripts/install-chrome-host.sh
   ```

2. In Chrome open `chrome://extensions`, turn on Developer mode, choose "Load unpacked" and pick this folder.

## Use

Press `⌥⇧P` or click the PewPew button in the toolbar, then:

- move the pointer to highlight the element under it;
- `↑` selects the parent element, `↓` goes back to the child;
- click or `↩` captures it, `Esc` cancels.

Elements taller than the window are captured whole: the page scrolls and the slices are joined. Fixed and sticky elements outside the picked one, such as headers, are hidden during the capture. Change the shortcut in `chrome://extensions/shortcuts`.

A red `!` on the toolbar button means the capture failed; hover it to read why.
