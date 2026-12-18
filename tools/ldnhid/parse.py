"""Reassemble an `ldnhid send 29 <layer>` log into a layer backup and list its keys.

Usage: python3 parse.py read29_l0.log [read29_l1.log ...] [--ini-dir "/path/to/LDN Software"]

Writes layer<N>_backup.Fl_Cfg (4-byte magic + 1536 bytes) for each log, in the order given.
With --ini-dir, key names come from LDN's own KeyBoardCode.ini / MediaKeyCode.ini.
"""
import os, re, struct, sys


def reassemble(log):
    chunks, total = {}, None
    for line in open(log):
        m = re.search(r' IN  id=0 len=64  (.*)$', line)
        if not m:
            continue
        b = bytes.fromhex(m.group(1).replace(' ', ''))
        if b[5] != 0x29:
            continue
        d0 = struct.unpack_from('<I', b, 0)[0]
        d8 = struct.unpack_from('<I', b, 8)[0]
        ln, total, idx, flag = (d0 >> 4) & 0x3f, d0 >> 10, (d8 >> 2) & 0xfffff, d8 & 3
        chunks[idx] = (flag, b[12:12 + ln])
    data = b''.join(chunks[i][1] for i in sorted(chunks))
    assert sorted(chunks) == list(range(len(chunks))), 'missing chunk'
    assert chunks[0][0] == 0 and chunks[max(chunks)][0] == 2, 'bad flags'
    assert len(data) == total == 1536, (len(data), total)
    return data


def load_ini(path, encoding):
    names = {}
    if os.path.exists(path):
        for line in open(path, encoding=encoding, errors='replace'):
            m = re.match(r'0x([0-9A-Fa-f]+)=(.*)', line.strip())
            if m:
                names[int(m.group(1), 16)] = m.group(2).strip()
    return names


args = sys.argv[1:]
ini_dir = None
if '--ini-dir' in args:
    i = args.index('--ini-dir')
    ini_dir = args[i + 1]
    del args[i:i + 2]
codes = load_ini(os.path.join(ini_dir, 'KeyBoardCode.ini'), 'gb18030') if ini_dir else {}
media = load_ini(os.path.join(ini_dir, 'MediaKeyCode.ini'), 'utf-8') if ini_dir else {}
codes.update({0xE0: 'LCtrl', 0xE1: 'LShift', 0xE2: 'LAlt/Opt', 0xE3: 'LGui/Cmd',
              0xE4: 'RCtrl', 0xE5: 'RShift', 0xE6: 'RAlt/Opt', 0xE7: 'RGui/Cmd'})

for layer, log in enumerate(args):
    data = reassemble(log)
    open(f'layer{layer}_backup.Fl_Cfg', 'wb').write(b"R'i#" + data)
    print(f'== layer {layer}: 1536 bytes OK, saved layer{layer}_backup.Fl_Cfg')
    for s in range(192):
        e = data[8 * s:8 * s + 8]
        if e == bytes(8):
            continue
        t, c = e[0], e[1] | (e[2] << 8)
        name = codes.get(c, '?') if t == 2 else media.get(c, '?') if t == 3 else '?'
        extra = '' if e[:4] == e[4:] else f'  [press/release differ: {e.hex()}]'
        print(f'{s:3d}: t{t:02x} {c:04x} {name}{extra}')
