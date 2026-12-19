// qk60hid: read-only access to the QK60's vendor HID interface (05AC:0256 "USB DEVICE", usage page 0xFF13).
//
//   qk60hid read-layers <out.bin>     read layers 0-3 (192 bytes each) and save them, 768 bytes in all
//
// Build: swiftc -O main.swift -o qk60hid   (macOS)
//
// Protocol: docs/qk60.md. Every message is a 64-byte feature report without a report ID.
// Safety: the only packets this tool can build are the two the vendor app sends when it reads the keymap:
//   04 10 LL 00 00 00 00 00 03   read layer LL (0-3), 3 data packets follow
//   04 02                        end of transfer
// Nothing that writes is in this file. It only opens 05AC:0256 with usage page 0xFF13 and maker "hfd.cn".
import Foundation
import IOKit.hid

let VID = 0x05AC, PID = 0x0256, USAGE_PAGE = 0xFF13, USAGE = 0x01
let ALLOWED_OPCODES: Set<UInt8> = [0x10, 0x02]   // read layer, end of transfer (read path only)

func hex(_ b: [UInt8]) -> String { b.map { String(format: "%02x", $0) }.joined(separator: " ") }
func trimmed(_ b: [UInt8]) -> String {   // hex without trailing zeros, for readable logs
    var n = b.count; while n > 0 && b[n - 1] == 0 { n -= 1 }
    return n == b.count ? hex(b) : hex(Array(b[0..<max(n, 4)])) + " … (zeros)"
}
func prop(_ d: IOHIDDevice, _ k: String) -> Any? { IOHIDDeviceGetProperty(d, k as CFString) }

let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
let args = CommandLine.arguments
guard args.count == 3, args[1] == "read-layers" else { print("usage: qk60hid read-layers <out.bin>"); exit(1) }

// Match only the vendor interface (not the keyboard interfaces, which need Input Monitoring permission).
IOHIDManagerSetDeviceMatching(mgr, [kIOHIDVendorIDKey: VID, kIOHIDProductIDKey: PID,
                                    kIOHIDPrimaryUsagePageKey: USAGE_PAGE, kIOHIDPrimaryUsageKey: USAGE] as CFDictionary)
let mgrRes = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
guard mgrRes == kIOReturnSuccess else { print(String(format: "could not open HID manager: 0x%08x", mgrRes)); exit(1) }
let devs = (IOHIDManagerCopyDevices(mgr) as? Set<IOHIDDevice>) ?? []
guard let dev = devs.first(where: {
    prop($0, kIOHIDPrimaryUsagePageKey) as? Int == USAGE_PAGE && prop($0, kIOHIDPrimaryUsageKey) as? Int == USAGE
}) else { print("QK60 vendor interface (05AC:0256, usage page 0xFF13) not found. Is it plugged in by cable?"); exit(1) }
let maker = prop(dev, kIOHIDManufacturerKey) as? String ?? "", product = prop(dev, kIOHIDProductKey) as? String ?? ""
guard maker == "hfd.cn", product == "USB DEVICE" else { print("unexpected device \"\(maker)\" / \"\(product)\"; refusing"); exit(2) }
let openRes = IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone))
guard openRes == kIOReturnSuccess else { print(String(format: "could not open device: 0x%08x", openRes)); exit(1) }

func command(_ opcode: UInt8, _ arg: UInt8 = 0, packets: UInt8 = 0) -> [UInt8] {
    precondition(ALLOWED_OPCODES.contains(opcode), "opcode not on the read-only allow list")
    var p = [UInt8](repeating: 0, count: 64)
    p[0] = 0x04; p[1] = opcode; p[2] = arg; p[8] = packets
    return p
}
func send(_ p: [UInt8]) -> Bool {
    precondition(p.count == 64 && p[0] == 0x04 && ALLOWED_OPCODES.contains(p[1]))
    print("OUT \(trimmed(p))")
    let r = IOHIDDeviceSetReport(dev, kIOHIDReportTypeFeature, 0, p, p.count)
    if r != kIOReturnSuccess { print(String(format: "    set report failed: 0x%08x", r)) }
    return r == kIOReturnSuccess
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

// Send a command and wait for the acknowledgement (byte 3 == 01), as DeviceComm does.
func acknowledged(_ p: [UInt8], tries: Int) -> Bool {
    for t in 1...tries {
        guard send(p) else { return false }
        ms(10)
        if let r = receive(), r.count > 3, r[3] == 0x01 { return true }
        print("    no acknowledgement (try \(t) of \(tries))"); ms(100)
    }
    return false
}

var all = [UInt8]()
for layer: UInt8 in 0...3 {
    print("== layer \(layer)")
    guard acknowledged(command(0x10, layer, packets: 3), tries: 5) else { print("layer \(layer): board did not acknowledge; stopping"); exit(4) }
    var data = [UInt8]()
    for _ in 0..<3 { ms(3); guard let r = receive(), r.count == 64 else { print("short read; stopping"); exit(4) }; data += r }
    all += data
    if !acknowledged(command(0x02), tries: 2) { print("    (end of transfer not acknowledged)") }
    ms(20)
}
FileManager.default.createFile(atPath: args[2], contents: Data(all))
print("saved \(all.count) bytes to \(args[2])")
