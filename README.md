# HasiShot

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Tests](https://github.com/hasi-elektronic/hasi-shot/actions/workflows/ci.yml/badge.svg)](https://github.com/hasi-elektronic/hasi-shot/actions/workflows/ci.yml)

HasiShot is a lightweight screenshot and annotation app for **macOS** and **Windows**. It lives in the macOS menu bar or the Windows system tray: capture a region, a window, or the whole screen, annotate the image, and copy or save it.

The macOS app is written in Swift with AppKit and ScreenCaptureKit. The Windows app is a separate implementation in C# with WPF and .NET 8.

> **Language:** The application interface is currently in German. This README gives the German names of buttons and menu items where needed.

## Features

- **Capture:** Select a region by dragging, click a window to capture that window, or capture the full screen. Delayed capture (3, 5, or 10 seconds) gives you time to open a menu or tooltip.
- **Annotation:** Arrows, rectangles, filled rectangles, lines, freehand drawing, text, highlighting, numbered markers, stamps, pixelation, cropping, and a spotlight that darkens everything outside a rectangle. Annotations can be moved, resized, and deleted; text and stamps can be rotated. Undo and redo are supported.
- **Text recognition and redaction:** Recognize text in a screenshot with the operating system's OCR, copy selected text, and cover email addresses, phone numbers, IBANs, or a manual selection with black bars.
- **Export and sharing:** Copy to the clipboard, save as PNG or single-page A4 PDF, drag the finished image into another application, use the system share dialog, or pin the image in an always-on-top window.
- **Screen recording:** Record a selected region as an MP4 video (H.264, 30 fps, no audio), up to 3 minutes.
- **PDF guides:** Collect annotated screenshots as numbered steps and export them as a step-by-step PDF guide.
- **Customization:** Configure keyboard shortcuts, the save folder, default colors and line widths, watermarks, and launch at login.
- **Printing on Windows:** Print preview with printer selection, orientation, sizing, and number of copies.

Captures are stored locally. HasiShot does not upload screenshots; sharing happens when you copy, drag, or share an image yourself.

## Installation

### macOS

Requires macOS 14 or later and the Xcode Command Line Tools with Swift 5.9 or later.

```bash
xcode-select --install   # only if the Command Line Tools are not installed
git clone https://github.com/hasi-elektronic/hasi-shot.git
cd hasi-shot
scripts/build-app.sh --install
```

The build is placed in `~/Library/Caches/hasishot-build/HasiShot.app`. With `--install`, the script replaces any existing `/Applications/HasiShot.app` and launches the new version. Run `scripts/build-app.sh` without arguments to build only.

The script signs the app with a Developer ID Application certificate if one is available, otherwise with an Apple Development certificate, otherwise ad hoc. With ad hoc signing, macOS may ask for screen recording permission again after each rebuild.

On the first capture, macOS asks for **Screen Recording** permission. Allow it, then quit HasiShot (right-click its menu bar icon → **HasiShot beenden**) and start it again.

### Windows

Requires 64-bit Windows 10 version 2004 (build 19041) or later. To build, install the [.NET 8 SDK](https://dotnet.microsoft.com/download/dotnet/8.0).

```powershell
git clone https://github.com/hasi-elektronic/hasi-shot.git
cd hasi-shot
dotnet publish windows/HasiShot.App -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:EnableCompressionInSingleFile=true -p:DebugType=none -o windows/publish
.\windows\publish\HasiShot.exe
```

To build an installer, install [Inno Setup 6](https://jrsoftware.org/isinfo.php) and run:

```powershell
iscc windows\installer\HasiShot.iss
```

The installer is written to `dist/`. On macOS or Linux, the Windows app can be compiled with `dotnet build windows/HasiShot.App`, but it only runs on Windows.

## Usage

1. Click the HasiShot icon in the menu bar or system tray, or press **F2**.
2. Drag to select a region, or click a window. Press **Esc** to cancel.
3. Annotate the screenshot in the editor.
4. Press **Enter** to copy the result and save it to the HasiShot folder, or save it under a chosen name.

By default, the selected image is copied to the clipboard immediately after selection. Copying from the editor replaces it with the annotated version and also saves a PNG to `~/Desktop/HasiShot/` on macOS or `Desktop\HasiShot` in your user folder on Windows. You can change both behaviors in **Einstellungen…** (Settings).

### Keyboard shortcuts

| Action | macOS | Windows |
| --- | --- | --- |
| Capture a region or window | F2 or Option+A | F2 or Alt+A |
| Capture the full screen | Shift+F2 | Shift+F2 |
| Start or stop screen recording | Control+F2 | Ctrl+F2 |
| Copy and save from the editor | Enter or Cmd+C | Enter or Ctrl+C |
| Save as PNG or PDF | Cmd+S | Ctrl+S |
| Undo | Cmd+Z | Ctrl+Z |
| Redo | Cmd+Shift+Z | Ctrl+Y |
| Print | — | Ctrl+P |

If your keyboard uses F2 as a media key, press Fn+F2 or use the alternative capture shortcut. Global shortcuts can be changed in the settings.

Editor tools: select (**0**), arrow (**1**), rectangle (**2**), line (**3**), freehand (**4**), text (**5**), pixelate (**6**), numbered marker (**7**), filled rectangle (**8**), highlighter (**9**), crop (**C**), stamp (**S**), spotlight (**F**).

### Menu and editor actions

Right-click the menu bar or tray icon to access delayed capture (**Mit Verzögerung aufnehmen**), reopen the last screenshot (**Letzten Screenshot bearbeiten**), open one of the last ten screenshots from the current session (**Letzte Screenshots**), open the save folder, or change settings.

- **Recognize text:** Click **Text** in the editor, then select words by clicking or dragging. **Schnell schwärzen** (Quick redact) covers detected email addresses, phone numbers, and IBANs. macOS uses Apple Vision; Windows uses its built-in OCR with the languages available on the system.
- **Pin:** Click the pin button (**Anheften**) to keep the image above other windows. Scroll to zoom; double-click or press Esc to close it.
- **Record:** Choose **Bildschirmaufnahme starten (MP4)** and select a region. Click the menu bar or tray icon, or use the recording shortcut, to stop.
- **Create a PDF guide:** In the editor, click **Schritt +** and enter a one-line description for each step. Then right-click the app icon and choose **Anleitung erstellen (PDF)…** to set a title, reorder or remove steps, and create the PDF.

### Windows command line

```powershell
.\windows\publish\HasiShot.exe --region
.\windows\publish\HasiShot.exe --fullscreen
.\windows\publish\HasiShot.exe --record
.\windows\publish\HasiShot.exe --reopen
.\windows\publish\HasiShot.exe --settings
```

If HasiShot is already running, a second instance forwards the command to the running one.

## Development

```text
Sources/HasiShot/          macOS application (Swift, AppKit)
Sources/HasiShotCore/      macOS annotation, rendering, and export logic
Tests/HasiShotCoreTests/   Swift core tests
Resources/                 macOS Info.plist and app icon
windows/HasiShot.App/      Windows application (C#, WPF)
windows/HasiShot.Core/     Windows core logic
windows/HasiShot.Core.Tests/  C# core tests
windows/installer/         Windows installer (Inno Setup)
scripts/                   Build, packaging, signing, and release scripts
docs/superpowers/          Original design documents and implementation plan (German)
```

### Tests

macOS:

```bash
swift test --scratch-path "$HOME/Library/Caches/hasishot-build"

# Render the overlay, editor, and exports to PNG files for visual inspection
swift build --scratch-path "$HOME/Library/Caches/hasishot-build"
~/Library/Caches/hasishot-build/debug/HasiShot --selftest /tmp/hasishot-selftest
```

C# core tests (Windows, macOS, or Linux):

```bash
dotnet test windows/HasiShot.Core.Tests --nologo
```

Regenerate the macOS app icon from the repository root on a Mac:

```bash
swift scripts/make-icon.swift
```

### Packaging

Create a macOS disk image:

```bash
scripts/build-app.sh
scripts/make-dmg.sh "$HOME/Library/Caches/hasishot-build/HasiShot.app"
```

Add `--notarize` to notarize the disk image. This requires a Developer ID certificate and the environment variables `ASC_KEY_PATH` (path to a .p8 key), `ASC_KEY_ID`, and `ASC_ISSUER_ID`. Disk images are written to `dist/`.

## Continuous integration and releases

- [`.github/workflows/ci.yml`](.github/workflows/ci.yml) runs the C# core tests on Ubuntu for pull requests and pushes to `main`.
- [`.github/workflows/release.yml`](.github/workflows/release.yml) runs when a `v*` tag is pushed or when started manually. It tests and builds the macOS DMG and the Windows installer, and creates a GitHub release for version tags.

Signed releases use the `release-signing` GitHub environment. The macOS build reads `MAC_CERT_P12`, `MAC_CERT_PASSWORD`, `ASC_KEY_P8`, `ASC_KEY_ID`, and `ASC_ISSUER_ID` from that environment; without signing credentials, it builds an unsigned DMG. `scripts/import-devid-cert.sh` stores the macOS certificate and its password in that environment for this repository. Windows signing uses Microsoft Artifact Signing through OpenID Connect and is configured for Hasi Elektronic's own Azure account; forks need to adapt or remove those signing steps.

To publish a new version, run the following on an up-to-date, clean `main` branch on macOS, with [GitHub CLI](https://cli.github.com/) installed:

```bash
git config user.name "Your Name"
git config user.email "YOUR-ID+YOUR-USERNAME@users.noreply.github.com"

scripts/release.sh 1.13.0 "Short description"
```

The script updates the version on a new branch, runs the Swift tests, and opens a pull request. It requires a GitHub noreply address for both the commit author and committer. After merging the pull request:

```bash
git switch main
git pull --ff-only origin main
scripts/release.sh --tag 1.13.0 "Short description"
```

## License

HasiShot is released under the [MIT License](LICENSE). © 2026 Hasi Elektronic (Hamdi Güncavdi).
