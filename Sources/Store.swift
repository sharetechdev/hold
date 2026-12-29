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

    /// Marks an item as made by Hold, with the time and the item's file number. A copy that someone
    /// makes of it has another file number, so it does not count as Hold's.
    static func setMark(_ url: URL, date: Date = Date()) throws {
        func fail() -> NSError { NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        var s = stat()
        guard lstat(url.path, &s) == 0 else { throw fail() }
        let data = Array("\(date.timeIntervalSince1970) \(s.st_ino)".utf8)
        func write() -> Bool { setxattr(url.path, mark, data, data.count, 0, XATTR_NOFOLLOW) == 0 }
        if write() { return }
        // A read-only item has to be writable for a moment to take the mark.
        guard errno == EACCES || errno == EPERM, lchmod(url.path, s.st_mode | S_IWUSR) == 0 else { throw fail() }
        let done = write(), error = fail()
        _ = lchmod(url.path, s.st_mode)
        if !done { throw error }
    }

    /// When Hold saved this item, or nil if Hold did not create it.
    static func markDate(_ url: URL) -> Date? {
        var buf = [UInt8](repeating: 0, count: 64), s = stat()
        let n = getxattr(url.path, mark, &buf, buf.count, 0, XATTR_NOFOLLOW)
        guard n > 0, lstat(url.path, &s) == 0 else { return nil }
        let parts = String(decoding: buf[0..<n], as: UTF8.self).split(separator: " ")
        guard let t = parts.first.flatMap({ Double($0) }), parts.count < 2 || parts[1] == "\(s.st_ino)" else { return nil }
        return Date(timeIntervalSince1970: t)
    }

    /// Marks whatever a failed save left behind in its folder, so that clean-up finds it later.
    static func markLeftovers(in dir: URL) {
        for u in (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] where markDate(u) == nil { try? setMark(u) }
    }

    /// True if the item, or anything inside it, changed after Hold saved it. If that cannot be checked, the answer is true.
    static func isEdited(_ url: URL, since saved: Date) -> Bool {
        let limit = saved.addingTimeInterval(5)
        func changed(_ u: URL) -> Bool {
            guard let d = (try? FileManager.default.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date else { return true }
            return d > limit
        }
        if changed(url) { return true }
        guard (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { return false }
        var unreadable = false
        guard let inside = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil, options: [],
                                                          errorHandler: { _, _ in unreadable = true; return false }) else { return true }
        for case let u as URL in inside where u.lastPathComponent != ".DS_Store" && changed(u) { return true }
        return unreadable
    }

    /// Moves Hold's own copies older than `days` to the Trash. Anything else in the folder,
    /// anything edited since it was saved, and anything on the shelf is left alone.
    func clean(olderThan days: Double = 7, keep: [URL] = [], now: Date = Date()) -> [Error] {
        let fm = FileManager.default
        let cutoff = now.addingTimeInterval(-days * 86_400)
        func path(_ u: URL) -> String { u.resolvingSymlinksInPath().path }
        let kept = Set(keep.map(path))
        // On the shelf itself, or inside or around something that is.
        func onShelf(_ u: URL) -> Bool {
            let p = path(u)
            return kept.contains { $0 == p || $0.hasPrefix(p + "/") || p.hasPrefix($0 + "/") }
        }
        var errors: [Error] = []
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
        let folders: [URL]
        do { folders = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: keys) }
        catch CocoaError.fileReadNoSuchFile { return [] }
        catch { return [error] }
        for dir in folders {
            guard let v = try? dir.resourceValues(forKeys: Set(keys)), v.isDirectory == true, v.isSymbolicLink != true,
                  let made = Store.markDate(dir), made < cutoff else { continue }
            let items: [URL]
            do { items = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) } catch { errors.append(error); continue }
            let visible = items.filter { $0.lastPathComponent != ".DS_Store" }
            let old = visible.filter { u in
                guard let saved = Store.markDate(u), saved < cutoff, !onShelf(u) else { return false }
                return !Store.isEdited(u, since: saved)
            }
            let targets = old.count == visible.count ? [dir] : old
            for t in targets where !onShelf(t) { do { try trash(t) } catch { errors.append(error) } }
        }
        return errors
    }
}

/// Counts the saves still running. Pressing Clear drops them, so that an item which
/// finishes saving afterwards does not turn up on the empty shelf.
struct Saves {
    typealias ID = Int
    private(set) var running = 0
    private var round = 0

    mutating func start() -> ID { running += 1; return round }
    func isWanted(_ id: ID) -> Bool { id == round }
    mutating func end(_ id: ID) { if isWanted(id) { running -= 1 } }
    mutating func clear() { round += 1; running = 0 }
}
