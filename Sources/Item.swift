import AppKit
import UniformTypeIdentifiers

/// One thing on the shelf. Files are kept by location. Links and text are kept in memory only.
enum Item: Equatable {
    case file(URL)
    case link(URL, title: String?)
    case text(String)

    var name: String {
        switch self {
        case .file(let u): return u.lastPathComponent
        case .link(let u, let title):
            // The page chooses the title, so the real address is always shown with it.
            guard let title, !title.isEmpty, title != u.absoluteString else { return u.absoluteString }
            return "\(title.prefix(120)) (\(u.host ?? u.absoluteString))"
        case .text(let s):
            let line = s.prefix(2000).split(whereSeparator: \.isNewline).first { !$0.allSatisfy(\.isWhitespace) }
            return String((line ?? "Text").trimmingCharacters(in: .whitespaces).prefix(120))
        }
    }
    /// Shown when the pointer rests on the item.
    var detail: String {
        switch self {
        case .file(let u): return u.path
        case .link(let u, _): return u.absoluteString
        case .text(let s): return String(s.prefix(500))
        }
    }
    var icon: NSImage {
        switch self {
        case .file(let u): return NSWorkspace.shared.icon(forFile: u.path)
        case .link: return NSImage(systemSymbolName: "link", accessibilityDescription: "Link") ?? NSImage()
        case .text: return NSImage(systemSymbolName: "text.alignleft", accessibilityDescription: "Text") ?? NSImage()
        }
    }
    /// False once a file has been moved or deleted.
    var exists: Bool {
        if case .file(let u) = self { return FileManager.default.fileExists(atPath: u.path) }
        return true
    }
    /// What other apps receive when this is dragged out.
    var writer: NSPasteboardWriting {
        switch self {
        case .file(let u): return u as NSURL
        case .text(let s): return s as NSString
        case .link(let u, let title):
            let p = NSPasteboardItem()
            p.setString(u.absoluteString, forType: .URL)
            p.setString(u.absoluteString, forType: .string)
            if let title { p.setString(title, forType: .urlName) }
            return p
        }
    }
}

/// Puts items on a clipboard, ready to paste.
func copyItems(_ items: [Item], to pb: NSPasteboard) {
    guard !items.isEmpty else { return }
    let words = items.compactMap { i -> String? in
        switch i {
        case .file: return nil
        case .link(let u, _): return u.absoluteString
        case .text(let s): return s
        }
    }
    pb.clearContents()
    // Many apps, and remote desktops, paste only the first of several pieces of text, so they are joined.
    if items.count > 1, words.count == items.count { pb.setString(words.joined(separator: "\n"), forType: .string) }
    else { pb.writeObjects(items.map(\.writer)) }
}

extension NSPasteboard.PasteboardType {
    static let urlName = NSPasteboard.PasteboardType("public.url-name")
    static let filenames = NSPasteboard.PasteboardType("NSFilenamesPboardType")
    static let jpeg = NSPasteboard.PasteboardType(UTType.jpeg.identifier)
    static let gif = NSPasteboard.PasteboardType(UTType.gif.identifier)
    static let heic = NSPasteboard.PasteboardType(UTType.heic.identifier)
}
