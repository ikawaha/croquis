# Using croquis

[README](../../README.md) | 日本語: [使い方](../ja/usage.md)

The screens of croquis are in Japanese. This page gives the words on the screen as they are, with their meaning.

- [Keys that work from any app](#keys-that-work-from-any-app)
- [The capture button](#the-capture-button)
- [The names of the pictures](#the-names-of-the-pictures)
- [Share and trash](#share-and-trash)
- [Keys in croquis](#keys-in-croquis)
- [The list](#the-list)
- [The working folder](#the-working-folder)

## Keys that work from any app

While croquis runs, these keys work when you are in another app too. The first keys are the ones below; change them in croquis → 設定… (Settings, ⌘,).

| Key | Does |
|---|---|
| ⇧⌘5 | Take a part of the screen |
| ⌃⇧⌘5 | Take with a timer |
| ⇧⌘6 | Take the whole screen under the pointer |
| ⌥⇧⌘1 | Show the list |

You can give keys to ウインドウを撮る (take a window) and クリップボードの画像から (start from the image on the clipboard) too; they have none at first. ⇧⌘5 and ⇧⌘6 are also the keys of macOS's screenshots: to use them for croquis, turn off the ones of macOS in System Settings › Keyboard › Keyboard Shortcuts › Screenshots. A key that another app holds is shown as 使えません (cannot be used).

With ログイン時に起動 (open at login) on in the settings, croquis starts when you log in, without a window, and waits for the keys.

To take pictures, allow croquis in System Settings › Privacy & Security › Screen & System Audio Recording.

## The capture button

The button in the middle of the top of a drawing's window chooses how to take a picture and takes it. 範囲を撮る (take a part) on the left starts at once; ▾ chooses the whole screen, a part, a window, the timer, the image on the clipboard, or an image file.

## The names of the pictures

A picture is named by the titles of the windows seen in the part taken: from the front window back, until the part is all hidden, joined by 「と」 ("and"), for example 「Cursor と sudachi」. A window taken alone (ウインドウを撮る, or ␣ while choosing a part) gives its title, or the name of its app when it has none. When no window with a title is seen, and for a drawing started from the clipboard or a file, there is no name, and the date and time are shown. The name is shown under the thumbnail in the list, in the title and the bottom bar of the window, and is the name of the files saved.

## Share and trash

At the top right of a drawing's window are share and trash.

- Share: hands the image with the marks to macOS's sharing (AirDrop, Mail, Notes, Photos…), as a file of the format on the tab below
- Trash: moves the drawing from the working folder to the Trash of macOS and closes the window. It can be put back from the Trash. ゴミ箱に入れる (move to Trash) in the list's context menu does the same

Undo, copy and save sit to their left, as pictures only (⌘Z, ⌘C, ⌘S). Save is also 保存… in the File menu and at the top of the share menu. The share menu is croquis's own: 保存… (save) and コピー (copy), the sharing services of this Mac, then 機能拡張を編集… (edit extensions).

## Keys in croquis

| Key | Does |
|---|---|
| ⌘N | Take a part of the screen (␣ for a whole window, esc to stop) |
| ⇧⌘N | Take a window: the screens dim and the window under the pointer is outlined; a click takes that window alone, without its shadow, even where other windows cover it. esc, or a click where there is no window, stops |
| ⌥⌘N | Take with a timer: choose a part, and it is taken after a countdown (5 seconds at first, set in the settings). Menus can be opened during the countdown |
| ⇧⌘V | Start from the image on the clipboard |
| ⌘O | Open an image |
| ⌘L | The list |
| ⌘C | Copy the image with the marks |
| ⌘S | Save the image with the marks: choose the place and the format, PNG, JPEG, HEIC or TIFF. JPEG and HEIC have a quality too, which the next save starts from. Dragged and shared JPEG and HEIC have the quality 0.85 |
| ⌘Z | Undo |
| V・A・T | Select and move, arrow, text |
| R・U・O・L | Rectangle, rounded rectangle, ellipse, line (one button in the column on the left; press it again to choose) |
| P・H | Pen, highlighter |
| S・M・C | Label, mosaic, crop |
| 1・2・3 | Line weight |

The bar at the bottom of the window has, from the left, the zoom and the name, the tab to drag in the middle, and the size of the image that goes out on the right.

- Drag the picture on the tab to hand the image with the marks to another app, as a file of the tab's format (.png and so on)
- Click the format on the tab to choose it: PNG, JPEG, HEIC or TIFF. It is the format for dragging and sharing and the first one offered when saving, and is kept for next time. Copy (⌘C) is always PNG
- Change the zoom in the View menu (⌘+ in, ⌘- out, ⌘0 fit the window) or with the zoom in the bar. A picture larger than the window scrolls. The size of the image that goes out stays

With select and move (V), a click picks one mark, and a drag from an empty place picks the marks the box touches. ⇧-click picks or unpicks one; ⇧ with a box adds. ⌘A picks all. Marks picked together move together, change color and weight together, are deleted together with ⌫, and come back with one ⌘Z.

The crop tool (C) crops and resizes. When chosen, a bar appears over the image.

- The switch on the left chooses 切り抜き (crop) or サイズ変更 (resize). The middle shows width x height; on the right are キャンセル (cancel) and 適用 (apply)
- Crop: the whole image (or the range cropped before) is the range. Change its size at the corners, one edge at the middle of the edge, its place from inside, or drag to choose it again. The width and height can be typed too. A range of the whole image is no crop
- Resize: change the size of the image that goes out with the width and height, or with − , the slider and ＋ below. The ratio stays. The picture is shown at that size. The marks stay at the original size in the working folder, and only copy, drag and save use the new size
- 適用 (↩) sets the range and the size together; キャンセル (esc) leaves them as they were. Either way, the tool before comes back. ⌘Z undoes both together
- A click on the size at the bottom right of the window (for example 882 x 576) opens resize too

## The list

The list (⌘L) shows the drawings in the working folder, newest first.

- Double-click to open one
- Click to pick one, ⌘-click to add or remove, ⇧-click to pick up to it. Drag from an empty place to pick what the box surrounds (adding with ⌘ or ⇧). Drag the box near the top or bottom edge and the list scrolls. ⌘A picks all; esc unpicks
- ⌫ (or ⌘⌫), or the trash at the top right, moves what is picked to the Trash of macOS. A mistake is undone with 元に戻す (undo) in the notice that appears, or ⌘Z, until croquis quits; this works for the trash of a drawing's window too. Their open windows close. The pin at the top right pins or unpins what is picked
- ピンで残す (keep with a pin) keeps a drawing from being deleted after its days. A pinned one has an orange edge and mark, and shows ピン（消えません） (pinned, not deleted); the others show the days left
- The context menu acts on all that is picked

## The working folder

At first, `~/Documents/croquis`; change it in the settings, together with the days after which a drawing without a pin is deleted (30 at first). Each drawing is a folder named `<date and time>-<letters>.cqi`, with these files. croquis does not touch other files in the folder.

| File | Holds |
|---|---|
| `image.png` | The whole picture as taken, without marks or crop |
| `document.json` | The marks, the crop range, the size that goes out, the pin, and when it was made and changed |
| `preview.png` | The image with the marks, for the list and for dragging |
