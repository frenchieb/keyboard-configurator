# LDN dual-mode keyboard protocol

Notes for LDN "bimodal" keyboards such as the JRIS65 (USB `0483:2020`). Worked out by reading LDN's
Windows configurator (`LDN_Bimodal_kb_tools.exe`, Embarcadero C++Builder, 32-bit) statically, without
running it, then checking each command on a real JRIS65. Addresses below refer to that executable.

**Confirmed on hardware:** `0x01` device info, `0x29` read function layer (layers 0–7), `0x2A` write
function layer (unchanged write, a real remap, and a restore, each read back byte-for-byte), and the
read-only connect sequence listed under "Connect".

## Device

- Normal mode: VID `0x0483`, PID `0x2020`, product `LDN_BIMODAL_KEYBOARD`, maker `LDN_STUDIO`.
- **PID `0x2021` is the bootloader (firmware update mode). Never send anything to it.** Holding the
  top-left key while plugging in forces bootloader mode.
- Configuration interface: interface 2, HID usage page `0x00FF`, usage `0x00FF`, 64-byte input and
  output reports, no report ID (Windows writes 65 bytes with report ID `0x00`; the 2.4G/BLE path uses
  report ID `0x06`, see the send function at `0x4445e8`).
- The firmware also sends unsolicited reports, for example `0x49` (status) when the layer changes.

## Packet (64 bytes, little-endian bit fields)

| Bytes | Bits | Meaning |
|---|---|---|
| 0–3 (u32) | 0–3 | packet type, `2` |
|  | 4–9 | data length in this packet (bulk: up to 52) |
|  | 10–31 | total transfer length (bulk) |
| 5 | | **command** (always below `0x4B`) |
| 8–11 (u32) | 0–1 | bulk chunk flag: `0` first, `1` middle, `2` last |
|  | 2–21 | bulk chunk index |
|  | 22–31 | bulk parameter (for example the layer number) |
| 12… | | bulk data, 52 bytes per packet |

Short commands (`0x444654`): byte 5 = command, byte 8 = arg8, bytes 9–10 = arg16, bytes 11–14 = arg32.
Bulk transfers (`0x44470c`, wrapper `0x434e9c`) use the header above. Replies have the same layout,
with the command in byte 5.

## Commands

| cmd | dir | size | meaning | status |
|---|---|---|---|---|
| `0x01` | read | | device info; ASCII name at byte 8 ("JRIS65") | confirmed |
| `0x1F` | read | 9 | key scan settings: debounce ms, hold-trigger ms (u16), combo window ms (u16), master sleep s | read only |
| `0x20` | write | 9 | write the `0x1F` block | not used |
| `0x21` | read | 149 | Bluetooth channels (8 × host MAC etc.) | read only; **contains host MACs** |
| `0x22` | write | 136 | Bluetooth configuration | not used |
| `0x26` | read | 1 | unknown single byte (`01`) | read only |
| `0x27` | read | 2813 | physical layout: matrix size, key rectangles on a 24-units-per-key grid | read only |
| `0x28` | read | 10 | layer manager state (layers on/off, default layer) | read only |
| `0x29` | read | 1536 | **function layer** N (arg8 = layer 0–7) | confirmed |
| `0x2A` | write | 1536 | **write function layer** N (bulk param = layer); no ack, saved immediately | confirmed |
| `0x2B` | read | 1520 | trigger layer N (Fn/combo/tap-dance/two-in-one/hold definitions) | read only |
| `0x2C` | write | 1520 | write trigger layer | not used |
| `0x2D` | read | 27 | indicator-light action config | read only |
| `0x2E` | write | 27 | write indicator-light action config | not used |
| `0x2F` | read | 1281 | lighting block (see below) | read only |
| `0x30` | write | 10 | write the `0x28` layer manager block | not used |
| `0x32`–`0x38`, `0x3A` | short | | live backlight controls (see below) | `0x3A` sent once, no effect on a JRIS65 |
| `0x3B`/`0x3C`/`0x3D` | | 13 / short / 624 | custom per-key colour groups and pictures | not used |
| `0x3E`, `0x3F`, `0x40` | write | 81, 24, 128 | ambient light, indicators, WS2812 per-LED settings | not used |
| `0x02`, `0x03`, `0x07`, `0x0B`, `0x41`–`0x48`, `0x4A` | | | firmware update, bootloader, defaults, MAC changes and other unknowns | **never send** |

