import Carbon
import Foundation

let app = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
guard let bundleID = Bundle(url: app)?.bundleIdentifier else {
    print("Không đọc được bundle ID của Tkey IMK.")
    exit(1)
}

let status = TISRegisterInputSource(app as CFURL)
let filter = [kTISPropertyBundleID as String: bundleID] as CFDictionary
let sources = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource] ?? []
print("TISRegisterInputSource: \(status)")
print("Nguồn \(bundleID) tìm thấy: \(sources.count)")

guard status == noErr, !sources.isEmpty else {
    print("macOS chưa xác nhận nguồn nhập Tkey IMK.")
    exit(1)
}
print("Thêm Tkey IMK trong Cài đặt hệ thống → Bàn phím → Nguồn đầu vào.")
