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

    func applicationDidFinishLaunching(_ n: Notification) {
        symbol = NSStatusBar.system.statusItem(withLength: 44)
        let b = symbol.button!
        b.image = NSImage(systemSymbolName: "tray.and.arrow.down.fill", accessibilityDescription: "Hold")
        b.imagePosition = .imageLeading
        b.toolTip = "Hold: drop anything here, click to open"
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

    private func toggle() { if panel.isVisible { panel.orderOut(nil) } else { show() } }

    /// Opens under the pointer, on whichever screen it is on, without taking focus from the current app.
    private func show() {
        items.removeAll { !$0.exists }
        refresh(); refreshLogin()
        let m = NSEvent.mouseLocation
        let vis = (NSScreen.screens.first { NSMouseInRect(m, $0.frame, false) } ?? NSScreen.main)?.visibleFrame ?? .zero
        let x = min(max(m.x - panel.frame.width / 2, vis.minX + 8), vis.maxX - panel.frame.width - 8)
        panel.setFrameTopLeftPoint(NSPoint(x: x, y: vis.maxY - 4))
        panel.orderFrontRegardless()
    }

    // MARK: Receiving

    private func receive(_ s: NSDraggingInfo) -> Bool {
        let pb = s.draggingPasteboard
        // Outlook, Mail, browsers and others hand over a promise: the app writes the file where we ask.
        let promises = (pb.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver]) ?? []
        if !promises.isEmpty { return receive(promises) }
        let dropped = readDrop(pb)
        if dropped.isEmpty { logError("a drop had nothing usable in it"); say("Nothing usable in that drop"); return false }
        for d in dropped {
            switch d {
            case .link(let u, let title): add(.link(u, title: title))
            case .text(let t): add(.text(t))
            case .file(let u) where !isShortLived(u): add(.file(u))
            case .file(let u): keepCopy(of: u)
            case .image(let data, let ext): save(data, ext: ext)
            }
        }
        return true
    }

    private func receive(_ promises: [NSFilePromiseReceiver]) -> Bool {
        say("Saving…")
        var started = false
        for p in promises {
            // One folder per item, so two emails with the same subject cannot collide.
            let dir: URL
            do { dir = try store.newFolder() }
            catch { logError("could not create a save folder", error); say("Could not create the save folder"); continue }
            started = true
            p.receivePromisedFiles(atDestination: dir, options: [:], operationQueue: queue) { url, err in
                if let err { logError("could not save a dropped item", err) }
                else { do { try Store.setMark(url) } catch { logError("could not mark a saved item", error) } }
                DispatchQueue.main.async {
                    if let err {
                        // Seen when an attachment is dragged before the app has finished loading it.
                        let nothing = (err as NSError).domain == NSCocoaErrorDomain && (err as NSError).code == NSUserCancelledError
                        self.say(nothing ? "The other app didn't hand over the file. Wait a moment and drag it again."
                                         : "Could not save it: \(err.localizedDescription)")
                    } else { self.add(.file(url)) }
                }
            }
        }
        return started
    }

    private func keepCopy(of url: URL) {
        say("Saving…")
        let store = self.store
        queue.addOperation {
            var kept = url
            do {
                let copy = try store.newFolder().appendingPathComponent(url.lastPathComponent)
                try FileManager.default.copyItem(at: url, to: copy)
                kept = copy
                try Store.setMark(copy)
            } catch { logError("could not copy a file from another app's storage", error) }
            // If the copy failed, the original still works for as long as the other app keeps it.
            DispatchQueue.main.async { self.add(.file(kept)) }
        }
    }

    private func save(_ data: Data, ext: String) {
        do {
            let url = try store.newFolder().appendingPathComponent("Image.\(ext)")
            try data.write(to: url)
            try Store.setMark(url)
            add(.file(url))
        } catch { logError("could not save an image", error); say("Could not save the image") }
    }

    private func add(_ item: Item) {
        if !items.contains(item) { items.append(item) }
        say("\(items.count) on the shelf. Drag out, or double-click to copy."); refresh()
    }
    private func say(_ s: String) { status.stringValue = s }
    private func refresh() { table.reloadData(); dragAll.count = items.count; symbol.button?.title = items.isEmpty ? "" : " \(items.count)" }
    @objc private func clearList() { items = []; say("List cleared. No files were deleted."); refresh() }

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
        say(found.count == 1 ? "Copied. Paste it where you need it." : "Copied \(found.count) items. Paste them where you need them.")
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
        let img = NSImageView(image: items[row].icon)
        img.widthAnchor.constraint(equalToConstant: 20).isActive = true
        img.heightAnchor.constraint(equalToConstant: 20).isActive = true
        let l = NSTextField(labelWithString: items[row].name); l.lineBreakMode = .byTruncatingMiddle
        l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return NSStackView(views: [img, l])
    }
    func tableView(_ t: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? { items[row].writer }
}
