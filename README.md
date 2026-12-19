<div align="center">

<img src="docs/images/logo.png" width="128" alt="Clasp logo">

# Clasp

**Clipboard history, screenshots, pins and screen recording — one paperclip in your Mac's menu bar.**

[![Release](https://img.shields.io/github/v/release/winbeau/clasp?color=2F7BF6&label=release)](https://github.com/winbeau/clasp/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/winbeau/clasp/total?color=30B0C7)](https://github.com/winbeau/clasp/releases)
[![macOS](https://img.shields.io/badge/macOS-26%2B-000000?logo=apple&logoColor=white)](#install)
[![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](Package.swift)
[![License: MIT](https://img.shields.io/github/license/winbeau/clasp?color=A78BFA)](LICENSE)

**[Website & interactive demo](https://winbeau.github.io/clasp/)** · English · [简体中文](README.zh-CN.md)

<img src="docs/images/demo-shot.png" width="880" alt="Clasp demo: a region is selected, its text lines are recognized, and the toolbar offers pin, save and copy">

<sub>Images here come from the <a href="https://winbeau.github.io/clasp/">interactive demo page</a>, an HTML re-creation of the app with made-up content — not captures of a real desktop.</sub>

</div>

## What it does

| | |
|---|---|
| **Clipboard history** | Text and images, searchable, kept on disk. Copied files are not recorded, and anything a password manager marks as concealed or transient is skipped. |
| **Smart screenshots** | <kbd>⌘</kbd><kbd>1</kbd> freezes every screen. The selection snaps to the window or interface element under the pointer; scroll to step through the hierarchy, or drag your own rectangle. |
| **Pin to desktop** | <kbd>⌘</kbd><kbd>T</kbd> floats the selection in place, above every window. Its text is recognized right away: move over the words and drag to select them like ordinary text. Drag anywhere else to move the pin, zoom with scroll or pinch, change opacity, double-click to close. |
| **On-device text recognition** | The system Vision framework, offline, Chinese and English. Automatic on pins; on a selection <kbd>⌘</kbd><kbd>E</kbd> marks every recognized line. Selection is per character, and <kbd>⌘</kbd><kbd>C</kbd> copies it. |
| **Region recording** | <kbd>⌘</kbd><kbd>2</kbd> records the selected region to H.264 MP4 at 30 or 60 fps, with optional system audio. |
| **Settings** | <kbd>⌘</kbd><kbd>,</kbd> — rebind every global shortcut, choose the save folder, image format, frame rate and history size. |

<table>
<tr>
<td><img src="docs/images/demo-history.png" alt="Clipboard history panel with text and image entries"></td>
<td><img src="docs/images/demo-record.png" alt="A window selected for region recording"></td>
</tr>
</table>

## Install

Download **Clasp-<version>.dmg** from the [latest release](https://github.com/winbeau/clasp/releases/latest), open it, drag **Clasp** into **Applications**, then run this once — the app is ad-hoc signed, and macOS blocks the first launch otherwise:

```bash
xattr -dr com.apple.quarantine "/Applications/Clasp.app"
```

Without the command, the first launch is blocked; allow it under **System Settings › Privacy & Security › Open Anyway**. Every release also attaches the same app as a `.zip`, plus `SHA256SUMS`. macOS 26 or later, universal (Apple silicon and Intel).

Clasp needs two permissions, both under **System Settings › Privacy & Security**:

| Permission | Used for |
|---|---|
| **Screen & System Audio Recording** | Screenshots and recording |
| **Accessibility** | Pasting the chosen history entry into the front app, and snapping the selection to interface elements |

Clipboard history works without either. `open "clasp://permissions"` asks the system for whichever is still missing; after that it is a switch in the list. Screenshots and recordings are saved to Downloads by default, and macOS asks once whether Clasp may use that folder.

 If another clipboard or screenshot tool already holds <kbd>⌘</kbd><kbd>1</kbd> / <kbd>⌘</kbd><kbd>2</kbd>, quit it or rebind in Settings — Settings marks a shortcut that could not be registered.

## Shortcuts

**Anywhere** (all rebindable)

| Keys | Action |
|---|---|
| <kbd>⌘</kbd><kbd>1</kbd> | Select a region to screenshot |
| <kbd>⌘</kbd><kbd>2</kbd> | Select a region to record; press again to stop |
| <kbd>⇧</kbd><kbd>⌘</kbd><kbd>V</kbd> | Clipboard history (a left click on the paperclip does the same) |
| unset | Pin whatever is on the clipboard |

**After selecting a region**

| Keys | Action |
|---|---|
| <kbd>↩</kbd> or <kbd>⌘</kbd><kbd>C</kbd> | Copy the image (in record mode, <kbd>↩</kbd> starts recording) |
| <kbd>⌘</kbd><kbd>T</kbd> | Pin to desktop |
| <kbd>⌘</kbd><kbd>E</kbd> | Recognize text |
| <kbd>⌘</kbd><kbd>S</kbd> | Save to the folder set in Settings (default `~/Downloads`) |
| <kbd>⌘</kbd><kbd>A</kbd> | Select the whole screen, or all recognized text |
| Arrows, <kbd>⇧</kbd> + arrows | Nudge the selection by 1 or 10 points |
| Scroll | Step to a larger or smaller element |
| <kbd>Esc</kbd> | Cancel |

**In the history panel**

| Keys | Action |
|---|---|
| Type | Search |
| <kbd>↑</kbd> <kbd>↓</kbd>, <kbd>Tab</kbd> | Move up and down |
| <kbd>↩</kbd> | Paste into the front app |
| <kbd>⌘</kbd><kbd>T</kbd> | Pin the entry to the desktop |
| <kbd>⌘</kbd><kbd>P</kbd> | Keep the entry at the top |
| <kbd>⌘</kbd><kbd>⌫</kbd> | Delete |

**On a pin**: drag across text to select it, drag elsewhere to move, scroll or pinch to zoom, <kbd>⌘</kbd><kbd>0</kbd> resets the size, <kbd>⌘</kbd><kbd>C</kbd> copies the selected text (or the image when nothing is selected), <kbd>⌘</kbd><kbd>A</kbd> selects all text, <kbd>⌘</kbd><kbd>E</kbd> shows where text was found, <kbd>⌘</kbd><kbd>S</kbd> saves, right-click for the menu, double-click or <kbd>Esc</kbd> to close.

Clasp also answers a URL scheme, which is handy for scripts and launchers: `clasp://screenshot`, `clasp://record`, `clasp://history`, `clasp://pin`, `clasp://settings`, `clasp://permissions`.

With a `rect` (points, origin at the top-left of the main display — the same as `screencapture -R`) the first two skip the selection step:

```bash
open "clasp://screenshot?rect=100,100,800,500&do=save"   # do: save (default), copy or pin
open "clasp://record?rect=100,100,800,500&seconds=5"     # without seconds it records until stopped
```

## How it works

Swift, AppKit and SwiftUI with the system's Liquid Glass materials. System frameworks only — no third-party packages, no account, no network access.

| Part | Built on |
|---|---|
| Clipboard history | Polls `NSPasteboard.changeCount`; honours the [nspasteboard.org](http://nspasteboard.org) concealed / transient / auto-generated markers; a JSON index plus PNG files under `~/Library/Application Support/Clasp`. Search is a substring scan over cached lowercase bytes |
| Global shortcuts | Carbon `RegisterEventHotKey` — works without Accessibility permission |
| Screen freeze | ScreenCaptureKit `SCScreenshotManager`, one borderless overlay window per display |
| Smart selection | `CGWindowListCopyWindowInfo` for windows, then the Accessibility element under the pointer inside that app |
| Text recognition | Vision `VNRecognizeTextRequest`, accurate level, Simplified and Traditional Chinese plus English. Warmed up in the background at launch, because the system takes around 15 seconds to prepare the model the first time a newly installed app uses it |
| Recording | `SCStream` cropped to the region, written by `SCRecordingOutput` |
| Pins and panels | Non-activating `NSPanel`s, so the app you were in keeps focus |
| Staying responsive | Image encoding, conversion, hashing and disk writes run off the main thread. Copying a screenshot only declares the formats on the pasteboard: the PNG is encoded in the background and the TIFF is produced only if an app asks for it. Changes to the history index are batched before they are written |

## Build and run

Needs macOS 26 and Xcode 26 or later (Swift 6.2 toolchain).

```bash
swift build && swift test        # compile, run the unit tests
./scripts/install.sh             # build Clasp.app, install to /Applications, open it
./scripts/install.sh --uninstall
./scripts/release.sh             # dist/Clasp-<version>.dmg, .zip and SHA256SUMS
```

| Switch | Effect |
|---|---|
| `CONFIG=debug ./scripts/build-app.sh` | Debug build for the host architecture instead of a universal release build |
| `CLASP_SIGN_ID="<identity>"` | Sign with a fixed identity instead of ad-hoc |
| `VERSION=0.2.0` | Override the version read from `VERSION` |

With ad-hoc signing macOS treats each rebuild as a new program, so the two permissions have to be granted again after every build. Signing with a fixed identity avoids that.

## Layout

```
Sources/
  ClipboardKit/    history store and pasteboard monitor — no UI, unit-tested
  HotkeyKit/       global shortcuts — unit-tested
  Clasp/
    App/           entry point, app delegate, preferences
    Clipboard/     history panel and auto-paste
    Capture/       screen freeze, overlay, smart selection, toolbar
    OCR/           text recognition and the selectable text layer
    Pin/           floating pins
    Record/        region recording and its controls
    Settings/      the ⌘, window
    Support/       geometry, toast, debug harness
Tests/             ClipboardKitTests, HotkeyKitTests
Resources/         Info.plist, AppIcon.icns
scripts/           build-app.sh · install.sh · release.sh · make-logo.swift
site/              landing page and interactive demo (deployed by .github/workflows/pages.yml)
docs/images/       images used by the READMEs
```

## Roadmap

Not there yet:

- Annotation on screenshots (arrows, boxes, mosaic)
- Scrolling capture
- GIF export and microphone audio for recordings
- Developer ID signing and notarization, so the quarantine step goes away

## Credits and license

Clasp merges the two tools it replaces on the author's menu bar: a paperclip clipboard manager in the style of CopyClip, and the select → pin → recognize workflow of PixPin and Snipaste. It shares no code with them and is not affiliated with any of them. The clipboard conventions follow [Maccy](https://github.com/p0deje/Maccy).

[MIT](LICENSE)
