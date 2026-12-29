import AppKit
// Checks on dummy files and private pasteboards. Nothing reaches the real Trash or the real clipboard.
// The first argument is an empty folder to work in.
let fm = FileManager.default
let base = URL(fileURLWithPath: CommandLine.arguments[1]), root = base.appendingPathComponent("Hold")
var trashed: [String] = []
var store = Store(root: root); store.trash = { trashed.append($0.path.replacingOccurrences(of: root.path + "/", with: "")) }
let now = Date(), old = now.addingTimeInterval(-8 * 86_400), recent = now.addingTimeInterval(-6 * 86_400), older = now.addingTimeInterval(-20 * 86_400)
func file(_ dir: URL, _ name: String, _ d: Date, mark: Bool = true, edited: Date? = nil) -> URL {
    let u = dir.appendingPathComponent(name); try! Data("x".utf8).write(to: u)
    if mark { try! Store.setMark(u, date: d) }
    try! fm.setAttributes([.modificationDate: edited ?? d], ofItemAtPath: u.path); return u
}
let a = try! store.newFolder(now: old); _ = file(a, "a.eml", old); _ = file(a, ".DS_Store", old, mark: false)
let b = try! store.newFolder(now: old); _ = file(b, "b.pdf", old); _ = file(b, "mine.txt", old, mark: false)
let c = try! store.newFolder(now: old); let held = file(c, "held.eml", old)
let d = try! store.newFolder(now: old); _ = file(d, "edited.docx", old, edited: now)
// Edited a day after it was saved, which is itself more than 7 days ago.
let d2 = try! store.newFolder(now: older); _ = file(d2, "edited then left.docx", older, edited: older.addingTimeInterval(86_400))
func folder(_ dir: URL, innerEdited: Date) -> URL {
    let u = dir.appendingPathComponent("Saved folder"), sub = u.appendingPathComponent("sub")
    try! fm.createDirectory(at: sub, withIntermediateDirectories: true); let inner = file(sub, "inner.txt", old, mark: false, edited: innerEdited)
    for x in [sub, u] { try! fm.setAttributes([.modificationDate: old], ofItemAtPath: x.path) }
    try! Store.setMark(u, date: old); return inner
}
let s1 = try! store.newFolder(now: old); _ = folder(s1, innerEdited: old)
let s2 = try! store.newFolder(now: old); _ = folder(s2, innerEdited: now)
let s3 = try! store.newFolder(now: old); let innerHeld = folder(s3, innerEdited: old)
let s4 = try! store.newFolder(now: old); _ = file(s4, "in a held folder.eml", old)
let s5 = try! store.newFolder(now: old)
let r = try! store.newFolder(now: old); let ro = file(r, "read only.pdf", old, mark: false)
try! fm.setAttributes([.posixPermissions: 0o444], ofItemAtPath: ro.path); try! Store.setMark(ro, date: old)
let p = try! store.newFolder(now: old); let original = file(p, "original.pdf", old); try! fm.copyItem(at: original, to: p.appendingPathComponent("my copy.pdf"))
let l = try! store.newFolder(now: old); let part = file(l, "partial.pdf", old, mark: false); Store.markLeftovers(in: l)
try! fm.createDirectory(at: root.appendingPathComponent("My own empty folder"), withIntermediateDirectories: false)
let e = try! store.newFolder(now: old)
let f = try! store.newFolder(now: recent); _ = file(f, "new.eml", recent)
let g = root.appendingPathComponent("My own folder"); try! fm.createDirectory(at: g, withIntermediateDirectories: false); _ = file(g, "own.txt", old, mark: false)
_ = file(root, "loose.txt", old, mark: false)
try! fm.createSymbolicLink(at: root.appendingPathComponent("link"), withDestinationURL: a)
let errs = store.clean(keep: [held, innerHeld, s4, s5], now: now)
let want = Set([a.lastPathComponent, b.lastPathComponent + "/b.pdf", e.lastPathComponent,
                s1.lastPathComponent, r.lastPathComponent, p.lastPathComponent + "/original.pdf"])
let folders = Set([a, b, c, d, e].map(\.lastPathComponent))
let ok = Set(trashed) == want && trashed.count == want.count && errs.isEmpty && folders.count == 5
var failures = ok ? 0 : 1
print(ok ? "PASS clean-up" : "FAIL clean-up got \(trashed.sorted()) want \(want.sorted()) errors \(errs)")

