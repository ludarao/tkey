import Darwin
import Foundation

let stage = CommandLine.arguments[1]
let destination = CommandLine.arguments[2]
let result = stage.withCString { source in
    destination.withCString { target in
        // Exclusive first install; swap complete directories on replacement.
        // Never overwrite files inside a mapped or signed bundle.
        let firstInstall = renamex_np(source, target, UInt32(RENAME_EXCL))
        if firstInstall == 0 || errno != EEXIST { return firstInstall }
        var existing = stat()
        guard lstat(target, &existing) == 0 else { return Int32(-1) }
        guard existing.st_mode & S_IFMT == S_IFDIR else {
            errno = ENOTDIR
            return Int32(-1)
        }
        return renamex_np(source, target, UInt32(RENAME_SWAP))
    }
}
if result != 0 {
    let message = String(cString: strerror(errno))
    fputs("Không thể thay bundle Tkey IMK: \(message)\n", stderr)
    exit(1)
}
