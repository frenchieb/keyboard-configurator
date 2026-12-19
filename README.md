# Keyboard configurator

A browser keymap editor, in the style of VIA, for keyboards whose own configurator only runs on
Windows (or is awkward on a Mac). It supports **LDN dual-mode keyboards** such as the **JRIS65**, and
the **Qwertykeys QK60**.

**Open it:** https://frenchieb.github.io/keyboard-configurator/

Needs Chrome or Edge on a desktop computer (WebHID). Safari and Firefox can't talk to USB keyboards,
but **Try demo** works in any browser.

## Compatible keyboards

| Keyboard | Connect with | USB ID | Layers | Status |
|---|---|---|---|---|
| **LDN JRIS65** | USB cable | `0483:2020` | 8 | Full keymap editing. Tested on a real board. |
| **Qwertykeys QK60** | USB cable, in wired mode | `05AC:0256` | 4 | Full keymap editing. Reads and writes tested on a real board. |

- **Other LDN dual-mode boards** that use `0483:2020` will connect, but they're drawn with the JRIS65's
  65% layout and haven't been tested.
- **QK60:** the 2.4G dongle and Bluetooth can't configure the board (Qwertykeys' own app can't either), so
  plug in the cable. The board needs the firmware Qwertykeys' QK Config for Mac works with; it shows up as
  "USB DEVICE" (`05AC:0256`).
- **Not supported yet:** other Qwertykeys boards (QK65, QK75, QK80, QK100 and so on). QK Config supports
  them, but they use other USB IDs and layouts and haven't been looked at.

Your board missing? See "Adding another keyboard" in `CLAUDE.md` for how a new one gets worked out.

## What it does

**JRIS65 (LDN):**

- Reads all 8 layers from the keyboard and draws them on the board.
- Click a key, pick a new action, and it's saved straight to the keyboard and read back to check it.
- Actions: letters, modifiers, F1–F24, navigation, keypad, media, mouse clicks/wheel/pointer,
  layers (hold, switch, toggle), macros, Bluetooth host switching and sleep, battery readouts,
  Win-key lock, and raw 8-byte entries for anything else.
- Undo, put a key back, revert everything since connecting.
- Backups in LDN's own `.Fl_Cfg` format (one layer) or a `.json` of every layer, and loading them back.
- A key tester that lights up each key as you press it.

**QK60:** reads all 4 layers and shows them on the real QK60 layout. Click a
key and pick letters, modifiers, F1–F24, navigation, shifted symbols, media, lighting, layers (MO/TG 0–3)
or Bluetooth/2.4G; each change is written and read back. Undo, revert, the key tester and `.bin` /
`.json` backups work too. It only sends the keymap commands QK Config uses (see `docs/qk60.md`); lighting
setup, macros, settings and firmware are never touched.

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
| `docs/qk60.md` | the QK60's HID interfaces, layout and keymap protocol |
| `tools/ldnhid/` | macOS command-line tool (Swift, IOKit) used to work out and test the protocol |
| `tools/qk60hid/` | macOS tool (Swift, IOKit) that backs up QK60 keymap layers and changes keys (backs up and reads back) |
| `tools/key-tester.html` | standalone key tester with chatter detection, for finding bad switches |
| `backups/jris65/` | factory layer 0 and layer 1 of a JRIS65 |

## Not affiliated

Unofficial. Not made by or affiliated with LDN, JRIS or VIA. Use at your own risk; download a backup
before changing keys.

## License

[MIT](LICENSE).
