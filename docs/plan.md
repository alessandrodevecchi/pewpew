# Plan

Five phases. Each ends with a check the user can see, and the next phase starts only after it passes.

## Progress

- [x] **Phase 1: analysis.** Root cause of the Shottr problem, readable folders, commercial and open-source tools, language choice. See research.md.
- [x] **Spec draft.** See spec.md.
- [ ] **Phase 2: validation spikes.** Items 1 and 6 done by reading code and Herdr's command list; items 2 to 5 need the user's manual test.
- [x] **Phase 3: core implementation (v0.1).** Built; waiting for the manual check below.
- [x] **Phase 4: send to Herdr (v0.2).** Built; waiting for the manual check below.
- [x] **Phase 5: later features.** Annotate, beautify, OCR, pin and capture text built in a first version.
- [x] **Phase 7: themes.** System, Quiver, Nock, Tracer and PewPew, from the name mockups; the default theme and the app name are chosen after trying them. Waiting for the manual check.
- [x] **Phase 6: first feedback round.** Editable objects, crop, colors, line tool, drag-out from the editor, free previews, more settings. Waiting for the manual check.

## Phase 2: validation spikes

Small throwaway checks that settle the risky assumptions before the real code:

1. **Open-source shortcut.** Install Snapzy and Capso, drag a capture into a Herdr agent, Slack and Mail. If one works and its license fits, decide whether to use it, fork it, or keep building.
2. **Readable temp file.** A minimal unsandboxed app writes a PNG to `~/Library/Caches/<bundle id>/captures/`. A new Herdr tab running Claude Code reads it with no extra permission.
3. **Drag payload.** Inspect what Shottr puts on the drag pasteboard. Build a test panel that drags a file URL plus PNG data and drop it into a Herdr agent, Slack, Mail and a browser upload field. Record what each target receives.
4. **Capture speed.** Time hotkey to overlay and selection to preview with ScreenCaptureKit on this Mac's three displays.
5. **Permission persistence.** Sign with a stable self-signed identity (as TalkieTalkie does) and confirm the Screen Recording grant survives a rebuild.
6. **Paste into Herdr.** Paste a path into the focused agent with `herdr-app do terminal.paste` and confirm no Enter is sent.

Results go into research.md. Failed spikes change the spec before implementation starts.

## Phase 3: core implementation (v0.1)

Menu bar app, global hotkey, area and window capture, temporary file, floating preview with drag, copy, save and close, retention cleanup, settings, launch at login, local signing and bundle scripts.

**Done when** the user takes a capture with the hotkey and drags it into a Herdr agent, Slack and an email without saving it, and the agent reads the image.

## Phase 4: send to Herdr (v0.2)

Preview button and shortcut that paste the capture path into the focused Herdr agent, with clear disabled states.

**Done when** the path lands in the focused agent's prompt without Enter and the agent reads the image.

## Phase 5: later features

Annotate, beautify, OCR, pin, in that order. Each gets a short spec update before its code.

## Phase 6: first feedback round

From the first manual test (2026-12-16):

- Annotations stay objects until export: select, move, reshape, recolor, delete; text can be edited again.
- Quick color presets plus a custom color; a second color fills shapes, backs text and colors counter numbers.
- Counter numbers drawn off center from the second one on: fixed and covered by a test.
- Crop by dragging the edges and corners; line tool; custom image and transparent backgrounds.
- Annotations can go into the padding; an option grows the canvas when one goes past the edge.
- Drag the edited image out of the editor, or send it to Herdr, without copying first.
- Previews can be moved with a grip, and a setting opens them next to the capture.
- Pins get a close button.
- Settings: actions after capture, window shadow, OCR line joining.

## Testing

- **Unit tests** in `ScreenshotterCore`, run with `Scripts/test.sh`: file naming, collisions, retention, path quoting, Herdr JSON parsing and target selection.
- **Manual checklist** for what unit tests cannot reach: drag into Herdr, Slack, Mail, Chrome and Finder; multiple displays; hotkey conflicts; permission prompts on a fresh install.
- **Speed log:** the timings from phase 2 are measured again at the end of phases 3 and 5 to catch regressions.

## Decision log

