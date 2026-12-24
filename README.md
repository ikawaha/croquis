<p align="center">
  <img src="assets/icon.png" width="128" height="128" alt="croquis: a detail of Thomas Jones Barker's drawing of a boy writing or sketching">
</p>

<h1 align="center">croquis</h1>

<p align="center">
  <strong>Take a part of the screen, draw arrows and labels on it, and hand it on.<br>A quiet screenshot tool for macOS that keeps your marks editable.</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-%E2%89%A526-000000" alt="macOS ≥ 26">
  <img src="https://img.shields.io/badge/swift-%E2%89%A56.2-F05138" alt="Swift ≥ 6.2">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-AGPL--3.0-blue.svg" alt="License: AGPL-3.0"></a>
</p>

<p align="center">
  English | <a href="README.ja.md">日本語</a>
</p>

---

croquis is a screenshot app for macOS. Take a part of the screen, a window or the whole screen with a key from any app, draw arrows, text, shapes, labels and mosaics on it, and hand it to another app by copy, drag or save. The screens are in Japanese.

<p align="center">
  <img src="assets/screenshots/editor.png" width="800" alt="A drawing in croquis: the tools in the column on the left, a form taken from a web page with an arrow, labels, text, a rounded rectangle, a highlighter line and a mosaic over an email address, and the bar at the bottom with the zoom, the name, the tab to drag and the size">
</p>

## Why

A screenshot with a few marks is often the quickest way to say something. But the marks are usually burned in at once, and the pictures pile up in a folder.

- **Marks stay editable** — a drawing keeps the picture as taken and its marks apart, so you can open it again and move, change or remove the marks, or crop it again.
- **Only the finished image goes out** — copy, drag and save hand on the image with the marks burned in. What is under a mosaic cannot be taken out.
- **No pile-up** — drawings without a pin are deleted from the working folder 30 days after they were last changed. Pin the ones to keep.
- **From any app** — the keys work while you are in other apps, and a picture is named by the windows in it.

```mermaid
flowchart LR
  K["⌨️ a key from any app"] --> T["📷 take: a part · a window · the screen · with a timer"]
  T --> E["✏️ draw: arrows · text · shapes · labels · mosaic · crop"]
  E <--> W[("📁 working folder<br>picture + marks, editable")]
  E --> O["📋 copy · 🖱️ drag · 💾 save · 📤 share"]
  W -.->|"after 30 days, unless pinned"| X["deleted"]
```

## Features

- **Ways to take** — a part of the screen (␣ for a whole window), a window alone even where others cover it, the whole screen under the pointer, a part after a countdown, the image on the clipboard, or an image file.
- **Tools** — select and move (several at once, with a box or ⇧-click), arrow, text, rectangle, rounded rectangle, ellipse, line, pen, highlighter, labels (OK, NG, ?, 注意), mosaic, and crop with resize. Three line weights and a choice of colors.
- **Names from the windows** — a picture is named by the titles of the windows seen in it, such as 「Cursor と sudachi」.
- **Hand it on** — copy (PNG), drag the tab at the bottom of the window, save as PNG, JPEG, HEIC or TIFF, or share with AirDrop, Mail and the rest. Resize what goes out without changing the drawing.
- **The list** — the drawings in the working folder as thumbnails, with pins, the days left, box selection, and a trash that can be undone.
- **Your own keys** — choose the keys in the settings; croquis can start at login and wait without a window.

## Installation

croquis is not distributed yet: build it from the source. It needs macOS 26 or later on Apple silicon, and Swift 6.2 or later; the Xcode Command Line Tools are enough.

The install script clones the source into a temporary folder, builds it and puts `croquis.app` in `~/Applications`:

```sh
curl -fsSL https://raw.githubusercontent.com/ikawaha/croquis/main/install.sh | sh
```

Set `CROQUIS_REF` to build a branch or a tag other than `main`. To build it yourself instead:

```sh
git clone https://github.com/ikawaha/croquis.git
cd croquis
./build.sh install    # builds build/croquis.app and copies it to ~/Applications
```

`./build.sh` alone builds `build/croquis.app` only, and `./test.sh` runs the tests. The first time you take a picture, allow croquis in System Settings › Privacy & Security › Screen & System Audio Recording.

## Quick Start

Open croquis, and take a part of the screen with ⇧⌘5:

| Key | Does |
|---|---|
| ⇧⌘5 | Take a part of the screen |
| ⌃⇧⌘5 | Take with a timer |
| ⇧⌘6 | Take the whole screen under the pointer |
| ⌥⇧⌘1 | Show the list |

⇧⌘5 and ⇧⌘6 are also macOS's screenshot keys: turn those off in System Settings › Keyboard › Keyboard Shortcuts › Screenshots, or choose other keys in croquis → 設定… (Settings, ⌘,). Draw on the picture, then drag the tab at the bottom of the window into another app, or copy it with ⌘C.

## Documentation

[Using croquis](docs/en/usage.md) tells all the keys, the tools, the list and the files of the working folder ([in Japanese](docs/ja/usage.md)).

## License

[AGPL-3.0-or-later](LICENSE)

The pictures of the tools are [Phosphor Icons](https://phosphoricons.com) (bold) under the MIT license ([LICENSE-phosphor.txt](LICENSE-phosphor.txt), also carried in the app), and five drawn for croquis in the same weight.

---

<sub>The icon is a detail of <i>Boy Writing or Sketching</i> (c. 1830) by Thomas Jones Barker, in the public domain; the image is from the Art Institute of Chicago under CC0 (<a href="https://www.artic.edu/artworks/95703">1922.1078</a>).</sub>
