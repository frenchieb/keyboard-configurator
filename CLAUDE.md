# Notes for working on this repo

## What this is

A single-file WebHID keymap editor (`index.html`), published with GitHub Pages from the root of `main`.
No build step, no dependencies (Google Fonts is the only external request). Keep it that way unless a
second keyboard makes a split worthwhile.

## Safety rules (these keyboards can be bricked or wiped)

- Only send commands that are confirmed on real hardware. The page enforces an allow-list
  (`ALLOWED` in `index.html`; `ALLOWED` in `tools/ldnhid/main.swift`; `QK_ALLOWED` in `index.html` and
  `READ_OPCODES` / `WRITE_OPCODES` in `tools/qk60hid/main.swift`: `04 10`, `04 02`, `04 18`, `04 11`, `04 F0`). Add to it only after testing.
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

1. **LDN protocol:** `shortPacket`, `bulkPackets`, `parseBulk`; `HidLink` (WebHID), `SimLink` (demo
   board in memory, with the JRIS65 factory layers embedded as base64); `LdnBoard` (`info`, `readLayer`,
   `writeLayer` = write + read back + compare).
2. **QK60 protocol:** `qkCmd`, `QkLink` (feature reports; `QK_ALLOWED` = keymap opcodes only, data packets
   only during a write), `QkSim` (demo with a keymap read from a real QK60; also simulates the board being
   out of step after a write), `QkBoard` (`command` = send until the echoed acknowledgement, resyncing with
   `04 02`; `writeLayer` = QK Config's sequence + read back + compare).
3. **Key actions:** LDN: `act()` / `describe()` turn 8-byte slots into labels, `CATS` = picker.
   QK60: `QKS` / `qkDescribe()` for 1-byte codes, `QK_CATS`.
4. **Layouts:** `LDN_LAYOUT` (16 × 5) and `QK_LAYOUT` (15 × 5) = `[slot, x, y, width, position name,
   style]` in key units.
5. **Board definitions:** `DEFS` = `{ldn, qk60}` with layer count and size, bytes per key, layout,
   picker, describe, `same` (compare values; QK60 treats `00` and `03` as the same empty key), `canWrite`,
   WebHID filter, link/sim/board factories, tester mapping, file names.
   `DEF` is the current one; `start(def, link, demo)` switches to it.
6. **UI:** `render()` redraws everything from state; `assign()` is the one path that writes keys
   (warnings, busy lock, undo record, refuses when `!DEF.canWrite`).

Test with **Try demo** (pick the board next to it; no hardware needed); `window.__ldn` exposes `cur`,
`orig`, `def`, `describe`, `qkDescribe` for checks in the browser console.

## Adding another keyboard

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
