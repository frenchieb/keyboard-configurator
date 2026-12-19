# Keyboard configurator

A browser keymap editor, in the style of VIA, for keyboards whose own configurator only runs on
Windows (or is awkward on a Mac). It supports **LDN dual-mode keyboards** such as the **JRIS65**, and
the **Qwertykeys QK60** (view and back up only, for now).

**Open it:** https://frenchieb.github.io/keyboard-configurator/

Needs Chrome or Edge on a desktop computer (WebHID). Safari and Firefox can't talk to USB keyboards,
but **Try demo** works in any browser.

## What it does

- Reads all 8 layers from the keyboard and draws them on the board.
- Click a key, pick a new action, and it's saved straight to the keyboard and read back to check it.
- Actions: letters, modifiers, F1–F24, navigation, keypad, media, mouse clicks/wheel/pointer,
  layers (hold, switch, toggle), macros, Bluetooth host switching and sleep, battery readouts,
  Win-key lock, and raw 8-byte entries for anything else.
- Undo, put a key back, revert everything since connecting.
- Backups in LDN's own `.Fl_Cfg` format (one layer) or a `.json` of every layer, and loading them back.
- A key tester that lights up each key as you press it.

**QK60** (by USB cable; 05AC:0256): reads all 4 layers and shows them on the real QK60 layout, with
the key tester and `.bin` / `.json` backups. Editing is switched off until the write commands have been
tested on a real board; see `docs/qk60.md`. Only the two read commands can be sent.

Nothing is sent anywhere except to the keyboard: the page talks to the keyboard directly from your
browser. On LDN boards it only ever sends three commands (read device name, read a layer, write a
layer). Board settings, Bluetooth pairings, macros and firmware are never touched.

## Run it locally

WebHID only works on HTTPS or `localhost`, so serve the folder rather than opening the file:

```bash
python3 -m http.server 8765 --bind 127.0.0.1
```

then open http://127.0.0.1:8765.

## Repository layout

| Path | What |
|---|---|
| `index.html` | the whole app (HTML, CSS and JS in one file; served by GitHub Pages) |
| `docs/ldn-protocol.md` | the LDN USB protocol as far as it's known |
| `docs/qk60.md` | the QK60's HID interfaces and configuration protocol (work in progress) |
| `tools/ldnhid/` | macOS command-line tool (Swift, IOKit) used to work out and test the protocol |
| `tools/qk60hid/` | read-only macOS tool (Swift, IOKit) that backs up a QK60's keymap layers |
| `tools/key-tester.html` | standalone key tester with chatter detection, for finding bad switches |
| `backups/jris65/` | factory layer 0 and layer 1 of a JRIS65 |

## Not affiliated

Unofficial. Not made by or affiliated with LDN, JRIS or VIA. Use at your own risk; download a backup
before changing keys.
