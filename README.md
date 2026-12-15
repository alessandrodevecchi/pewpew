# Screenshotter

Screenshotter (working name) is a macOS menu bar app that takes a screenshot and shows it in a floating preview you can drag straight into any app: a terminal, Slack, an email or a browser. You don't need to save the capture first.

Temporary captures live in `~/Library/Caches`, outside any app sandbox. Coding agents running in terminals can therefore read the image path they receive, without Full Disk Access.

**Status:** early development. Nothing is usable yet.

## Documents

- [Research](docs/research.md): why sandboxed tools break this workflow, and the commercial and open-source tools reviewed.
- [Spec](docs/spec.md): what v0.1 and later versions do.
- [Plan](docs/plan.md): phases, validation spikes, testing and decision log.

## Build

Requires macOS 15 or later and the Xcode Command Line Tools.

```sh
swift build
./Scripts/test.sh
```

## License

MIT, see [LICENSE](LICENSE).
