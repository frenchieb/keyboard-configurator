// qk60hid: talk to the QK60's vendor HID interface (05AC:0256 "USB DEVICE", usage page 0xFF13).
//
//   qk60hid read-layers <out.bin>                          read layers 0-3 (192 bytes each), 768 bytes in all
//   qk60hid set-key <layer> <index> <code hex> --confirm   change one key: back up, write the layer, read back
//   qk60hid write-layer <layer> <file.bin> --confirm       write a 192-byte layer backup, then read back
//
// Build: swiftc -O main.swift -o qk60hid   (macOS)
//
// Protocol: docs/qk60.md. Every message is a 64-byte feature report without a report ID.
// Safety: the only commands this tool can build are the ones QK Config sends to read and write the keymap:
//   04 10 LL 00 00 00 00 00 03   read layer LL (0-3), 3 data packets follow
//   04 02                        end of transfer
//   04 18                        begin write                 (write path only)
//   04 11 LL 00 00 00 00 00 03   write layer LL, 3 data packets follow
//   04 F0                        sent after a keymap write (apply)
// A write always backs up the layer first and reads it back after. Layer data must look like what the
// board itself returns (192 bytes, byte 191 = A5). It only opens 05AC:0256 / 0xFF13 made by "hfd.cn".
import Foundation
import IOKit.hid

let VID = 0x05AC, PID = 0x0256, USAGE_PAGE = 0xFF13, USAGE = 0x01, LAYER_BYTES = 192
let READ_OPCODES: Set<UInt8> = [0x10, 0x02]
let WRITE_OPCODES: Set<UInt8> = [0x18, 0x11, 0xF0]
var writing = false   // write opcodes are refused unless a write command was confirmed

func hex(_ b: [UInt8]) -> String { b.map { String(format: "%02x", $0) }.joined(separator: " ") }
func trimmed(_ b: [UInt8]) -> String {   // hex without trailing zeros, for readable logs
    var n = b.count; while n > 0 && b[n - 1] == 0 { n -= 1 }
    return n == b.count ? hex(b) : hex(Array(b[0..<max(n, 4)])) + " … (zeros)"
}
func prop(_ d: IOHIDDevice, _ k: String) -> Any? { IOHIDDeviceGetProperty(d, k as CFString) }
func fail(_ s: String, _ code: Int32 = 1) -> Never { print(s); exit(code) }

let args = CommandLine.arguments
let usage = """
usage: qk60hid read-layers <out.bin>
       qk60hid set-key <layer 0-3> <index 1-190> <code hex> --confirm
       qk60hid write-layer <layer 0-3> <file.bin> --confirm
"""
guard args.count >= 3 else { fail(usage) }
let mode = args[1]
switch mode {
case "read-layers": guard args.count == 3 else { fail(usage) }
case "set-key": guard args.count == 6, args[5] == "--confirm" else { fail(usage) }; writing = true
case "write-layer": guard args.count == 5, args[4] == "--confirm" else { fail(usage) }; writing = true
default: fail(usage)
}

// Match only the vendor interface (not the keyboard interfaces, which need Input Monitoring permission).
let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
IOHIDManagerSetDeviceMatching(mgr, [kIOHIDVendorIDKey: VID, kIOHIDProductIDKey: PID,
                                    kIOHIDPrimaryUsagePageKey: USAGE_PAGE, kIOHIDPrimaryUsageKey: USAGE] as CFDictionary)
let mgrRes = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
guard mgrRes == kIOReturnSuccess else { fail(String(format: "could not open HID manager: 0x%08x", mgrRes)) }
let devs = (IOHIDManagerCopyDevices(mgr) as? Set<IOHIDDevice>) ?? []
guard let dev = devs.first(where: {
    prop($0, kIOHIDPrimaryUsagePageKey) as? Int == USAGE_PAGE && prop($0, kIOHIDPrimaryUsageKey) as? Int == USAGE
}) else { fail("QK60 vendor interface (05AC:0256, usage page 0xFF13) not found. Is it plugged in by cable?") }
let maker = prop(dev, kIOHIDManufacturerKey) as? String ?? "", product = prop(dev, kIOHIDProductKey) as? String ?? ""
guard maker == "hfd.cn", product == "USB DEVICE" else { fail("unexpected device \"\(maker)\" / \"\(product)\"; refusing", 2) }
let openRes = IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone))
guard openRes == kIOReturnSuccess else { fail(String(format: "could not open device: 0x%08x", openRes)) }

func allowed(_ op: UInt8) -> Bool { READ_OPCODES.contains(op) || (writing && WRITE_OPCODES.contains(op)) }
func command(_ opcode: UInt8, _ arg: UInt8 = 0, packets: UInt8 = 0) -> [UInt8] {
    precondition(allowed(opcode), "opcode not allowed")
    var p = [UInt8](repeating: 0, count: 64)
    p[0] = 0x04; p[1] = opcode; p[2] = arg; p[8] = packets
    return p
}
func setReport(_ p: [UInt8], _ label: String) -> Bool {
    precondition(p.count == 64)
    print("\(label) \(trimmed(p))")
    let r = IOHIDDeviceSetReport(dev, kIOHIDReportTypeFeature, 0, p, p.count)
    if r != kIOReturnSuccess { print(String(format: "    set report failed: 0x%08x", r)) }
    return r == kIOReturnSuccess
}
func send(_ p: [UInt8]) -> Bool {
    precondition(p[0] == 0x04 && allowed(p[1]))
    return setReport(p, "OUT")
}
func receive() -> [UInt8]? {
    var b = [UInt8](repeating: 0, count: 64); var len: CFIndex = 64
    let r = IOHIDDeviceGetReport(dev, kIOHIDReportTypeFeature, 0, &b, &len)
    guard r == kIOReturnSuccess else { print(String(format: "IN  get report failed: 0x%08x", r)); return nil }
    let got = Array(b[0..<Int(len)])
    print("IN  \(trimmed(got))")
    return got
}
func ms(_ n: UInt32) { usleep(n * 1000) }