func check(_ what: String, _ good: Bool) { print(good ? "PASS \(what)" : "FAIL \(what)"); if !good { failures += 1 } }
func read(_ writers: [NSPasteboardWriting], hasPromises: Bool = false) -> [Dropped] {
    let pb = NSPasteboard(name: .init("hold-test-" + UUID().uuidString)); defer { pb.releaseGlobally() }
    pb.clearContents(); pb.writeObjects(writers); return readDrop(pb, hasPromises: hasPromises)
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
let mode = (try! fm.attributesOfItem(atPath: ro.path)[.posixPermissions] as! NSNumber).intValue
check("read-only copies are marked and stay read-only", Store.markDate(ro) != nil && mode == 0o444)
let before = Store.markDate(original); Store.markLeftovers(in: p)
check("leftovers of a failed save are marked", Store.markDate(part) != nil && before != nil && Store.markDate(original) == before)
let locked = Store(root: file(base, "not a folder", old, mark: false))
check("an unreadable folder is reported", locked.clean(now: now).count == 1 && Store(root: base.appendingPathComponent("none")).clean(now: now).isEmpty)
check("files", read([held as NSURL, a as NSURL]).count == 2)
check("link with title", read([item([.URL: site.absoluteString, .string: site.absoluteString, .urlName: "Example"])]) == [.link(site, title: "Example")])
check("text", read(["hello" as NSString]) == [.text("hello")])
check("image", read([item([.png: png])]) == [.image(png, ext: "png")])
for (type, ext) in [(NSPasteboard.PasteboardType.jpeg, "jpg"), (.gif, "gif"), (.heic, "heic")] { check("image \(ext)", read([item([type: png])]) == [.image(png, ext: ext)]) }
if case .image(let d, let x)? = read([item([.tiff: tiff, .URL: site.absoluteString])]).first {
    let out = imageToSave(d, ext: x); check("web image saved as PNG", out.ext == "png" && out.data.starts(with: [0x89, 0x50, 0x4E, 0x47]))
}
else { check("web image saved as PNG", false) }
check("Office text with a picture of itself stays text", read([item([.string: "cell", .png: png])]) == [.text("cell")])
check("file, text and link in one drop", read([held as NSURL, "hello" as NSString, item([.URL: site.absoluteString])]) == [.file(held), .text("hello"), .link(site, title: nil)])
func promise() -> NSPasteboardItem { item([NSPasteboard.PasteboardType(NSFilePromiseReceiver.readableDraggedTypes[0]): "public.data", .string: "a promised file"]) }
check("a promise is not also read as text", read([promise(), "hello" as NSString], hasPromises: true) == [.text("hello")])
check("a promise that cannot be used falls back to its text", read([promise()]) == [.text("a promised file")])
check("older promises are not also read as text", read(["hello" as NSString], hasPromises: true).isEmpty)
check("a moved or deleted file is noticed", !Item.file(base.appendingPathComponent("gone")).exists && Item.file(held).exists)
let fake = Item.link(URL(string: "https://evil.example/x")!, title: "https://bank.example")
check("a link's real address is shown", fake.name.contains("evil.example") && fake.detail.contains("evil.example"))
let t0 = Date(); _ = Item.text(String(repeating: "word ", count: 4_000_000)).name
check("long text is quick to list", Date().timeIntervalSince(t0) < 2)
check("empty drop", read([]).isEmpty)
for i in [Item.file(held), .link(site, title: "Example"), .text("hello")] {
    let want: Dropped
    switch i { case .file(let u): want = .file(u); case .link(let u, let t): want = .link(u, title: t); case .text(let s): want = .text(s) }
    check("in and out unchanged: \(i.name)", read([i.writer]) == [want])
}
func copied(_ i: [Item]) -> (string: String?, dropped: [Dropped]) {
    let pb = NSPasteboard(name: .init("hold-test-" + UUID().uuidString)); defer { pb.releaseGlobally() }
    copyItems(i, to: pb); return (pb.string(forType: .string), readDrop(pb))
}
check("copy one text", copied([.text("hello")]).string == "hello")
check("copy one link", copied([.link(site, title: "Example")]).dropped == [.link(site, title: "Example")])
check("copy text and link together", copied([.text("hello"), .link(site, title: nil)]).string == "hello\nhttps://example.com/page")
check("copy files", copied([.file(held), .file(a)]).dropped.count == 2)
check("never moves the original", dropOperation(allowed: .move) == [] && dropOperation(allowed: [.move, .copy]) == .copy && dropOperation(allowed: .link) == .link)
var saves = Saves()
let early = saves.start(); saves.clear(); let late = saves.start(); saves.end(early)
check("an item still saving when you press Clear stays off the shelf", !saves.isWanted(early) && saves.isWanted(late) && saves.running == 1)
saves.end(late)
check("a finished save is no longer counted", saves.running == 0)
let home = URL(fileURLWithPath: "/Users/someone")
check("other apps' storage is copied", ["Library/Containers/x/f", "Library/Group Containers/x/f", "Library/Caches/x/f"].allSatisfy { isShortLived(home.appendingPathComponent($0), home: home) }
      && isShortLived(URL(fileURLWithPath: "/private/var/folders/a/f")))
check("your own folders are not copied", !["Documents/f", "Downloads/f", "Library/Mobile Documents/f"].contains { isShortLived(home.appendingPathComponent($0), home: home) })
print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
