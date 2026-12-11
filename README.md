<p align="center">
  <img src="docs/icon.png" width="160" alt="ATEM Viewer icon">
</p>

<h1 align="center">ATEM Viewer</h1>

<p align="center">
  A tiny macOS app that shows the live picture from a Blackmagic ATEM Mini Pro<br>
  (or any USB capture device) in a window. Nothing else.
</p>

---

## Why

The ATEM Mini Pro shows up on a Mac as a USB webcam. If you just want to *look* at
what's plugged into it — a headless Linux box, a server stuck in its BIOS, a console —
the usual route is QuickTime → New Movie Recording → pick the input. Every time.

ATEM Viewer skips that. Open it and the picture is there.

## Features

- **Finds the ATEM automatically.** Picks the Blackmagic device on launch, and reconnects when it is unplugged and plugged back in.
- **Any capture device.** The Source menu lists every camera and capture card, and remembers the one you pick.
- **Native resolution.** Uses the device's largest format at its highest frame rate, unscaled.
- **Aspect-locked window.** Resize freely; the picture never letterboxes or stretches. If the input resolution changes, the window follows.
- **Fits whatever screen it is on.** Zoom fills the display at the correct aspect ratio, and the window shrinks to fit when dragged to a smaller display.
- **Snapshots.** Save the current frame as a PNG or copy it to the clipboard.
- **Small.** One Swift file, no dependencies, no Xcode project.

## Shortcuts

| Action | Shortcut |
| --- | --- |
| Full screen | `⌃⌘F`, or double-click the picture |
| Actual size (1:1 pixels) | `⌘1` |
| Half size | `⌘2` |
| Fit to screen | `⌘0` |
| Float on top | `⌘T` |
| Save snapshot to Desktop | `⌘S` |
| Copy snapshot | `⌘C` |
| Minimize | `⌘M` |

## Build and install

Requires macOS 14 or later on Apple silicon, and the Xcode Command Line Tools
(`xcode-select --install`).

```sh
git clone https://github.com/akeemjenkins/atem-viewer.git
cd atem-viewer
./build.sh --install
```

This builds `build/ATEM Viewer.app` and copies it to `/Applications`. Leave off
`--install` to only build.

The script signs the app with the first *Developer ID Application* or *Apple Development*
certificate in your keychain, and falls back to ad-hoc signing if there is none. Set
`SIGN_ID` to choose a specific identity:

```sh
SIGN_ID="Apple Development: Your Name (TEAMID)" ./build.sh --install
```

With ad-hoc signing macOS asks for camera permission again after each rebuild; with a
real certificate the permission sticks.

## First launch

macOS asks once for camera access — capture devices count as cameras. Click **Allow**.
If you declined by mistake, turn it back on in
**System Settings → Privacy & Security → Camera**.

## Command line

The app can save a frame on its own, which is handy for scripts and for checking a
machine without looking at the window:

```sh
open -n "/Applications/ATEM Viewer.app" --args --snapshot /tmp/frame.png --quit-after-snapshot
```

| Flag | Effect |
| --- | --- |
| `--snapshot <path>` | Write a PNG of the feed once it has settled (about 45 frames in) |
| `--quit-after-snapshot` | Exit after the snapshot is written |

Status messages go to stderr; capture them with `open --stderr <file>`.

## Limitations

- Video only. Audio from the device is not played.
- Apple silicon only as written; change `-target` in `build.sh` for Intel.

## Layout

| File | Purpose |
| --- | --- |
| `main.swift` | The whole app: AppKit window, AVFoundation capture, menus |
| `makeicon.swift` | Draws the app icon |
| `Info.plist` | Bundle metadata and the camera usage string |
| `build.sh` | Compiles, builds the icon, assembles and signs the `.app` |

## License

Copyright 2026 Akeem Jenkins. Licensed under the [Apache License, Version 2.0](LICENSE).

---

Not affiliated with Blackmagic Design. ATEM is a trademark of Blackmagic Design Pty. Ltd.
