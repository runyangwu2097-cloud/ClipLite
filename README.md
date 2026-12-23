# ClipLite

**English** · [简体中文](README.zh-CN.md)

ClipLite is a lightweight clipboard manager and screenshot tool for Apple Silicon Macs. It lives in the menu bar and keeps your text and images on your Mac. Open history, type to filter, then click a result or press Return to paste it into the previous app.

![ClipLite clipboard history with a pinned link, an image, and text](docs/screenshots/history-light.png)

ClipLite requires **macOS 13 or later**. The current build targets arm64 and uses Swift, AppKit, SQLite, and system frameworks. The app interface is in Simplified Chinese. See the [performance report](docs/performance-report.md) for the hardware and OS versions tested.

## Get started

1. [Build ClipLite](#build-from-source) or unzip a locally built `dist/ClipLite-arm64.zip`. Move ClipLite.app to Applications and open it. Look for the clipboard icon in the menu bar. ClipLite has no Dock icon. The build is ad hoc signed and has no Developer ID notarization. For downloaded copies, review the source and build locally. Leave macOS security protections enabled.
2. If Maccy already uses **⌘⇧C**, open Settings (设置) in the ClipLite menu. Choose an available shortcut such as **⌘⇧B** and click Apply Changes (应用更改). If registration fails, the previous working shortcut stays active. Launch at login is off by default.
3. Copy some text, wait about half a second, then open history. ClipLite skips anything already on the clipboard when it starts.
4. For automatic paste, enable ClipLite in **System Settings → Privacy & Security → Accessibility**. You can open this pane from ClipLite settings. Moving or updating the app may require granting access again. macOS may also ask separately for clipboard access. Without Accessibility access, select an item and press ⌘V in the destination app.

## Clipboard shortcuts

| Action | Shortcut |
| --- | --- |
| Show or hide history | ⌘⇧C by default, configurable in Settings |
| Move through results | ↑ or ↓ across page boundaries, or use the arrows in the lower right |
| Copy only and dismiss | ⌘C when no search text is selected |
| Copy and paste | Click a row, press Return, or use ⌘1–9 for a row on the current page |
| Pin or unpin | ⌘P |
| Delete immediately | ⌘⌫ |
| Dismiss without changing the clipboard | Esc or switch windows |

Search supports Chinese text, case-insensitive English, code snippets, and ordered fuzzy matches. For example, `gst` matches `git status`. Contiguous matches appear first, with pinned items first within each group. Links and code retain their original plain text. If the previous app quits or cannot regain focus, paste manually.

## Screenshots and scrolling capture

Press **⌃⌘A** for a screenshot or **⌃⌘X** for a scrolling capture. Both actions are available in the menu bar even if a shortcut is taken. Grant ClipLite screen recording access in **System Settings → Privacy & Security** and restart the app if prompted. Automatic scrolling also requires Accessibility access.

- **Select** an area by dragging on the screen under the pointer. Press ⌘A for the entire screen. On macOS 14 or later, click a window to select it.
- **Annotate** with rectangles, ellipses, arrows, freehand strokes, highlights, pixelation, text, numbered markers, or watermarks. Use ⌘Z to undo, ⇧⌘Z to redo, ⌘S to save a PNG, Return to copy, or Esc to cancel. You can pin up to three images to the desktop or extract text locally with Vision.
- **Capture a long page** by selecting a vertically scrolling region within one window. Exclude fixed headers, animations, and scroll bars. Scroll down slowly or choose Auto Scroll (自动滚动). Keep successive views overlapping. If matching fails, scroll back up slightly. Choose Done (完成) to annotate, copy, or save. Check seams around repetitive or changing content. Output is limited to 32,760 pixels in height and 33 million pixels overall.

![Screenshot editor showing an arrow and a rectangle on a sample chart](docs/screenshots/capture-editor.png)

Edits are never saved automatically. Copied screenshots follow the same history rules as other images. The clipboard panel respects the macOS Reduce Transparency setting.

## Privacy and retention

- Pause collection from the menu bar before copying sensitive information. ClipLite skips changes made while paused and ignores known confidential and transient markers. **Unmarked passwords, tokens, and personal information can still enter history.**
- ClipLite checks for changes roughly every 500 ms. Rapid copies or delayed providers may leave only the last available item. PNG, TIFF, and JPEG are supported. Files, rich formatting, and animation are not preserved. Text recognition runs only when requested in the screenshot editor.
- History lives in `~/Library/Application Support/ClipLite/`. There is no network service, sync, or telemetry. The database and image files have no separate encryption. Protect your local account and backups. Other clipboard utilities may read items you restore to the system clipboard.
- Defaults for unpinned items are 1,000 text entries for up to 30 days and 100 images for up to 3 days. Each text entry is limited to 1 MiB. Images are limited to 20 MiB encoded and 33 million pixels. The default 200 MiB content budget includes pins and thumbnails. Lowering limits may immediately evict items.
- Clear unpinned items or all history from the menu bar. Review the count before confirming. **Clearing history leaves the system clipboard unchanged.** Settings shows disk and memory usage and lets you release cached thumbnails. To remove history before uninstalling, clear all items, quit ClipLite, then remove the app.

## Build from source

Install Apple Command Line Tools and run these commands from the repository root. No Swift packages are required.

```sh
scripts/build
scripts/package-check
open dist/ClipLite.app
```

The build uses `swiftc -O -whole-module-optimization`, iconutil, codesign, and ditto. It produces `dist/ClipLite.app` and `dist/ClipLite-arm64.zip`. Packaging and signature verification run in a temporary directory. Cloud storage providers can add Finder metadata to the app bundle. If strict verification reports a resource fork, extract the verified ZIP into a local Applications folder.

For local updates, set `CLIPLITE_LOCAL_IDENTITY` to the same Apple Development signing identity when running `scripts/build`. Install the resulting app at the same path. The ZIP stays ad hoc signed. After switching signing identities, open Settings → 截屏权限设置, enable the installed copy, then quit and reopen ClipLite.

## Testing

Use Python 3.10 or later, a logged-in graphical desktop, and vmmap. Tests use a separate database, a private pasteboard, and synthetic images. They never send paste events to other apps. The functional suite briefly registers ⌘⇧F19 to check conflicts. Panel tests take focus, so use an idle test account and run commands sequentially.

```sh
scripts/check
scripts/check --diagnostic P02 P03 P04 P05 P06 P08
scripts/check P01 P02 P03 P04 P05 P06 P08 | tee .build/short.log
scripts/check P07 | tee .build/72h.log
scripts/package-check
```

Diagnostics use the full dataset and take one immediate sample. Standard short tests run three rounds with warmup and sampling. P01 includes a ten-minute CPU measurement. Screenshots go to `.build/`. Run `scripts/results` to summarize completed rounds in `docs/results/`, or pass a log such as `scripts/results .build/short.log`. Peak memory sums the separate historical peaks of the main and decoder processes, giving an upper bound. Check the elapsed time of each 30-sample window when comparing steady-state values.

P07 needs a dedicated desktop for 72 uninterrupted hours. For a background run, use `scripts/soak start`, `scripts/soak status`, and `scripts/soak stop`. The test briefly activates the panel ten times per hour and logs to `.build/soak/run.log`. It leaves sleep, lock, and login settings unchanged and does not restart automatically. Quitting, sleeping, locking the screen, or switching focus may interrupt the run. Review hourly logs and start and end times before drawing conclusions.

Further documentation in Chinese includes the [functional report](docs/test-report.md), [performance report](docs/performance-report.md), [architecture](docs/architecture.md), and [acceptance criteria](docs/requirements.md).

## License

[MIT](LICENSE)
