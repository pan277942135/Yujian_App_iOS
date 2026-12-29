import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Only for display of app-owned files. Never authorizes a mask, save or inference.
enum PhotoVersion {
    static func key(_ url: URL, digest: String, pixels: Int) -> String? {
        var item = stat()
        guard url.isFileURL, pixels > 0, digest.utf8.count == 64,
              url.path.withCString({ lstat($0, &item) }) == 0,
              (item.st_mode & S_IFMT) == S_IFREG, item.st_size > 0 else { return nil }
        #if canImport(Darwin)
        let m = item.st_mtimespec, c = item.st_ctimespec
        #else
        let m = item.st_mtim, c = item.st_ctim
        #endif
        let version = "\(item.st_dev):\(item.st_ino):\(item.st_size):\(m.tv_sec):\(m.tv_nsec):\(c.tv_sec):\(c.tv_nsec)"
        return "local-device|upright|full|v2|\(pixels)|\(digest)|\(version)|\(url.path)"
    }
}
