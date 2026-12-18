// ldnhid: talk to the LDN keyboard's vendor HID interface (0483:2020, usage page 0xFF).
//
//   ldnhid listen <seconds>                       print every report the keyboard sends
//   ldnhid send <cmd hex> [arg8 hex] [wait s]     send one read command, then print replies
//   ldnhid write-layer <0|1> <file.Fl_Cfg> --confirm
//                                                 write a function layer (cmd 0x2A), then read it back
//
// Build: swiftc -O main.swift -o ldnhid   (macOS; needs Input Monitoring permission for the terminal)
//
// Safety: only commands on the ALLOWED list can be sent, and only to PID 0x2020
// (never the bootloader PID 0x2021).
import Foundation
import IOKit.hid

let VID = 0x0483, PID = 0x2020, BOOTLOADER_PID = 0x2021
let ALLOWED: Set<UInt8> = [0x01, 0x1F, 0x21, 0x26, 0x27, 0x28, 0x29, 0x2B, 0x2D, 0x2F]   // reads the official tool sends on every connect (read-only)

func hex(_ b: [UInt8]) -> String { b.map { String(format: "%02x", $0) }.joined(separator: " ") }
let t0 = Date()
func ts() -> String { String(format: "%7.3f", Date().timeIntervalSince(t0)) }

let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
IOHIDManagerSetDeviceMatchingMultiple(mgr, [
    [kIOHIDVendorIDKey: VID, kIOHIDProductIDKey: PID, kIOHIDPrimaryUsagePageKey: 0xFF] as CFDictionary,
    [kIOHIDVendorIDKey: VID, kIOHIDProductIDKey: BOOTLOADER_PID] as CFDictionary,
] as CFArray)
IOHIDManagerScheduleWithRunLoop(mgr, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
let openRes = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
guard openRes == kIOReturnSuccess else { print("could not open HID manager: \(String(format: "0x%08x", openRes))"); exit(1) }

let devs = (IOHIDManagerCopyDevices(mgr) as? Set<IOHIDDevice>) ?? []
if devs.contains(where: { (IOHIDDeviceGetProperty($0, kIOHIDProductIDKey as CFString) as? Int) == BOOTLOADER_PID }) {
    print("Keyboard is in BOOTLOADER mode (0483:2021). Refusing to do anything."); exit(2)
}
guard let dev = devs.first(where: { (IOHIDDeviceGetProperty($0, kIOHIDPrimaryUsagePageKey as CFString) as? Int) == 0xFF }) else {
    print("LDN vendor interface not found"); exit(1)
}
let r = IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone))
guard r == kIOReturnSuccess else { print("could not open device: \(String(format: "0x%08x", r)) (Input Monitoring permission?)"); exit(1) }

let bufSize = 64
let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: bufSize)
IOHIDDeviceRegisterInputReportCallback(dev, buf, bufSize, { _, result, _, _, id, report, len in
    let bytes = Array(UnsafeBufferPointer(start: report, count: len))
    print("\(ts())  IN  id=\(id) len=\(len)  \(hex(bytes))"); fflush(stdout)
}, nil)

let args = CommandLine.arguments
func runFor(_ s: Double) { CFRunLoopRunInMode(CFRunLoopMode.defaultMode, s, false) }

switch args.count > 1 ? args[1] : "" {
case "listen":
    let secs = args.count > 2 ? Double(args[2]) ?? 20 : 20
    print("listening \(secs)s on 0483:2020 usage page 0xFF…"); fflush(stdout)
    runFor(secs)
case "send":
    guard args.count > 2, let cmd = UInt8(args[2].replacingOccurrences(of: "0x", with: ""), radix: 16) else { print("usage: send <cmd hex> [arg8 hex] [wait s]"); exit(1) }
    guard ALLOWED.contains(cmd) else { print(String(format: "command 0x%02x is not on the read-only allow list; refusing", cmd)); exit(3) }
    let arg8 = args.count > 3 ? UInt8(args[3].replacingOccurrences(of: "0x", with: ""), radix: 16) ?? 0 : 0
    let wait = args.count > 4 ? Double(args[4]) ?? 2 : 2
    var pkt = [UInt8](repeating: 0, count: 64)
    pkt[0] = 0x02          // packet type 2
    pkt[5] = cmd
    pkt[8] = arg8
    print("\(ts())  OUT \(hex(pkt))"); fflush(stdout)
    let s = IOHIDDeviceSetReport(dev, kIOHIDReportTypeOutput, 0, pkt, pkt.count)
    print("send result: \(String(format: "0x%08x", s))"); fflush(stdout)
    runFor(wait)
case "write-layer":
    // ldnhid write-layer <layer 0|1> <file.Fl_Cfg> --confirm
    // Sends command 0x2A (write function layer) as 30 bulk chunks, same layout as the board's own 0x29 replies.
    guard args.count > 4, args[4] == "--confirm", let layer = UInt32(args[2]), layer <= 1 else {
        print("usage: write-layer <0|1> <file> --confirm"); exit(1)
    }
    guard var data = FileManager.default.contents(atPath: args[3]).map({ [UInt8]($0) }) else { print("cannot read file"); exit(1) }
    if data.count == 1540 && data[0..<4] == [0x52, 0x27, 0x69, 0x23] { data.removeFirst(4) }
    guard data.count == 1536 else { print("layer data must be 1536 bytes (got \(data.count))"); exit(1) }
    let total = UInt32(data.count)
    var off = 0, idx: UInt32 = 0
    while off < data.count {
        let remaining = data.count - off
        let len = min(52, remaining)
        let flag: UInt32 = remaining > 52 ? (idx == 0 ? 0 : 1) : 2
        var pkt = [UInt8](repeating: 0, count: 64)
        let d0: UInt32 = 2 | (UInt32(len) << 4) | (total << 10)
        let d8: UInt32 = flag | (idx << 2) | (layer << 22)
        for i in 0..<4 { pkt[i] = UInt8((d0 >> (8 * UInt32(i))) & 0xff); pkt[8 + i] = UInt8((d8 >> (8 * UInt32(i))) & 0xff) }
        pkt[5] = 0x2A
        pkt.replaceSubrange(12..<(12 + len), with: data[off..<(off + len)])
        let s = IOHIDDeviceSetReport(dev, kIOHIDReportTypeOutput, 0, pkt, pkt.count)
        print("\(ts())  OUT #\(idx) flag=\(flag) len=\(len) result=\(String(format: "0x%08x", s))  \(hex(Array(pkt[0..<16])))…"); fflush(stdout)
        guard s == kIOReturnSuccess else { print("write failed; stopping"); exit(4) }
        runFor(0.003)
        off += len; idx += 1
    }
    print("sent \(idx) chunks; listening for replies…"); fflush(stdout)
    runFor(2)
default:
    print("usage: ldnhid listen <s> | send <cmd> [arg8] [wait] | write-layer <0|1> <file> --confirm")
}
IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone))
