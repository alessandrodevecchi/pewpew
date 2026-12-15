# Research

Findings that shape the spec. Checked on 2026-12-15 unless a line says otherwise.

## Why Shottr captures are unreadable from Herdr

Shottr 1.10.0 is signed with the `com.apple.security.app-sandbox` entitlement, verified with `codesign -d --entitlements - /Applications/Shottr.app`. A sandboxed app writes its temporary captures inside its own container, `~/Library/Containers/cc.ffitch.shottr/Data/tmp/`.

macOS protects other apps' containers (TCC service `kTCCServiceSystemPolicyAppDataDetailed`). Reading one needs the user's consent or Full Disk Access.

Herdr Core starts every terminal with `responsibility_spawnattrs_setdisclaim`, so macOS treats each terminal as its own responsible process (`/bin/zsh`), not as Herdr Core. Two checks confirmed it:

- `hc exec` runs inside Herdr Core and reads the Shottr file.
- A terminal started with `hc run`, the same way Herdr opens a tab, gets `Operation not permitted`.

Granting Full Disk Access to Herdr Core therefore does not reach the tabs.

From a Herdr tab, these folders are readable without extra permissions: `~/Documents`, `~/Desktop`, `~/Downloads`, `~/Pictures`, `~/Library/Caches`, `~/Library/Application Support`, `$TMPDIR` and `~/.cache`. Only app containers are blocked.

**Consequence for this project:** the app is not sandboxed and writes captures to `~/Library/Caches/<bundle id>/captures`. This rules out the Mac App Store, which requires the sandbox.

## Commercial tools

|                  | Shottr                                                            | Xnapper                                                | CleanShot X                               |
| ---------------- | ----------------------------------------------------------------- | ------------------------------------------------------ | ----------------------------------------- |
| Drag-out preview | Optional floating thumbnail; drag icon in the editor drops a file | Not documented; opens straight into the editor         | Quick Access Overlay, drops a file        |
| Annotation       | Broad: arrows, shapes, text, counter, spotlight, blur             | Basic, plus automatic redaction of emails, cards, keys | Broad: counter, spotlight, combine images |
| Beautify         | Backdrop: background, shadow, rounded corners                     | Core feature: auto-balance, automatic background       | Background tool with Auto Balance         |
| OCR              | Yes, plus QR                                                      | Yes, Apple Vision                                      | Yes, plus QR, 30+ languages               |
| Price            | Free or pay what you want                                         | Free with watermark; from $29.99                       | $35 one-time or $10 per user per month    |

Shottr's site claims about 17 ms to capture and about 165 ms to show the result, with a 2.3 MB app. Those numbers are the speed target for this project.

None of the three documents where unsaved captures live or exactly what a drag drops (file URL or image data). Phase 2 measures this on Shottr by inspecting the drag pasteboard.

Sources: https://shottr.cc, https://shottr.cc/kb/startguide, https://xnapper.com, https://cleanshot.com/features, https://cleanshot.com/changelog, https://cleanshot.com/pricing.

## Open-source tools

| Project                                           | Language         | License                                             | Relevant features                                                                                                       |
| ------------------------------------------------- | ---------------- | --------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------- |
| [Snapzy](https://github.com/duongductrong/Snapzy) | Swift            | BSD-3-Clause                                        | Floating Quick Access cards with drag, pin, scrolling capture, Vision OCR. Not sandboxed.                               |
| [macshot](https://github.com/sw33tLie/macshot)    | Swift, AppKit    | GPL-3.0                                             | 19+ annotation tools, scroll capture, OCR, PII redaction, beautify, recording.                                          |
| [Capso](https://github.com/lzhgus/Capso)          | Swift 6, SwiftUI | MIT on GitHub (one listing says BSL 1.1, to verify) | Quick Access preview with a drag handle that works without saving; reusable CaptureKit, AnnotationKit, OCRKit packages. |

A code reading of both repositories (no build) found:

- Neither is sandboxed. Snapzy keeps unsaved captures in `~/Library/Application Support/Snapzy/Captures/`; Capso writes a file to `$TMPDIR` just before a drag. Both locations are readable from Herdr tabs.
- Both drag a plain file URL (`NSDraggingItem(pasteboardWriter: fileURL as NSURL)`), not a file promise.
- Snapzy is about 311k lines of non-test Swift with cloud upload, a video editor and AI features. Capso is about 56k lines, mostly recording, camera, translation and sharing. Both build only with full Xcode (Xcode project or XcodeGen, asset catalogs, SwiftUI preview macros).
- Capso's MIT packages (`AnnotationKit`, `OCRKit`, the Quick Access drag source) are the best source to borrow from if needed, keeping its copyright notice.

## Prior art in this workspace

TalkieTalkie (`~/webdev/projects/cc-vox-control`) is a Swift menu bar app built with SwiftPM and the Command Line Tools. It provides patterns to reuse:

- **Herdr targeting.** `herdr-app status` returns the focused agent's terminal; `herdr-app do agent.focus`, `pane.focus` and `terminal.paste` put the clipboard into that terminal after checking focus; `hc connect` speaks JSON-RPC (`terminal.list`, `terminal.send`).
- **Stable local signing.** `Scripts/make-signing-cert.sh` creates a self-signed code signing identity, so macOS privacy grants survive rebuilds. This project needs it for the Screen Recording permission.
- **SDK fallback.** With only the Command Line Tools, the macOS 27 SDK lacks the SwiftUI macro plugin; `Scripts/sdk-env.sh` falls back to the macOS 26 SDK.

## Language choice

Swift, not Rust. Capture latency comes from ScreenCaptureKit and from how fast a window appears, not from the language. Every feature calls Apple frameworks: ScreenCaptureKit, AppKit drag and drop (`NSDraggingSource`), `NSPanel`, Vision OCR, Core Image. Rust would reach them through `objc2` bindings, with more code and fewer examples. Swift also matches TalkieTalkie, so its Herdr and signing code carries over.