- 2026-12-15: Swift with SwiftPM, not Rust. Reasons in research.md.
- 2026-12-15: not sandboxed; temporary captures in `~/Library/Caches/<bundle id>/captures`. This is what lets Herdr terminals read them without Full Disk Access.
- 2026-12-15: build our own app instead of forking. Snapzy has about 311k lines of Swift and Capso about 56k, mostly features this project does not need, and both need full Xcode to build. Both confirmed the approach: no sandbox, plain file URL drag.
- 2026-12-15: v0.1 captures with `screencapture -i` for the native selection UI; ScreenCaptureKit only if it proves too slow.
- 2026-12-15: AppKit only, no SwiftUI: the Command Line Tools lack the SwiftUI macro plugin.
- 2026-12-17: the editor can draw a pin frame around the image (handheld, slim handheld, CRT, board, with or without the screen effect). The glass card blurs the beautify background behind it, or stays translucent on a transparent one. The plain pin is left out: it is a capsule of buttons. Frames hide the pin labels.
- 2026-12-17: the Chrome extension captures elements taller than the window by scrolling and joining tab screenshots. The DevTools protocol capture was dropped: from an extension it only returns the visible surface, so the slices beyond the window repeated.
- 2026-12-18: the Chrome extension uses PewPew's themes for its menu, options page and capture overlay. The native host reports the app's theme in every reply and the extension keeps the last one, so the menu opens in the right theme even before the app answers. The options can also pick a theme of their own.
- 2026-12-19: element capture reaches into embedded pages of another site (iframes) only for sites the user allows one at a time from the menu, through optional host permissions, which add no warning at install. Each frame runs its own picker and asks its parent where it sits in the tab. Choosing the running capture again stops it.
- 2026-12-22: the editor holds several images on one board (spec: Combine captures). Images are layers that move, stack and crop one by one; rounded corners and shadow use one value for all images; there is no crop of the whole board. Drags inside the app are allowed so a preview or another editor can drop into an editor.
- 2026-12-17: the Chrome extension toolbar button opens a menu with four captures: element, area, visible part and full page. "All tabs" and "list of URLs" were left out: they need access to every site, while the extension only gets the tab the user acts on.
- 2026-12-17: images open in the editor with Finder's "Open With". Not done for now: a shortcut for the image selected in Finder. Two ways were considered: a macOS Service (no permission, shortcut set in System Settings) or a PewPew hotkey that asks Finder for the selection (needs the Automation permission).
- 2026-12-16: the app is named PewPew, with the PewPew theme as default and the other four themes kept. The bundle id becomes `dev.pewpew.app`; on first launch the app copies the old settings and moves the unsaved captures from `dev.screenshotter.app`. Logo: one blaster firing a yellow and a cyan bolt, with pixel sparks; menu bar icon: the same blaster. The other concepts are kept outside the repository.
- 2026-12-16: release builds are stripped, optimized for size, and leave out the snapshot mode; symbols go to a dSYM next to the build.
- 2026-12-16: `v0.1.0` tagged locally before themes, as a known-good point to return to.
- 2026-12-16: the four candidate names (Quiver, Nock, Tracer, PewPew) become themes next to System. Themes change previews, pins, toasts, the menu bar icon and the send animation. Fonts use system designs (serif, monospaced, rounded) so nothing is bundled.
- 2026-12-16: themes also restyle settings, the editor toolbars and the menu bar menu. In themes the menu is a borderless panel built from the same menu items, because custom menu item views cannot color the menu background; System keeps the native menu and controls.
- 2026-12-16: pixelation samples the background and capture, not other annotations, so the editor can draw objects live without composing the whole image on every mouse move.
- 2026-12-23: scrolling capture in the app, for any app: the user scrolls, PewPew joins the frames. PewPew does not scroll by itself, which would need the Accessibility permission and would move the user's input. The area may include still parts: at the first move the stitcher finds the column that scrolls and the still rows above and below it, and joins only that column.
- 2026-12-16: not taken from Shottr's settings for now: filename template, JPEG format, downscaling Retina captures, OCR language choice (Vision detects the language), scrolling capture.
- 2026-12-15: rea was not used. The code signature already showed why Shottr's files are unreadable, and the drag payload can be inspected without installing anything.
