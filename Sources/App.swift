import AppKit
import ServiceManagement

final class App: NSObject, NSApplicationDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private var symbol: NSStatusItem!
    private var panel: ShelfPanel!
    private let table = ShelfTable()
    private let dragAll = DragAllView()
    private let status = NSTextField(labelWithString: "Drop anything here or on the symbol")
    private let login = NSButton(checkboxWithTitle: "Open at login", target: nil, action: nil)
    private var items: [Item] = []
    private let queue = OperationQueue()
    private let store = Store(root: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads/Hold"))
    private var lastClean = Date.distantPast
    private var saves = Saves(), problems: [String] = []

    func applicationDidFinishLaunching(_ n: Notification) {
        symbol = NSStatusBar.system.statusItem(withLength: 44)
        let b = symbol.button!
        b.image = NSImage(systemSymbolName: "tray.and.arrow.down.fill", accessibilityDescription: "Hold")
        b.imagePosition = .imageLeading
        b.toolTip = "Hold: drop anything here, click to open"
        b.target = self; b.action = #selector(toggle)  // For VoiceOver. The view below handles the mouse.
        let view = SymbolView(frame: b.bounds)
        view.autoresizingMask = [.width, .height]
        view.registerForDraggedTypes(acceptedTypes)
        view.onClick = { [weak self] in self?.toggle() }
        view.target.onHighlight = { [weak view] in view?.hot = $0 }
        view.target.onDrop = { [weak self] s in
            guard let self else { return false }
            let ok = self.receive(s)
            if !self.panel.isVisible { self.show() }
            return ok
        }
        b.addSubview(view)
        buildPanel()
        cleanIfDue()
        // Checked hourly so that a sleeping Mac still gets its daily clean-up.
        Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in self?.cleanIfDue() }
    }

    private func cleanIfDue() {
        guard Date().timeIntervalSince(lastClean) >= 86_400 else { return }
        lastClean = Date()
        let store = self.store
        let keep = items.compactMap { i -> URL? in if case .file(let u) = i { return u } else { return nil } }
        queue.addOperation { for e in store.clean(keep: keep) { logError("clean-up failed", e) } }
    }

    // MARK: Shelf window

    private func buildPanel() {
        panel = ShelfPanel(contentRect: NSRect(x: 0, y: 0, width: 370, height: 270),
                           styleMask: [.titled, .closable, .nonactivatingPanel, .utilityWindow], backing: .buffered, defer: false)
        panel.title = "Hold"
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let col = NSTableColumn(identifier: .init("file")); col.width = 340
        table.addTableColumn(col); table.headerView = nil; table.rowHeight = 26
        table.allowsMultipleSelection = true
        table.dataSource = self; table.delegate = self
        table.setDraggingSourceOperationMask(.copy, forLocal: false)
        table.target = self; table.doubleAction = #selector(copyClicked)
        table.toolTip = "Drag out, or double-click to copy"
        let scroll = NSScrollView(); scroll.documentView = table; scroll.hasVerticalScroller = true

        status.lineBreakMode = .byWordWrapping; status.maximumNumberOfLines = 3
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let copy = NSButton(title: "Copy", target: self, action: #selector(copySelected))
        copy.toolTip = "Copies the selected items, ready to paste"
        let clear = NSButton(title: "Clear", target: self, action: #selector(clearList))
        clear.toolTip = "Empties this list only. No files are deleted."
        let quit = NSButton(title: "Quit", target: NSApp, action: #selector(NSApplication.terminate(_:)))
        login.target = self; login.action = #selector(toggleLogin)
        let row = NSStackView(views: [copy, clear, quit, login])
        dragAll.items = { [weak self] in (self?.items ?? []).filter(\.exists) }
        let stack = NSStackView(views: [dragAll, scroll, status, row])
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)

        let content = DropView()
        content.wantsLayer = true
        content.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor), stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor), stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            dragAll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -20),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -20)])
        panel.contentView = content
        panel.setContentSize(NSSize(width: 370, height: 270))
        content.target.onDrop = { [weak self] in self?.receive($0) ?? false }
        content.target.onHighlight = { [weak content] on in
            content?.layer?.borderWidth = on ? 4 : 0
            content?.layer?.borderColor = NSColor.controlAccentColor.cgColor
        }
        content.registerForDraggedTypes(acceptedTypes)
        panel.target = content.target; panel.registerForDraggedTypes(acceptedTypes)
    }

    @objc private func toggle() { if panel.isVisible { panel.orderOut(nil) } else { show() } }

    /// Opens under the pointer, on whichever screen it is on, without taking focus from the current app.
    private func show() {
        refresh(); refreshLogin()
        let m = NSEvent.mouseLocation
        let vis = (NSScreen.screens.first { NSMouseInRect(m, $0.frame, false) } ?? NSScreen.main)?.visibleFrame ?? .zero
        let x = min(max(m.x - panel.frame.width / 2, vis.minX + 8), vis.maxX - panel.frame.width - 8)
        panel.setFrameTopLeftPoint(NSPoint(x: x, y: vis.maxY - 4))
        panel.orderFrontRegardless()
    }

    // MARK: Receiving

    private func receive(_ s: NSDraggingInfo) -> Bool {
        if saves.running == 0 { problems = [] }
        let pb = s.draggingPasteboard
        // Outlook, Mail, browsers and others hand over a promise: the app writes the file where we ask.
        let promises = (pb.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver]) ?? []
        let dropped = readDrop(pb, hasPromises: !promises.isEmpty)
        if promises.isEmpty && dropped.isEmpty { logError("a drop had nothing usable in it"); say("Nothing usable in that drop"); return false }
        if !promises.isEmpty { receive(promises) }
        for d in dropped {
            switch d {
            case .link(let u, let title): add(.link(u, title: title))
            case .text(let t): add(.text(t))
            case .file(let u) where !isShortLived(u): add(.file(u))
            case .file(let u): keepCopy(of: u)
            case .image(let data, let ext): save(data, ext: ext)
            }
        }
        report()
        return true
    }

    /// Apple requires every promise in one drag to be saved to the same folder, so each drop gets one.
    private func receive(_ promises: [NSFilePromiseReceiver]) {
        let dir: URL
        do { dir = try store.newFolder() }
        catch { logError("could not create a save folder", error); problems.append(App.noFolder); report(); return }
        var saved = Set<URL>(), pending = promises.count
        for promise in promises {
            let save = saves.start()
            var left = 1
            promise.receivePromisedFiles(atDestination: dir, options: [:], operationQueue: queue) { url, err in
                var problem: String?
                if let err {
                    logError("could not save a dropped item", err)
                    // Seen when an attachment is dragged before the app has finished loading it.
                    let nothing = (err as NSError).domain == NSCocoaErrorDomain && (err as NSError).code == NSUserCancelledError
                    problem = nothing ? "The other app didn't hand over an item. Wait a moment and drag it again."
                                      : "An item wasn't saved. \(err.localizedDescription)"
                } else if url.deletingLastPathComponent().resolvingSymlinksInPath().path != dir.resolvingSymlinksInPath().path {
                    logError("an app saved a dropped item outside its folder")
                    problem = "The other app saved an item in the wrong place."
                } else {
                    do { try Store.setMark(url) } catch { logError("could not mark a saved item", error) }
                }
                DispatchQueue.main.async {
                    if problem == nil && !saved.insert(url).inserted {
                        problem = "Two items had the same name, so only one was kept. Drag the other one on its own."
                    }
                    left -= 1
                    if left == 0 { pending -= 1 }
                    // Once the whole drop is in, anything a failed save left behind is marked for clean-up.
                    if left == 0 && pending == 0 { self.queue.addOperation { Store.markLeftovers(in: dir) } }
                    self.finish(save, problem == nil ? .file(url) : nil, problem, last: left == 0)
                }
            }
            // An older app can put several files in one promise. The names are known once it has been called in.
            left = max(1, promise.fileNames.count)
        }
    }

    private func keepCopy(of url: URL) {
        let save = saves.start(), store = self.store
        queue.addOperation {
            var kept = url, dir: URL?, problem: String?
            do {
                let folder = try store.newFolder(); dir = folder
                let copy = folder.appendingPathComponent(url.lastPathComponent)
                try FileManager.default.copyItem(at: url, to: copy)
                kept = copy
            } catch {
                logError("could not copy a file from another app's storage", error)
                if let dir { Store.markLeftovers(in: dir) }
                // The original still works for as long as the other app keeps it.
                problem = "A file couldn't be copied. It's on the shelf, but the other app may delete it."
            }
            if problem == nil { do { try Store.setMark(kept) } catch { logError("could not mark a saved item", error) } }
            DispatchQueue.main.async { self.finish(save, .file(kept), problem) }
        }
    }

    private func save(_ data: Data, ext: String) {
        let save = saves.start(), store = self.store
        queue.addOperation {
            var saved: Item?, dir: URL?
            do {
                let folder = try store.newFolder(); dir = folder
                let image = imageToSave(data, ext: ext)
                let url = folder.appendingPathComponent("Image.\(image.ext)")
                try image.data.write(to: url)
                saved = .file(url)
                try Store.setMark(url)
            } catch {
                logError("could not save an image", error)
                if let dir { Store.markLeftovers(in: dir) }
            }
            DispatchQueue.main.async { self.finish(save, saved, saved == nil ? App.noFolder : nil) }
        }
    }

    private static let noFolder = "An item wasn't saved. Check free space, and that Hold may use Downloads in System Settings > Privacy & Security."

    /// Called on the main thread as each item is saved. Failures stay in the message until the next drop.
    /// - Parameter last: false while the same save still has more files to come.
    private func finish(_ save: Saves.ID, _ item: Item?, _ problem: String?, last: Bool = true) {
        // Clear was pressed in the meantime, so the item stays off the shelf.
        guard saves.isWanted(save) else { return }
        if last { saves.end(save) }
        if let problem { problems.append(problem) }
        if let item { add(item) } else { report() }
    }

    private func add(_ item: Item) {
        if !items.contains(item) { items.append(item) }
        report(); refresh()
    }
    private func report() {
        var kinds: [String] = []
        for p in problems where !kinds.contains(p) { kinds.append(p) }
        if !problems.isEmpty { say((problems.count > 1 ? "\(problems.count) problems. " : "") + kinds.joined(separator: " ")) }
        else if saves.running > 0 { say("Saving \(saves.running)…") }
        else { say("\(items.count) on the shelf. Drag out, or double-click to copy.") }
    }
    private func say(_ s: String) { status.stringValue = s; status.toolTip = s }
    private func refresh() {
        table.reloadData()
        dragAll.count = items.filter(\.exists).count
        symbol.button?.title = items.isEmpty ? "" : " \(items.count)"
        symbol.length = 44 + 9 * CGFloat("\(items.count)".count - 1)
    }
    @objc private func clearList() { items = []; problems = []; saves.clear(); say("List cleared. No files were deleted."); refresh() }

    // MARK: Copy

    @objc private func copyClicked() {
        if items.indices.contains(table.clickedRow) { copy([items[table.clickedRow]]) }
    }
    @objc private func copySelected() {
        let chosen = items.count == 1 ? items : table.selectedRowIndexes.filter(items.indices.contains).map { items[$0] }
        if chosen.isEmpty { say(items.isEmpty ? "Nothing on the shelf to copy." : "Click an item first, then press Copy.") } else { copy(chosen) }
    }
    private func copy(_ chosen: [Item]) {
        let found = chosen.filter(\.exists)
        if found.isEmpty { say("That file has been moved or deleted."); return }
        copyItems(found, to: .general)
        let gone = chosen.count - found.count
        say((found.count == 1 ? "Copied. Paste it where you need it." : "Copied \(found.count) items. Paste them where you need them.")
            + (gone == 0 ? "" : " Left out \(gone) moved or deleted."))
    }

    // MARK: Open at login

    private func refreshLogin() { login.state = SMAppService.mainApp.status == .enabled ? .on : .off }
    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if login.state == .on { try service.register() } else { try service.unregister() }
            if service.status == .requiresApproval {
                say("Allow Hold in System Settings > General > Login Items.")
                SMAppService.openSystemSettingsLoginItems()
            }
        } catch { logError("could not change Open at login", error); say("Could not change Open at login") }
        refreshLogin()
    }

    // MARK: List

    func numberOfRows(in t: NSTableView) -> Int { items.count }
    func tableView(_ t: NSTableView, viewFor c: NSTableColumn?, row: Int) -> NSView? {
        let item = items[row], here = item.exists
        let img = NSImageView(image: item.icon)
        img.widthAnchor.constraint(equalToConstant: 20).isActive = true
        img.heightAnchor.constraint(equalToConstant: 20).isActive = true
        let l = NSTextField(labelWithString: here ? item.name : "\(item.name) (moved or deleted)")
        l.lineBreakMode = .byTruncatingMiddle
        if !here { l.textColor = .secondaryLabelColor }
        l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let v = NSStackView(views: [img, l]); v.toolTip = item.detail
        return v
    }
    func tableView(_ t: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? { items[row].exists ? items[row].writer : nil }
}
