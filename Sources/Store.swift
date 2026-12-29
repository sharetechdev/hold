import Foundation

/// Saved copies of dropped emails and attachments.
///
/// Each saved item gets its own dated folder. Folders and files that Hold creates carry
/// an extended attribute, and clean-up only ever touches items with that mark.
struct Store {
    static let mark = "za.co.sharetechsa.hold.saved"
    let root: URL
    var trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    func newFolder(now: Date = Date()) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let base = f.string(from: now)
        for n in 1...1000 {
            let dir = root.appendingPathComponent(n == 1 ? base : "\(base) (\(n))")
            do { try fm.createDirectory(at: dir, withIntermediateDirectories: false) }
            catch CocoaError.fileWriteFileExists { continue }
            try Store.setMark(dir, date: now)
            return dir
        }
        throw CocoaError(.fileWriteUnknown)
    }

    static func setMark(_ url: URL, date: Date = Date()) throws {
        let data = Array(String(date.timeIntervalSince1970).utf8)
        if setxattr(url.path, mark, data, data.count, 0, XATTR_NOFOLLOW) != 0 {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
    }

    /// When Hold saved this item, or nil if Hold did not create it.
    static func markDate(_ url: URL) -> Date? {
        var buf = [UInt8](repeating: 0, count: 64)
        let n = getxattr(url.path, mark, &buf, buf.count, 0, XATTR_NOFOLLOW)
        guard n > 0, let t = Double(String(decoding: buf[0..<n], as: UTF8.self)) else { return nil }
        return Date(timeIntervalSince1970: t)
    }

    /// Moves Hold's own copies older than `days` to the Trash. Anything else in the folder,
    /// anything edited since, and anything still on the shelf is left alone.
    func clean(olderThan days: Double = 7, keep: [URL] = [], now: Date = Date()) -> [Error] {
        let fm = FileManager.default
        let cutoff = now.addingTimeInterval(-days * 86_400)
        let kept = Set(keep.map { $0.standardizedFileURL.path })
        var errors: [Error] = []
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey]
        guard let folders = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: keys) else { return [] }
        for dir in folders {
            guard let v = try? dir.resourceValues(forKeys: Set(keys)), v.isDirectory == true, v.isSymbolicLink != true,
                  let made = Store.markDate(dir), made < cutoff,
                  let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys) else { continue }
            let visible = items.filter { $0.lastPathComponent != ".DS_Store" }
            let old = visible.filter { u in
                guard let m = Store.markDate(u), m < cutoff, !kept.contains(u.standardizedFileURL.path) else { return false }
                let edited = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                return (edited ?? now) < cutoff
            }
            let targets = old.count == visible.count ? [dir] : old
            for t in targets { do { try trash(t) } catch { errors.append(error) } }
        }
        return errors
    }
}
