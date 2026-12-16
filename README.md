# Screenshotter

Screenshotter (working name) is a macOS menu bar app that takes a screenshot and shows it in a floating preview you can drag straight into any app: a terminal, Slack, an email or a browser. You don't need to save the capture first.

Temporary captures live in `~/Library/Caches`, outside any app sandbox. Coding agents running in terminals can therefore read the image path they receive, without Full Disk Access.

**Status:** first working build, under manual testing.

## Documents

- [Research](docs/research.md): why sandboxed tools break this workflow, and the commercial and open-source tools reviewed.
- [Spec](docs/spec.md): what v0.1 and later versions do.
- [Plan](docs/plan.md): phases, validation spikes, testing and decision log.

## Use

| Shortcut | Action                                       |
| -------- | -------------------------------------------- |
| `⌥⇧⌘4`   | Capture an area (Space switches to a window) |
| `⌥⇧⌘5`   | Capture a window                             |
| `⌥⇧⌘2`   | Capture an area and copy its text            |

Each capture appears as a floating preview. Drag it into any app, or hover it for these actions:

- send to the focused Herdr agent (`⌘↩`), or right-click to pick another agent;
- copy (`⌘C`), save (`⌘S`) and close (`Esc`);
- annotate and beautify (double-click), copy text, pin to screen;
- move it with the grip at the top.

In the editor, objects stay editable: pick the select tool (`V`) to move, reshape, recolor or delete them (`⌫`), and double-click text to change it. Crop (`C`) by dragging the edges. Drag the hand icon into any app to use the edited image directly.

Shortcuts, save folder, retention, preview position and what happens after a capture are in Settings, from the menu bar icon.

Settings also has five themes: System, Quiver, Nock, Tracer and PewPew. Each changes the previews, pins, toasts, settings, the editor toolbars, the menu bar icon and menu, and the animation played when a capture is sent to Herdr. "Try It" plays the animation.

## Build

Requires macOS 15 or later and the Xcode Command Line Tools.

```sh
./Scripts/test.sh        # unit tests
./Scripts/relaunch.sh    # build, install to ~/Applications and restart
```

`./Scripts/make-signing-cert.sh` creates a local signing identity once, so macOS keeps the Screen Recording permission across rebuilds.

## License

MIT, see [LICENSE](LICENSE).
