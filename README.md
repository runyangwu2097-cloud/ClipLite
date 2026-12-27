# ClipLite

**English** · [简体中文](README.zh-CN.md)

[Download for Apple Silicon](https://github.com/runyangwu2097-cloud/ClipLite/releases/latest) · macOS 13+

[Download for Windows 11 x64](https://github.com/runyangwu2097-cloud/ClipLite/releases/download/windows-v1.5.0/ClipLite-1.5.0-windows-x64.zip) · [Windows guide](windows-native/README.md) · Unsigned portable ZIP. Extract and run ClipLite.exe. No .NET installation required.

## macOS

The public ZIP is ad hoc signed and has no Developer ID notarization. macOS may block it. You can build from source with your own Apple Development certificate. Keep locally signed installations on the same signing identity to preserve permissions.

ClipLite is a lightweight clipboard manager and screenshot tool for Apple Silicon Macs. It lives in the menu bar and keeps your text and images on your Mac. Open history, type to filter, then click a result or press Return to paste it into the previous app.

![ClipLite clipboard history with a pinned link, an image, and text](docs/screenshots/history-en.png)

ClipLite requires **macOS 13 or later**. The current build targets arm64 and uses Swift, AppKit, SQLite, and system frameworks. See the [performance report](docs/performance-report.md) for the hardware and OS versions tested.

## Browse and use history in 1.4.0

- Filter by All, Pinned, Text, Images or Links, then enter a search term. Links are text entries starting with HTTP or HTTPS. Reopening history resets the filter to All.
- Press Space to preview full text or an image. With a search term, use Option-Space so you can still type spaces. Use the arrow keys to browse the current page and Space or Esc to return.
- In the enlarged image preview, pinch or use ⌘+ and ⌘− to zoom. Press ⌘0 to fit the image. Tall images open at the top and scroll vertically.
- Right-click a record to preview, copy, pin or delete it. For images, you can also extract text locally to the clipboard, annotate, pin to the desktop or save as PNG without taking another screenshot.

## Getting started

On a new installation, select **Enable history** in About & Guide to begin recording. Closing the window leaves recording off. Reopen it from the menu bar. Upgrades with an existing history database keep your shortcut and skip setup.

About & Guide shows Accessibility and Screen Recording access. Both are optional. Choose Grant access to set up either permission. Status refreshes when you return to the window.

In Settings, choose ⇧⌘ or ⌃⌘ plus a letter for history, screenshots and scrolling screenshots, or turn each shortcut off. Apply Changes keeps the previous bindings if any shortcut conflicts. About & Guide includes privacy information, feedback and release notes. View updates opens [LiteKit Downloads](https://litekit.tjqkas.top/en/downloads/) in your browser. ClipLite never checks or installs updates in the background.

## Language

Starting in 1.2.0, ClipLite follows your Mac’s primary language by default. It uses Simplified Chinese for Chinese and English for other languages. Choose **Settings → Language → System Default, 简体中文, or English**. The choice takes effect immediately and is remembered across launches.

The interface language does not affect text recognition. Select **Copy text from image** in the screenshot editor to recognize English, Simplified Chinese, or Traditional Chinese on your Mac and copy the result. ClipLite never scans the whole history for text.

## Get started

1. [Deploy from source](#build-from-source). ClipLite runs from `~/Applications/ClipLite.app` and shows a clipboard icon in the menu bar. It has no Dock icon.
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
- The green frame tracks the current viewport. Scroll in either direction. Only content beyond the captured edges extends the image. Switch sides or hide the preview from the toolbar. A warning appears at 90% of the height or pixel limit.
- The long-image editor opens at the top. Scroll to browse, hold Space and drag to pan, and pinch or use ⌘+ / ⌘− to zoom. Use ⌘0 to fit the whole image or the horizontal arrows to fit its width. Export preserves annotation positions and original resolution.
- **Capture a long page** by selecting a vertically scrolling region within one window. Exclude fixed headers, animations, and scroll bars. Scroll slowly up or down, or choose Auto Scroll (自动滚动) to move down. Revisiting captured content keeps the image at its current height. New content above or below the captured area extends the corresponding edge. If views stop overlapping, return to captured content before continuing. Choose Done (完成) to annotate, copy, or save. Check seams around repetitive or changing content. Output is limited to 32,760 pixels in height and 33 million pixels overall.

![Screenshot editor showing an arrow and a rectangle on a sample chart](docs/screenshots/capture-editor.png)

Edits are never saved automatically. Copied screenshots follow the same history rules as other images. The clipboard panel respects the macOS Reduce Transparency setting.

## Privacy and retention

- Pause collection from the menu bar before copying sensitive information. ClipLite skips changes made while paused and ignores known confidential and transient markers. **Unmarked passwords, tokens, and personal information can still enter history.**
- ClipLite checks for changes roughly every 500 ms. Rapid copies or delayed providers may leave only the last available item. PNG, TIFF, and JPEG are supported. Files, rich formatting, and animation are not preserved. Text recognition runs only when requested in the screenshot editor.
- History lives in `~/Library/Application Support/ClipLite/`. There is no network service, sync, or telemetry. The database and image files have no separate encryption. Protect your local account and backups. Other clipboard utilities may read items you restore to the system clipboard.
- Defaults for unpinned items are 1,000 text entries for up to 30 days and 100 images for up to 3 days. Each text entry is limited to 1 MiB. Images are limited to 20 MiB encoded and 33 million pixels. The default 200 MiB content budget includes pins and thumbnails. Lowering limits may immediately evict items.
- Clear unpinned items or all history from the menu bar. Review the count before confirming. **Clearing history leaves the system clipboard unchanged.** Settings shows disk and memory usage and lets you release cached thumbnails. To remove history before uninstalling, clear all items, quit ClipLite, then remove the app.

## Build from source

For local installation and updates, install Apple Command Line Tools, Python 3.10+, and a valid Apple Development signing certificate with its private key in Keychain. Run the following command from the repository root.

```sh
./scripts/deploy
```

The installer selects the certificate of the installed app. On a first install with multiple certificates, set `CLIPLITE_LOCAL_IDENTITY` to the certificate SHA-1 fingerprint. A missing or different identity, incompatible signature, downgrade, or invalid package stops the update. Certificate rotation requires a separate migration.

The installer checks permissions, quits the old process, replaces the app in place, and launches it. If launch fails or an existing grant disappears, it attempts to restore the previous app. Rollback does not restore system permissions or the history database. Screen recording and Accessibility require separate user consent. To request Accessibility from the running app, choose Settings → 辅助功能设置 and confirm in System Settings.

To build without installing, run `./scripts/build`, then `./scripts/package-check`. The only artifact is `dist/ClipLite-arm64.zip`. It contains your local developer signature and is for private use only. Keep it out of public repositories and releases. Run `python3 Tests/deploy_test.py` to test the deployment logic.

## Publishing a GitHub release

After pushing the release commit to main, prepare release notes in `.build/release-notes.md` and run `./scripts/release --notes .build/release-notes.md`. This publishes the public ZIP and SHA-256 file, checks the tag and downloaded contents, and runs package validation. After successful verification it removes recognized ClipLite ZIPs up to the released version, including local development archives, and their matching checksums from `dist/`. It leaves installed apps and permissions untouched.

If the upload succeeded but verification failed, keep the files and run `./scripts/release --verify-only` on the same commit. Test offline with `python3 Tests/release_test.py`.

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
