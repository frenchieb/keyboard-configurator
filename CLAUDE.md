# Notes for working on this repo

## What this is

A single-file WebHID keymap editor (`index.html`), published with GitHub Pages from the root of `main`.
No build step, no dependencies (Google Fonts is the only external request). Keep it that way unless a
second keyboard makes a split worthwhile.

## Safety rules (these keyboards can be bricked or wiped)

- Only send commands that are confirmed on real hardware. The page enforces an allow-list
  (`ALLOWED` in `index.html`; `ALLOWED` in `tools/ldnhid/main.swift`; `ALLOWED_OPCODES` in
  `tools/qk60hid/main.swift`, read-only: `04 10`, `04 02`). Add to it only after testing.
- Never send anything to a bootloader / firmware-update PID (LDN: `0483:2021`).
- Never fuzz unknown commands. Work out what a command does from the vendor tool first.
- Before the first write of any new command type: back up what it changes, read before write,
  read back after, and ask the user before doing it on their keyboard.
- Raw device logs can contain Bluetooth MAC addresses of paired hosts. Don't commit them
  (`.gitignore` covers `*.log`, `rd_*`, `*.bin`).
- Don't commit vendor software or its files (copyright). Describe the protocol in `docs/` instead.

## Local-only files

`research/` (gitignored, may not exist on other machines) holds the raw logs, device reads and drafts
from the JRIS65 work. Some reads contain Bluetooth MAC addresses; never commit them.
`tools/ldnhid/ldnhid` is the compiled CLI (also gitignored; rebuild with `swiftc`).

## How `index.html` is organised

1. **Protocol:** `shortPacket`, `bulkPackets`, `parseBulk`; `HidLink` (WebHID), `SimLink` (demo board
   in memory, with the JRIS65 factory layers embedded as base64); `Board` (`info`, `readLayer`,
   `writeLayer` = write + read back + compare).
2. **Key actions:** `act()` / `describe()` turn 8-byte slots into labels; `CATS` defines the picker
   categories.
3. **Layout:** `LAYOUT` = `[slot, x, y, width, position name, style]` in key units (16 × 5 board).
4. **UI:** `render()` redraws everything from state; `assign()` is the one path that writes keys
   (warnings, busy lock, undo record).

Test with **Try demo** (no hardware needed); `window.__ldn` exposes `cur`, `orig`, `describe` for
checks in the browser console.

## Adding another keyboard (next: QK60, Bluetooth)

Start by identifying how the board is configured, read-only:

1. List its HID interfaces (VID/PID, usage pages). On macOS: `ioreg -r -c IOHIDDevice -l | grep -E
   'Product|VendorID|ProductID|PrimaryUsage'`, or adapt `tools/ldnhid` to list devices.
2. If it exposes usage page `0xFF60`, usage `0x61`, it runs QMK with VIA support. VIA's raw-HID
   protocol is public (dynamic keymap get/set, layout from the VIA JSON definition), so no reverse
   engineering is needed: write a VIA driver.
3. If not, find the vendor's configurator and work out its protocol the same way as
   `docs/ldn-protocol.md` (static analysis, read commands first).
4. Over Bluetooth, check whether macOS exposes the configuration interface at all (many boards only
   allow configuration over USB). WebHID can see Bluetooth HID devices the OS has paired, but vendor
   interfaces are often USB-only.

Then restructure lightly so each board is a definition: `{ name, filters (VID/PID/usage page),
layout, layer count, driver (readLayer / writeLayer / info), action decoder and picker categories }`,
and pick the definition from the device the user selects. Rename the page title and footer from
"LDN Keymap" to something neutral at that point.
