import Carbon
import Darwin
import Foundation
import Security

enum TkeyInstaller {
    static let bundleID = "org.tkey.inputmethod.telex"
    static let appName = "Tkey IMK.app"
    static let managerID = "org.tkey.installer"
    static let managerName = "Tkey.app"

    static var applicationsDirectories: [URL] {
        let files = FileManager.default
        return [.localDomainMask, .userDomainMask].compactMap {
            files.urls(for: .applicationDirectory, in: $0).first
        }
    }

    static func isInstalledManager(_ bundle: URL) -> Bool {
        applicationsDirectories.contains {
            $0.appendingPathComponent(managerName).resolvingSymlinksInPath().path == bundle.resolvingSymlinksInPath().path
        }
    }

    enum InstallError: LocalizedError {
        case invalidPayload
        case unexpectedDestination
        case installationInProgress
        case newerVersion(String)

        var errorDescription: String? {
            switch self {
            case .invalidPayload:
                return "Gói Tkey đi kèm không hợp lệ hoặc chữ ký không khớp."
            case .unexpectedDestination:
                return "Vị trí cài đặt đang chứa một mục khác. Trình cài chưa thay đổi mục đó."
            case .installationInProgress:
                return "Một trình cài khác đang thay đổi Tkey. Hãy thử lại."
            case .newerVersion(let version):
                return "Máy đã có Tkey \(version), mới hơn bản trong trình cài."
            }
        }
    }

    static var installDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Input Methods", isDirectory: true)
    }

    static var destination: URL {
        installDirectory.appendingPathComponent(appName, isDirectory: true)
    }

    static func installedVersion(at bundle: URL) -> String? {
        guard (try? isDirectory(bundle.deletingLastPathComponent())) == true,
              (try? isDirectory(bundle)) == true,
              let details = info(bundle),
              details["CFBundleIdentifier"] as? String == bundleID else {
            return nil
        }
        return details["CFBundleShortVersionString"] as? String
    }

    static func info(_ bundle: URL) -> [String: Any]? {
        let plist = bundle.appendingPathComponent("Contents/Info.plist")
        return (try? NSDictionary(contentsOf: plist, error: ())) as? [String: Any]
    }

    private static func verify(_ bundle: URL, identifier: String, version: String) throws {
        let details = info(bundle)
        guard details?["CFBundleIdentifier"] as? String == identifier,
              details?["CFBundleShortVersionString"] as? String == version else {
            throw InstallError.invalidPayload
        }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(bundle as CFURL, SecCSFlags(), &code) == errSecSuccess,
              let code else {
            throw InstallError.invalidPayload
        }
        let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
        guard SecStaticCodeCheckValidity(code, flags, nil) == errSecSuccess else {
            throw InstallError.invalidPayload
        }
    }

    private static func isDirectory(_ url: URL) throws -> Bool {
        try url.withUnsafeFileSystemRepresentation { path in
            var entry = stat()
            guard lstat(path, &entry) == 0 else {
                if errno == ENOENT { return false }
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            }
            guard entry.st_mode & S_IFMT == S_IFDIR else { throw InstallError.unexpectedDestination }
            return true
        }
    }

    static func install(payload: URL, version: String, in directory: URL) throws -> URL {
        try installBundle(payload, identifier: bundleID, name: appName, version: version, in: directory)
    }

    static func installManager(from source: URL, version: String,
                               in directories: [URL] = applicationsDirectories) throws -> URL {
        var lastError: Error = InstallError.unexpectedDestination
        // Reuse an existing per-user copy before trying a second location.
        let existing = directories.first {
            info($0.appendingPathComponent(managerName))?["CFBundleIdentifier"] as? String == managerID
        }
        let locations = existing.map { current in
            [current] + directories.filter { $0 != current }
        } ?? directories
        for directory in locations {
            do {
                return try installBundle(source, identifier: managerID, name: managerName,
                                         version: version, in: directory, reuseCurrent: true)
            } catch InstallError.unexpectedDestination {
                lastError = InstallError.unexpectedDestination
            } catch let error as NSError where
                (error.domain == NSPOSIXErrorDomain && [EACCES, EPERM, EROFS].contains(Int32(error.code))) ||
                (error.domain == NSCocoaErrorDomain && [NSFileWriteNoPermissionError, NSFileWriteVolumeReadOnlyError].contains(error.code)) {
                lastError = error
            }
        }
        throw lastError
    }

    private static func installBundle(_ payload: URL, identifier: String, name: String, version: String,
                                      in directory: URL, reuseCurrent: Bool = false) throws -> URL {
        try verify(payload, identifier: identifier, version: version)
        let files = FileManager.default
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        guard try isDirectory(directory) else { throw InstallError.unexpectedDestination }

        let destination = directory.appendingPathComponent(name, isDirectory: true)
        let stage = try files.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                  appropriateFor: directory, create: true)
        defer { try? files.removeItem(at: stage) }
        let candidate = stage.appendingPathComponent(name, isDirectory: true)
        try files.copyItem(at: payload, to: candidate)
        try verify(candidate, identifier: identifier, version: version)

        let installLock = try directory.withUnsafeFileSystemRepresentation { path in
            guard let path else { throw InstallError.unexpectedDestination }
            return open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW, 0)
        }
        guard installLock >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        defer { _ = close(installLock) }
        guard flock(installLock, LOCK_EX | LOCK_NB) == 0 else {
            throw InstallError.installationInProgress
        }

        let replacing = try isDirectory(destination)
        if replacing {
            let existing = info(destination)
            guard existing?["CFBundleIdentifier"] as? String == identifier,
                  let installedVersion = existing?["CFBundleShortVersionString"] as? String else {
                throw InstallError.unexpectedDestination
            }
            let comparison = installedVersion.compare(version, options: .numeric)
            if reuseCurrent && comparison != .orderedAscending {
                try verify(destination, identifier: identifier, version: installedVersion)
                return destination
            }
            if comparison == .orderedDescending {
                throw InstallError.newerVersion(installedVersion)
            }
        }

        try candidate.withUnsafeFileSystemRepresentation { source in
            try destination.withUnsafeFileSystemRepresentation { target in
                let mode = replacing ? RENAME_SWAP : RENAME_EXCL
                guard renamex_np(source, target, UInt32(mode)) == 0 else {
                    throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
                }
            }
        }
        return destination
    }

    static func register(_ installed: URL) -> TISInputSource? {
        _ = TISRegisterInputSource(installed as CFURL)
        let filter = [kTISPropertyInputSourceID as String: bundleID] as CFDictionary
        return (TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource])?.first
    }

    static func select(_ installed: URL) -> Bool {
        guard let source = register(installed) else { return false }
        if let enabled = TISGetInputSourceProperty(source, kTISPropertyInputSourceIsEnabled),
           !CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque(enabled).takeUnretainedValue()) {
            guard TISEnableInputSource(source) == noErr else { return false }
        }
        return TISSelectInputSource(source) == noErr
    }

    static var isSelected: Bool {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let id = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return false }
        return Unmanaged<CFString>.fromOpaque(id).takeUnretainedValue() as String == bundleID
    }
}