// Send a command and wait for its acknowledgement: the board echoes the command with byte 3 = 01.
// Right after a transfer ends (above all after 04 F0) the board can be out of step for a moment: it answers
// with a data packet, 00 (busy) or FF. Then end the transfer (04 02) and try again.
func isAck(_ r: [UInt8]?, _ p: [UInt8]) -> Bool { guard let r = r, r.count > 3 else { return false }; return r[0] == p[0] && r[1] == p[1] && r[3] == 0x01 }
func resync() { _ = send(command(0x02)); ms(10); _ = receive(); ms(200) }
func acknowledged(_ p: [UInt8], tries: Int) -> Bool {
    for t in 1...tries {
        guard send(p) else { return false }
        ms(10)
        if isAck(receive(), p) { return true }
        print("    not acknowledged (try \(t) of \(tries))")
        if t < tries { if p[1] == 0x02 { ms(100) } else { resync() } }
    }
    return false
}
func readLayer(_ layer: UInt8) -> [UInt8] {
    print("== read layer \(layer)")
    guard acknowledged(command(0x10, layer, packets: 3), tries: 5) else { fail("layer \(layer): board did not acknowledge; stopping", 4) }
    var data = [UInt8]()
    for _ in 0..<3 { ms(3); guard let r = receive(), r.count == 64 else { fail("short read; stopping", 4) }; data += r }
    if !acknowledged(command(0x02), tries: 2) { print("    (end of transfer not acknowledged)") }
    ms(20)
    return data
}

// The same sequence as QK Config's MainWindow::SetCustomMacroData.
func writeLayer(_ layer: UInt8, _ data: [UInt8]) {
    precondition(writing && data.count == LAYER_BYTES && data[191] == 0xA5 && layer <= 3)
    print("== write layer \(layer)")
    guard acknowledged(command(0x18), tries: 5) else { fail("begin write (04 18) not acknowledged; nothing written", 5) }
    guard acknowledged(command(0x11, layer, packets: 3), tries: 5) else { fail("write layer (04 11) not acknowledged; nothing written", 5) }
    for i in 0..<3 {
        ms(6)
        guard setReport(Array(data[i * 64..<i * 64 + 64]), "DAT") else { fail("data packet \(i) failed", 5) }
    }
    ms(30)
    if !acknowledged(command(0x02), tries: 2) { print("    (end of transfer not acknowledged)") }
    ms(30)
    if !acknowledged(command(0xF0), tries: 2) { print("    (04 F0 not acknowledged)") }
    ms(500)   // the board is out of step for a moment after 04 F0
}

func stamp() -> String { let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"; return f.string(from: Date()) }
func save(_ path: String, _ bytes: [UInt8]) {
    guard FileManager.default.createFile(atPath: path, contents: Data(bytes)) else { fail("could not save \(path); nothing written", 5) }
    print("saved \(bytes.count) bytes to \(path)")
}
// Back up, write, read back, compare.
func writeChecked(_ layer: UInt8, _ next: [UInt8], before: [UInt8]) {
    let backup = "qk60-layer\(layer)-before-\(stamp()).bin"
    save(backup, before)
    writeLayer(layer, next)
    let back = readLayer(layer)
    if back == next { print("OK: layer \(layer) read back matches what was written. Backup: \(backup)") }
    else {
        let diff = (0..<LAYER_BYTES).filter { back[$0] != next[$0] }
        fail("MISMATCH on layer \(layer) at bytes \(diff). Restore with: qk60hid write-layer \(layer) \(backup) --confirm", 6)
    }
}
func layerArg(_ s: String) -> UInt8 { guard let l = UInt8(s), l <= 3 else { fail("layer must be 0-3") }; return l }

switch mode {
case "read-layers":
    var all = [UInt8]()
    for layer: UInt8 in 0...3 { all += readLayer(layer) }
    save(args[2], all)
case "set-key":
    let layer = layerArg(args[2])
    guard let index = Int(args[3]), (1...190).contains(index) else { fail("index must be 1-190") }
    guard let code = UInt8(args[4].replacingOccurrences(of: "0x", with: ""), radix: 16) else { fail("code must be one hex byte") }
    let before = readLayer(layer)
    guard before[191] == 0xA5 else { fail("layer \(layer) doesn't look like a keymap layer (byte 191 = \(String(format: "%02x", before[191]))); refusing") }
    var next = before; next[index] = code
    print(String(format: "layer %d index %d: %02x -> %02x", layer, index, before[index], code))
    if next == before { print("already set; nothing to do"); exit(0) }
    writeChecked(layer, next, before: before)
case "write-layer":
    let layer = layerArg(args[2])
    guard let file = FileManager.default.contents(atPath: args[3]).map({ [UInt8]($0) }) else { fail("cannot read \(args[3])") }
    guard file.count == LAYER_BYTES, file[191] == 0xA5 else { fail("a layer file is 192 bytes ending in a5 (got \(file.count) bytes)") }
    let before = readLayer(layer)
    if file == before { print("layer already matches the file; nothing to do"); exit(0) }
    writeChecked(layer, file, before: before)
default: fail(usage)
}
