# Sticky notes

A pad of sticky notes stuck to the Serpantinum desktop.

- Click a sheet and type directly on the paper. Text wraps and shrinks to fit, and input stops when the sheet is full.
- Press **Enter** to save, **Shift+Enter** for a new line, and **Esc** to cancel.
- Click a saved note to edit it again.
- Press and hold anywhere on the pad, then drag to peel the sheet. The peel follows the drag direction: drag right to peel from the left, left to peel from the right, up to peel from the bottom, or diagonally for a corner. You can keep dragging after the pointer leaves the pad while the button is held.
- Release mid-peel and the sheet falls back with a small settle. Hold still and it slowly sags. Pull all the way to tear the sheet off; it floats away and the blank sheet underneath becomes the next note.
- Choose **Roll / curl** or **Flip over the stack** as the peel style in the desktop widget editor.

## Install

From the marketplace, or in a terminal:

```sh
serpantinum plugin install spectra142/sticky-notes
```

Then right-click the desktop, open the widget editor, and add **Sticky Notes**.

For local development:

```sh
git clone https://github.com/spectra142/sticky-notes
cd sticky-notes
serpantinum plugin link .
```

## Requirements

Only Serpantinum 2.8.0 or newer. No external programs are needed.

## Where notes are saved

Everything is kept in the plugin's data directory:

- Current note: `~/.local/share/serpantinum/plugin-data/spectra142.sticky-notes/<widgetId>.json` — one file per pad, so multiple pads keep separate notes.
- Torn-off notes, with the date and time: `~/.local/share/serpantinum/plugin-data/spectra142.sticky-notes/history.md`

The current note is saved after every edit so it survives a shell restart. Tearing a note appends it to the Markdown history file before clearing the new sheet.

## Permissions

None. The plugin only writes its own files in its plugin data directory.

## Fonts

Kalam and Aref Ruqaa are bundled under the SIL Open Font License 1.1. Their licence texts are in `fonts/OFL-Kalam.txt` and `fonts/OFL-ArefRuqaa.txt`.
