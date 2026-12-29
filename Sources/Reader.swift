import AppKit

let acceptedTypes: [NSPasteboard.PasteboardType] =
    NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }
    + [.fileURL, .filenames, .URL, .png, .jpeg, .gif, .heic, .tiff, .string]

/// Something found in a drop that is not a file promise.
enum Dropped: Equatable {
    case file(URL)
    case image(Data, ext: String)
    case link(URL, title: String?)
    case text(String)
}

private let promiseTypes = NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }

/// Works out what a drop contains, apart from file promises. Each item is a file, an image, a link or text.
/// - Parameter hasPromises: true if the caller found promises in the same drop.
func readDrop(_ pb: NSPasteboard, hasPromises: Bool = false) -> [Dropped] {
    let all = pb.pasteboardItems ?? []
    let isPromise = { (it: NSPasteboardItem) in hasPromises && it.availableType(from: promiseTypes) != nil }
    let promised = all.filter(isPromise)
    // Older apps attach promises to the drop as a whole, so the rest only describes the same files.
    if hasPromises && promised.isEmpty { return [] }
    let taken = Set(promised.compactMap(filePath))
    let files = ((pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? [])
        .filter { !taken.contains($0.path) }
    let rest = all.filter { !isPromise($0) }
    // The same goes for older lists of files.
    if !files.isEmpty && !rest.contains(where: { $0.availableType(from: [.fileURL]) != nil }) { return files.map { .file($0) } }
    return files.map { .file($0) } + rest.filter { $0.availableType(from: [.fileURL]) == nil }.compactMap(readItem)
}

private func filePath(_ it: NSPasteboardItem) -> String? {
    it.string(forType: .fileURL).flatMap { URL(string: $0) }.map { (($0 as NSURL).filePathURL ?? $0).path }
}

private func readItem(_ it: NSPasteboardItem) -> Dropped? {
    let text = it.string(forType: .string).flatMap { $0.isEmpty ? nil : $0 }
    let url = it.string(forType: .URL).flatMap { URL(string: $0) }.flatMap { $0.scheme == nil || $0.isFileURL ? nil : $0 }
    // Office apps attach a picture of the text you drag. With text and no link, the text is what was meant.
    if text == nil || url != nil, let image = readImage(it) { return image }
    if let url { return .link(url, title: it.string(forType: .urlName)) }
    return text.map { .text($0) }
}

private func readImage(_ it: NSPasteboardItem) -> Dropped? {
    for (type, ext) in [(NSPasteboard.PasteboardType.gif, "gif"), (.jpeg, "jpg"), (.heic, "heic"), (.png, "png")] {
        if let d = it.data(forType: type), !d.isEmpty { return .image(d, ext: ext) }
    }
    if let d = it.data(forType: .tiff), !d.isEmpty { return .image(d, ext: "tiff") }
    return nil
}

/// Turns the bulky TIFF that many apps offer into a PNG. Slow for big images, so not for the main thread.
func imageToSave(_ data: Data, ext: String) -> (data: Data, ext: String) {
    guard ext == "tiff", let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]) else { return (data, ext) }
    return (png, "png")
}

/// The best operation the source allows. Never a move, so the original always stays where it is.
func dropOperation(allowed: NSDragOperation) -> NSDragOperation {
    for op in [NSDragOperation.copy, .generic, .link] where allowed.contains(op) { return op }
    return []
}

/// True for files inside another app's private or temporary storage, which that app may clear at any time.
func isShortLived(_ url: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
    let path = url.resolvingSymlinksInPath().path
    let places = ["Library/Containers", "Library/Group Containers", "Library/Caches"].map { home.appendingPathComponent($0).path }
        + ["/private/var/folders", "/var/folders", "/private/tmp", "/tmp"]
    return places.contains { path.hasPrefix($0 + "/") }
}
