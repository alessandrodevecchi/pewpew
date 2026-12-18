# PewPew

**Screenshots go pew, so agents go brr.**

PewPew is a tiny macOS menu bar app for people who talk to coding agents all day. Grab a piece of the screen, and a floating preview pops up. Drag it into a terminal, Slack, an email or a browser. Or hit `⌘↩` and a laser carries it straight to your [Herdr](https://herdr.dev) agent. Pew.

<p align="center"><img src="docs/images/send.jpg" alt="A capture flying to the Herdr agent as a laser shot" width="720"></p>

Captures stay on your Mac, in `~/Library/Caches`, outside any app sandbox. Agents running in a terminal can read the path they get, without Full Disk Access. No account, no cloud, no telemetry, and the whole app weighs less than 1 MB.

**Status:** first working build, under manual testing.

<p align="center"><img src="docs/images/preview.png" alt="The floating preview with its actions" width="420"></p>

## Use

| Shortcut | Action                                       |
| -------- | -------------------------------------------- |
| `⇧⌘2`    | Capture an area (Space switches to a window) |
| `⇧⌘1`    | Capture a window                             |
| `⌥⇧⌘2`   | Capture an area and copy its text            |
| `⌥⇧⌘1`   | Send the latest capture to Herdr             |

Each capture appears as a floating preview. Drag it into any app, or hover it for these actions:

- send to the focused Herdr agent (`⌘↩`), or right-click to pick another agent;
- copy (`⌘C`), save (`⌘S`) and close (`Esc`);
- annotate and beautify (double-click), copy text, pin to screen;
- move it with the grip at the top.

<p align="center"><img src="docs/images/editor.jpg" alt="The editor with arrows, text and the action row" width="720"></p>

In the editor, objects stay editable: pick the select tool (`V`) to move, reshape, recolor or delete them (`⌫`), and double-click text to change it. Crop (`C`) by dragging the edges. Drag the hand icon into any app to use the edited image directly.

The bottom row beautifies the image: a background with padding, rounded corners and a shadow, or one of the pin frames around it (handheld, slim handheld, CRT, board, light or dark glass), with or without the pixel grid or scanlines. The glass card blurs the background behind it, or stays translucent on a transparent background. The frame is saved into the image.

Shortcuts, save folder, retention, preview position and what happens after a capture are in Settings, from the menu bar icon.

Settings also has five themes: System, Nock, Quiver, Tracer and PewPew. Each changes the previews, pins, toasts, settings, the editor toolbars, the menu bar icon and menu, and the animation played when a capture is sent to Herdr. "Try It" plays the animation.

<p align="center"><img src="docs/images/themes.jpg" alt="The five themes side by side" width="900"></p>

Pins keep a capture on top of everything, with its own send, copy and close buttons:

<p align="center"><img src="docs/images/pin.png" alt="A pinned capture over a terminal" width="560"></p>

## Chrome extension

The companion extension in [`Extensions/Chrome`](Extensions/Chrome/README.md) captures an element of a web page, an area, the visible part or the whole page, including a panel that scrolls on its own. The capture opens in PewPew like any other, with the same preview, editor and send to Herdr. The extension's menu and toolbar icon follow the app's theme, and it works only on the tab where you use it.

Install the app first, then register the native messaging host once with `./Scripts/install-chrome-host.sh` and load the folder as an unpacked extension. The extension's README has the steps and options.

## Build

Requires macOS 15 or later and the Xcode Command Line Tools.

```sh
./Scripts/test.sh        # unit tests
./Scripts/relaunch.sh    # build, install to ~/Applications and restart
```

`./Scripts/make-signing-cert.sh` creates a local signing identity once, so macOS keeps the Screen Recording permission across rebuilds.

## License

MIT, see [LICENSE](LICENSE).
