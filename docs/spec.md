# Spec

Screenshotter (working name) is a macOS menu bar app that takes a screenshot and shows it in a floating preview you can drag into any app. Dragging must work everywhere, including terminals started by Herdr, without saving the capture first.

## Core: capture and drag out (v0.1)

**Capture.** A global hotkey (default `⇧⌘2` for area and `⇧⌘1` for window, configurable) starts area selection on every display. `Esc` cancels. Space switches to window capture. v0.1 runs the system `screencapture -i` tool, which provides the native selection on every display; a custom ScreenCaptureKit overlay replaces it only if measurements show it is too slow. Capture needs the Screen Recording permission.

**Temporary file.** The PNG is written to `~/Library/Caches/<bundle id>/captures/` before the preview appears, so every drag, copy or send refers to a real file. The app is not sandboxed, so this path is readable from Herdr terminals (see research.md). Captures older than 7 days (configurable) are deleted on launch and once a day. Saved copies are never deleted.

**Floating preview.** A non-activating panel appears in a corner of the display where the capture was taken. It does not steal focus from the current app. Several captures stack. Each preview offers:

- drag out: the drag carries a plain file URL, like a drag from Finder, so terminals receive the path and Slack, Mail and browsers receive an attachment (Snapzy and Capso do the same);
- copy (`⌘C`): puts PNG data and the file URL on the clipboard;
- save: copies the file to the configured folder (default `~/Pictures/Screenshots`);
- close (`Esc` or swipe away);
- send to Herdr (see below).

The preview stays until the user acts on it. Auto-close after a delay is a setting, off by default.

**Menu bar.** An icon with capture commands, recent captures, settings and quit. Launch at login is a setting.

## Send to Herdr (v0.2)

A preview button and a shortcut send the capture to the focused Herdr agent. The app reads the focused terminal with `herdr-app status`, focuses it, and pastes the capture's path into the prompt without pressing Enter, so the user can add text. The path is quoted if it contains spaces.

If Herdr is not running or no agent is focused, the button is disabled and its tooltip says why. A later version may offer a list of open agents, based on `hc` `terminal.list`.

## Further features

Implemented in the first build, ordered by expected use:

1. **Annotate:** arrow, rectangle, ellipse, text, highlighter, blur or pixelate, step counter. Edits produce a new PNG in the same captures folder.
2. **Beautify:** rounded corners, padding, background (solid or gradient), shadow.
3. **OCR:** copy the text in a capture with Apple Vision (`VNRecognizeTextRequest`), on device. QR detection with the same framework.
4. **Pin:** keep a capture floating above other windows.
5. **Capture text:** a shortcut (default `⌥⇧⌘2`) selects an area and copies its text without showing a preview.

Out of scope for now: scrolling capture, screen recording, cloud upload.

## Combine captures

The editor holds several images on one board, so two or more captures can be shared as one image.

**Adding an image.** Three ways put an image on the board:

- drag a file in: a preview, another editor's drag grip, or an image from Finder;
- paste (`⌘V`) an image or an image file;
- the "Add image" toolbar button, which opens a file picker.

A dropped image lands under the pointer. A pasted or picked image goes under the board, left-aligned, touching its bottom edge. The new image is selected and the Select tool turns on. Images keep their size in points: a 1x image in a Retina capture is scaled up.

**Arranging.** With the Select tool, an image is selected by clicking it, when the board holds more than one:

- moved by dragging, or with the arrow keys (Shift moves 10 pixels);
- Shift while dragging keeps the move on one axis;
- removed with Delete;
- stacked with "Bring Forward" (`⌘]`), "Send Backward" (`⌘[`), "Bring to Front" (`⌥⌘]`) and "Send to Back" (`⌥⌘[`), also in the right-click menu.

The "Layers" toolbar button, active when the board holds more than one image, opens a panel listing the images, top layer first, with a thumbnail, a name that follows the order they were added, and their size. Clicking a row selects the image; buttons move it up or down one layer, or remove it. Annotations are not listed: they always sit above the images.

Images may overlap. Annotations always sit above every image and stay where they are when an image moves.

**Board.** The board is the smallest rectangle holding every image, and it follows them as they move. Annotations past its edge are clipped, unless "Grow canvas" is on. Space on the board not covered by an image is transparent; the background option fills it, as it fills the padding.

**Crop.** Crop applies to one image: the selected one, or the first image when none is selected. In crop mode, clicking another image switches to it. Cropping does not move the visible pixels, so annotations stay aligned. There is no crop of the whole board.

**Beautify.** Rounded corners and shadow apply to each image, with the same value for all. A pin frame wraps the whole board.

**Undo.** Adding, moving, reordering, cropping and removing an image can be undone.

**Resize and snap.** The selected image shows four corner handles; dragging one resizes the image from the opposite corner, keeping its proportions. While an image moves, its edges and center snap to those of the other images, its edges touch theirs, and it snaps to a gap that already exists between two images, or to the middle between two neighbors. While it resizes, the dragged edges snap to the other images' edges. Pink guides show each match. Holding `⌘` turns snapping off.

## Requirements

- macOS 15 or later, Apple Silicon and Intel.
- Not sandboxed. Distributed as a signed app outside the Mac App Store. Local builds use a stable self-signed identity so the Screen Recording permission survives rebuilds.
- No network access in v0.1 and v0.2.
- Speed targets, measured on this Mac: hotkey to selection overlay under 100 ms; end of selection to preview under 200 ms. Shottr's published numbers (about 17 ms capture, about 165 ms to display) are the reference.
- Builds and tests run with the Command Line Tools only (`swift build`, `Scripts/test.sh`).

## Open questions

- Final name and bundle identifier. `dev.screenshotter.app` is a placeholder.
- License. MIT is the working assumption, to confirm before the repository goes public.
