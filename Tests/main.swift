import AppKit
// Checks on dummy files and private pasteboards. Nothing reaches the real Trash or the real clipboard.
// The first argument is an empty folder to work in.
let fm = FileManager.default
let base = URL(fileURLWithPath: CommandLine.arguments[1]), root = base.appendingPathComponent("Hold")
var trashed: [String] = []
var store = Store(root: root); store.trash = { trashed.append($0.path.replacingOccurrences(of: root.path + "/", with: "")) }
let now = Date(), old = now.addingTimeInterval(-8 * 86_400), recent = now.addingTimeInterval(-6 * 86_400)
func file(_ dir: URL, _ name: String, _ d: Date, mark: Bool = true, edited: Date? = nil) -> URL {
    let u = dir.appendingPathComponent(name); try! Data("x".utf8).write(to: u)
    if mark { try! Store.setMark(u, date: d) }
    try! fm.setAttributes([.modificationDate: edited ?? d], ofItemAtPath: u.path); return u
}
let a = try! store.newFolder(now: old); _ = file(a, "a.eml", old); _ = file(a, ".DS_Store", old, mark: false)
let b = try! store.newFolder(now: old); _ = file(b, "b.pdf", old); _ = file(b, "mine.txt", old, mark: false)
let c = try! store.newFolder(now: old); let held = file(c, "held.eml", old)
let d = try! store.newFolder(now: old); _ = file(d, "edited.docx", old, edited: now)
let e = try! store.newFolder(now: old)
let f = try! store.newFolder(now: recent); _ = file(f, "new.eml", recent)
let g = root.appendingPathComponent("My own folder"); try! fm.createDirectory(at: g, withIntermediateDirectories: false); _ = file(g, "own.txt", old, mark: false)
_ = file(root, "loose.txt", old, mark: false)
try! fm.createSymbolicLink(at: root.appendingPathComponent("link"), withDestinationURL: a)
let errs = store.clean(keep: [held], now: now)
let want = Set([a.lastPathComponent, b.lastPathComponent + "/b.pdf", e.lastPathComponent])
let folders = Set([a, b, c, d, e].map(\.lastPathComponent))
let ok = Set(trashed) == want && trashed.count == want.count && errs.isEmpty && folders.count == 5
var failures = ok ? 0 : 1
print(ok ? "PASS clean-up" : "FAIL clean-up got \(trashed.sorted()) want \(want.sorted()) errors \(errs)")

func check(_ what: String, _ good: Bool) { print(good ? "PASS \(what)" : "FAIL \(what)"); if !good { failures += 1 } }
func read(_ writers: [NSPasteboardWriting]) -> [Dropped] {
    let pb = NSPasteboard.withUniqueName(); defer { pb.releaseGlobally() }
    pb.clearContents(); pb.writeObjects(writers); return readDrop(pb)
}
func item(_ v: [NSPasteboard.PasteboardType: Any]) -> NSPasteboardItem {
    let p = NSPasteboardItem()
    for (t, x) in v { if let s = x as? String { p.setString(s, forType: t) } else { p.setData(x as! Data, forType: t) } }
    return p
}
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
let png = rep.representation(using: .png, properties: [:])!, tiff = rep.tiffRepresentation!
let site = URL(string: "https://example.com/page")!
check("files", read([held as NSURL, a as NSURL]).count == 2)
check("link with title", read([item([.URL: site.absoluteString, .string: site.absoluteString, .urlName: "Example"])]) == [.link(site, title: "Example")])
check("text", read(["hello" as NSString]) == [.text("hello")])
check("image", read([item([.png: png])]) == [.image(png, ext: "png")])
if case .image(let d, "png")? = read([item([.tiff: tiff, .URL: site.absoluteString])]).first { check("web image saved as PNG", NSBitmapImageRep(data: d) != nil) }
else { check("web image saved as PNG", false) }
check("Office text with a picture of itself stays text", read([item([.string: "cell", .png: png])]) == [.text("cell")])
check("empty drop", read([]).isEmpty)
for i in [Item.file(held), .link(site, title: "Example"), .text("hello")] {
    let want: Dropped
    switch i { case .file(let u): want = .file(u); case .link(let u, let t): want = .link(u, title: t); case .text(let s): want = .text(s) }
    check("in and out unchanged: \(i.name)", read([i.writer]) == [want])
}
func copied(_ i: [Item]) -> (string: String?, dropped: [Dropped]) {
    let pb = NSPasteboard.withUniqueName(); defer { pb.releaseGlobally() }
    copyItems(i, to: pb); return (pb.string(forType: .string), readDrop(pb))
}
check("copy one text", copied([.text("hello")]).string == "hello")
check("copy one link", copied([.link(site, title: "Example")]).dropped == [.link(site, title: "Example")])
check("copy text and link together", copied([.text("hello"), .link(site, title: nil)]).string == "hello\nhttps://example.com/page")
check("copy files", copied([.file(held), .file(a)]).dropped.count == 2)
check("never moves the original", dropOperation(allowed: .move) == [] && dropOperation(allowed: [.move, .copy]) == .copy && dropOperation(allowed: .link) == .link)
let home = URL(fileURLWithPath: "/Users/someone")
check("other apps' storage is copied", ["Library/Containers/x/f", "Library/Group Containers/x/f"].allSatisfy { isShortLived(home.appendingPathComponent($0), home: home) }
      && isShortLived(URL(fileURLWithPath: "/private/var/folders/a/f")))
check("your own folders are not copied", !["Documents/f", "Downloads/f", "Library/Mobile Documents/f"].contains { isShortLived(home.appendingPathComponent($0), home: home) })
print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