The official tool sends this read sequence every time it connects (`0x431238`):
`1F, 21, 26, 27, 28, 29 (current layer), 2B (current trigger layer), 2F, 2D`.

## Function layer (1536 bytes = 192 slots × 8 bytes)

Same as LDN's `.Fl_Cfg` files minus their 4-byte magic `52 27 69 23`.
Each slot is a **press action** (4 bytes) followed by a **release action** (4 bytes): `[type, a, b, c]`.
Most keys repeat the same action in both halves.

Action types (from the configurator's decoder, jump table at `0x40f102`; names from `Language/English.ini`
2000–2069 and 4143–4192):

| type | action |
|---|---|
| `00` | transparent (falls through to the layer below) |
| `01` | disabled |
| `02` | HID keyboard usage `a` |
| `03` | consumer (media) usage `a | b<<8`, e.g. `cd` play/pause |
| `05`/`06`/`07` | mouse left / middle / right click |
| `08`/`09` | wheel up / down, `a` lines |
| `0a`–`0d` | pointer up / down / left / right, `a` px |
| `0e` | switch to function layer `a` |
| `0f` | open (`b=1`) or close (`b=0`) layer `a` |
| `10` | toggle layer `a` |
| `11` | switch to trigger layer `a` |
| `12` / `13` | run macro group `a` from step `b|c<<8` / stop macro |
| `14`–`18` | macro-only steps (jump, delay, random delay, key press/release) |
| `1b` | Bluetooth: reset all config including MAC |
| `1c` | Bluetooth: delete all pairings |
| `1d` | Bluetooth: restart module |
| `1e` | Bluetooth: switch to host channel `a` (0–7) |
| `1f` | Bluetooth: sleep |
| `20`/`21`/`22` | type paired host count / current channel / host MAC |
| `23`/`24`/`25` | update battery reading / type battery % / type battery voltage |
| `26` | restart keyboard firmware |
| `27`–`2c`, `35`, `39`, `3a` | backlight: prev/next/set effect, on/off/toggle, brightness ±, temporary effect, speed ± |
| `2d`–`32` | ambient light group `a`: prev/next/set effect `b`/on/off/toggle |
| `33`/`34`/`36` | indicator `a` on/off, indicator action |
| `37` | music rhythm off/on/toggle (`a` = 0/1/2) |
| `38` | Win key lock: `a` 0 unlock / 1 lock / 2 toggle; `b` 1 left / 2 right / 3 both |

Hold-for-layer (how the factory Fn key works): on layer 0 the slot is `0e 01 01 00 | 00 00 00 00`
(switch to layer 1 on press) and the same slot on layer 1 is `00 00 00 00 | 0e 00 00 00`
(switch back to layer 0 on release).

### JRIS65 slot order

| Row | Slots |
|---|---|
| 0 | 0 Esc, 1–12 `1`…`=`, 13 Backspace, 14 Del position |
| 1 | 15 Tab, 16–27 `Q`…`]`, 28 `\`, 29 PgUp position |
| 2 | 30 Caps position (Fn), 31–41 `A`…`'`, 42 Enter, 43 PgDn position |
| 3 | 44 Left Shift, 45–54 `Z`…`/`, 55 Right Shift position, 56 Up, 57 End position |
| 4 | 58 Ctrl, 59 Opt, 60 Cmd, 61 Space, 62–63 right of space, 64–66 ← ↓ → |

Factory layer 1 on the JRIS65: Ctrl/Opt/Cmd = Bluetooth host 1/2/3 (`1e 00/01/02`), Z = Bluetooth sleep (`1f`),
U = restart firmware (`26`). Factory backups are in `backups/jris65/`.

## Lighting block (`0x2F`, 1281 bytes)

Not useful on a JRIS65 (no LEDs), kept for other LDN boards. Byte 0 = number of effects (24: 16 built-in,
8 custom), 1 = current effect, 2 = master light switch, 3 = physical brightness (0–255), 4–6 = R/G/B channel
level (0–100). Built-in effects are 20-byte records from offset 7: speed u16 at +0 with min/max at +2/+4,
parameter at +6 with min/max at +7/+8. Custom groups are 12-byte records from offset `0x3E6`.
Live controls (`0x4388a8`): `32` brightness, `33`–`35` R/G/B, `36` effect, `37` speed (u16), `38` parameter,
`39` centre point (sub 0/1, u16), `3A` master switch; all in byte 8 unless noted.
