import AppKit
import PDFKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var didFinishLaunching = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        Settings.registerDefaults()
        Fonts.registerBundled()
        _ = LemmaDocumentController() // becomes NSDocumentController.shared
        NSApp.mainMenu = MainMenu.build()
        UserDefaults.standard.set(true, forKey: "NSQuitAlwaysKeepsWindows")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        didFinishLaunching = true
        SelfTest.startIfRequested()
        SidebarTest.startIfRequested()
        RefTest.startUITestIfRequested()
        // Warm up MathJax so the first comment feels instant.
        DispatchQueue.main.async { _ = MathEngine.shared.render("x", display: false, definitions: Settings.preamble) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            if NSDocumentController.shared.documents.isEmpty,
               ProcessInfo.processInfo.environment["LEMMA_SELFTEST"] == nil,
               ProcessInfo.processInfo.environment["LEMMA_REFUI_TEST"] == nil {
                NSDocumentController.shared.openDocument(nil)
            }
        }
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { false }

    /// A note being written is finished before quitting, so it is saved with the document.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        for doc in NSDocumentController.shared.documents {
            for wc in doc.windowControllers { (wc as? DocumentWindowController)?.commitEditing() }
        }
        return .terminateNow
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { NSDocumentController.shared.openDocument(nil) }
        return false
    }

    @objc func showSettings(_ sender: Any?) {
        SettingsWindowController.shared.showWindow(nil)
        SettingsWindowController.shared.window?.makeKeyAndOrderFront(nil)
    }

    @objc func showHelp(_ sender: Any?) {
        HelpWindowController.shared.showWindow(nil)
    }
}

final class LemmaDocumentController: NSDocumentController {
    override var defaultType: String? { "com.adobe.pdf" }
    override var documentClassNames: [String] { ["LemmaDocument"] }
    override func documentClass(forType typeName: String) -> AnyClass? { LemmaDocument.self }
    override func typeForContents(of url: URL) throws -> String { "com.adobe.pdf" }
}

// MARK: - Menus

enum MainMenu {
    static func build() -> NSMenu {
        let main = NSMenu()
        main.addItem(submenu(appMenu()))
        main.addItem(submenu(fileMenu()))
        main.addItem(submenu(editMenu()))
        main.addItem(submenu(viewMenu()))
        main.addItem(submenu(goMenu()))
        main.addItem(submenu(toolsMenu()))
        let window = windowMenu()
        main.addItem(submenu(window))
        NSApp.windowsMenu = window
        let help = helpMenu()
        main.addItem(submenu(help))
        NSApp.helpMenu = help
        return main
    }

    private static func submenu(_ m: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: m.title, action: nil, keyEquivalent: "")
        item.submenu = m
        return item
    }

    private static func item(_ title: String, _ action: Selector?, _ key: String = "",
                             _ mods: NSEvent.ModifierFlags = .command, tag: Int = 0) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.keyEquivalentModifierMask = mods
        i.tag = tag
        return i
    }

    private static func appMenu() -> NSMenu {
        let m = NSMenu(title: "Lemma")
        m.addItem(item("About Lemma", #selector(NSApplication.orderFrontStandardAboutPanel(_:))))
        m.addItem(.separator())
        m.addItem(item("Settings…", #selector(AppDelegate.showSettings(_:)), ","))
        m.addItem(.separator())
        let services = NSMenu(title: "Services")
        NSApp.servicesMenu = services
        m.addItem(submenu(services))
        m.addItem(.separator())
        m.addItem(item("Hide Lemma", #selector(NSApplication.hide(_:)), "h"))
        m.addItem(item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]))
        m.addItem(item("Show All", #selector(NSApplication.unhideAllApplications(_:))))
        m.addItem(.separator())
        m.addItem(item("Quit Lemma", #selector(NSApplication.terminate(_:)), "q"))
        return m
    }

    private static func fileMenu() -> NSMenu {
        let m = NSMenu(title: "File")
        m.addItem(item("Open…", #selector(NSDocumentController.openDocument(_:)), "o"))
        // Open Recent is AppKit's: it adds the menu (and keeps its list) after "Open…" by itself.
        m.addItem(.separator())
        m.addItem(item("Open in Preview", #selector(LemmaDocument.openInPreview(_:)), "p", [.command, .option]))
        m.addItem(.separator())
        m.addItem(item("Close", #selector(NSWindow.performClose(_:)), "w"))
        m.addItem(item("Save", #selector(NSDocument.save(_:)), "s"))
        m.addItem(item("Duplicate", #selector(NSDocument.duplicate(_:)), "s", [.command, .shift]))
        m.addItem(item("Export Reading Copy…", #selector(DocumentWindowController.exportReadingCopy(_:)), "", []))
        m.addItem(item("Rename…", #selector(NSDocument.rename(_:))))
        m.addItem(item("Move To…", #selector(NSDocument.move(_:))))
        m.addItem(item("Revert To Saved", #selector(NSDocument.revertToSaved(_:))))
        m.addItem(.separator())
        m.addItem(item("Print…", #selector(NSDocument.printDocument(_:)), "p"))
        return m
    }

    private static func editMenu() -> NSMenu {
        let m = NSMenu(title: "Edit")
        m.addItem(item("Undo", Selector(("undo:")), "z"))
        m.addItem(item("Redo", Selector(("redo:")), "z", [.command, .shift]))
        m.addItem(.separator())
        m.addItem(item("Cut", #selector(NSText.cut(_:)), "x"))
        m.addItem(item("Copy", #selector(NSText.copy(_:)), "c"))
        m.addItem(item("Paste", #selector(NSText.paste(_:)), "v"))
        m.addItem(item("Delete", #selector(NSText.delete(_:))))
        m.addItem(item("Select All", #selector(NSText.selectAll(_:)), "a"))
        m.addItem(.separator())
        let find = NSMenu(title: "Find")
        find.addItem(item("Find…", #selector(DocumentWindowController.focusSearch(_:)), "f"))
        find.addItem(item("Find Next", #selector(DocumentWindowController.findNext(_:)), "g"))
        find.addItem(item("Find Previous", #selector(DocumentWindowController.findPrevious(_:)), "g", [.command, .shift]))
        find.addItem(item("Use Selection for Find", #selector(DocumentWindowController.useSelectionForFind(_:)), "e"))
        m.addItem(submenu(find))
        return m
    }

    private static func viewMenu() -> NSMenu {
        let m = NSMenu(title: "View")
        m.addItem(item("Show Sidebar", #selector(NSSplitViewController.toggleSidebar(_:)), "s", [.command, .control]))
        m.addItem(item("Table of Contents", #selector(DocumentWindowController.showOutline(_:)), "2", [.command, .option]))
        m.addItem(item("Page Thumbnails", #selector(DocumentWindowController.showThumbnails(_:)), "3", [.command, .option]))
        m.addItem(item("Notes", #selector(DocumentWindowController.showComments(_:)), "4", [.command, .option]))
        m.addItem(.separator())
        m.addItem(item("Actual Size", #selector(DocumentWindowController.actualSize(_:)), "0"))
        m.addItem(item("Zoom to Fit", #selector(DocumentWindowController.zoomToFit(_:)), "9"))
        m.addItem(item("Zoom In", #selector(DocumentWindowController.zoomIn(_:)), "+"))
        m.addItem(item("Zoom Out", #selector(DocumentWindowController.zoomOut(_:)), "-"))
        m.addItem(.separator())
        m.addItem(item("Continuous Scroll", #selector(DocumentWindowController.setDisplayMode(_:)), "", tag: 1))
        m.addItem(item("Single Page", #selector(DocumentWindowController.setDisplayMode(_:)), "", tag: 0))
        m.addItem(item("Two Pages", #selector(DocumentWindowController.setDisplayMode(_:)), "", tag: 3))
        m.addItem(.separator())
        m.addItem(item("Detected References…", #selector(DocumentWindowController.showDetectedReferences(_:)), "r", [.command, .option, .shift]))
        m.addItem(.separator())
        m.addItem(item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]))
        return m
    }

    private static func goMenu() -> NSMenu {
        let m = NSMenu(title: "Go")
        let up = String(Character(UnicodeScalar(NSUpArrowFunctionKey)!))
        let down = String(Character(UnicodeScalar(NSDownArrowFunctionKey)!))
        m.addItem(item("Previous Page", #selector(DocumentWindowController.previousPage(_:)), up, [.command, .option]))
        m.addItem(item("Next Page", #selector(DocumentWindowController.nextPage(_:)), down, [.command, .option]))
        m.addItem(item("First Page", #selector(DocumentWindowController.firstPage(_:)), up, [.command]))
        m.addItem(item("Last Page", #selector(DocumentWindowController.lastPage(_:)), down, [.command]))
        m.addItem(.separator())
        m.addItem(item("Back", #selector(DocumentWindowController.goBack(_:)), "["))
        m.addItem(item("Forward", #selector(DocumentWindowController.goForward(_:)), "]"))
        m.addItem(item("Remember This Place", #selector(DocumentWindowController.markPlace(_:)), "d"))
        let recent = NSMenuItem(title: "Recent Places", action: nil, keyEquivalent: "")
        recent.submenu = NSMenu(title: "Recent Places")
        recent.submenu?.delegate = RecentPlacesMenu.shared
        m.addItem(recent)
        m.addItem(.separator())
        m.addItem(item("Go to Page…", #selector(DocumentWindowController.goToPagePrompt(_:)), "g", [.command, .option]))
        m.addItem(.separator())
        m.addItem(item("Next Note", #selector(DocumentWindowController.nextComment(_:)), down, [.command, .control]))
        m.addItem(item("Previous Note", #selector(DocumentWindowController.previousComment(_:)), up, [.command, .control]))
        return m
    }

    private static func toolsMenu() -> NSMenu {
        let m = NSMenu(title: "Tools")
        m.addItem(item("Add Note", #selector(DocumentWindowController.addComment(_:)), "n", [.command, .control]))
        m.addItem(item("Highlight", #selector(DocumentWindowController.highlightSelection(_:)), "h", [.command, .control]))
        m.addItem(.separator())
        m.addItem(item("Open or Close Note", #selector(DocumentWindowController.toggleSelectedComment(_:)), "", []))
        m.addItem(item("Edit Note", #selector(DocumentWindowController.editSelectedComment(_:)), "", []))
        m.addItem(item("Delete Note", #selector(DocumentWindowController.deleteSelectedComment(_:)), "", []))
        m.addItem(.separator())
        let left = String(Character(UnicodeScalar(NSLeftArrowFunctionKey)!))
        let right = String(Character(UnicodeScalar(NSRightArrowFunctionKey)!))
        m.addItem(item("Open All Notes", #selector(DocumentWindowController.openAll(_:)), right, [.command, .option, .shift]))
        m.addItem(item("Close All Notes", #selector(DocumentWindowController.closeAll(_:)), left, [.command, .option, .shift]))
        m.addItem(.separator())
        m.addItem(item("Filter Notes…", #selector(DocumentWindowController.filterNotes(_:)), "f", [.command, .option]))
        m.addItem(item("Macros for This Paper…", #selector(DocumentWindowController.editPaperMacros(_:)), "", []))
        m.addItem(item("Export Notes as Markdown…", #selector(DocumentWindowController.exportNotes(_:)), "", []))
        return m
    }

    private static func windowMenu() -> NSMenu {
        let m = NSMenu(title: "Window")
        m.addItem(item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"))
        m.addItem(item("Zoom", #selector(NSWindow.performZoom(_:))))
        m.addItem(.separator())
        m.addItem(item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:))))
        return m
    }

    private static func helpMenu() -> NSMenu {
        let m = NSMenu(title: "Help")
        m.addItem(item("Lemma Help", #selector(AppDelegate.showHelp(_:)), "?"))
        return m
    }
}

/// Go ▸ Recent Places: the Back list of the front window, newest first. The highlighted place is
/// previewed beside the menu, as a link is.
final class RecentPlacesMenu: NSObject, NSMenuDelegate {
    static let shared = RecentPlacesMenu()
    private weak var wc: DocumentWindowController?
    private let preview = PlacePreviewPanel()

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        wc = (NSApp.mainWindow?.windowController as? DocumentWindowController)
            ?? NSApp.orderedWindows.lazy.compactMap { $0.windowController as? DocumentWindowController }.first
        guard let wc, !wc.trail.back.isEmpty else {
            let none = NSMenuItem(title: "No Places Yet", action: nil, keyEquivalent: "")
            none.isEnabled = false
            menu.addItem(none)
            return
        }
        for (i, p) in wc.trail.back.enumerated().reversed() {
            let item = NSMenuItem(title: (p.marked ? "★ " : "") + p.label,
                                  action: #selector(DocumentWindowController.goToTrailPlace(_:)), keyEquivalent: "")
            item.tag = i
            item.target = wc
            menu.addItem(item)
        }
    }

    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        guard let item, item.action == #selector(DocumentWindowController.goToTrailPlace(_:)), let wc,
              item.tag < wc.trail.back.count, let doc = wc.reader.document else { preview.hide(); return }
        let p = wc.trail.back[item.tag]
        guard let page = doc.page(at: p.page) else { preview.hide(); return }
        preview.show(PDFDestination(page: page, at: p.point), on: page, caption: p.label, beside: menu)
    }

    func menuDidClose(_ menu: NSMenu) { preview.hide() }
}

/// A page preview floating beside an open menu (menus have no views of their own to anchor a
/// popover to): to its right where there is room, otherwise to its left.
final class PlacePreviewPanel {
    private var panel: NSPanel?

    func show(_ dest: PDFDestination, on page: PDFPage, caption: String, beside menu: NSMenu) {
        guard let image = LinkPreviewController.render(dest, on: page, fromText: true) else { hide(); return }
        let panel = self.panel ?? make()
        self.panel = panel
        guard let effect = panel.contentView as? NSVisualEffectView,
              let stack = effect.subviews.first as? NSStackView,
              let iv = stack.views.first as? NSImageView, let label = stack.views.last as? NSTextField else { return }
        iv.image = image
        let idx = (page.document?.index(for: page) ?? 0) + 1
        let pageName = page.label.map { $0 != "\(idx)" ? "Page \($0)" : "Page \(idx)" } ?? "Page \(idx)"
        label.stringValue = (caption.isEmpty ? pageName : caption) + "  ·  click to go back here"
        let size = stack.fittingSize
        let mouse = NSEvent.mouseLocation
        let menuFrame = PlacePreviewPanel.openMenuFrame(containing: mouse) ?? NSRect(x: mouse.x - menu.size.width / 2, y: mouse.y - menu.size.height, width: menu.size.width, height: menu.size.height)
        let screen = NSScreen.screens.first { $0.frame.intersects(menuFrame) }?.visibleFrame ?? NSScreen.main?.visibleFrame ?? .zero
        var x = menuFrame.maxX + 6
        if x + size.width > screen.maxX { x = menuFrame.minX - 6 - size.width }
        // Its top level with the highlighted item, kept on the screen.
        let y = min(max(mouse.y + 14 - size.height, screen.minY), screen.maxY - size.height)
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
    }

    func hide() { panel?.orderOut(nil) }

    private func make() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        let effect = NSVisualEffectView()
        effect.material = .popover
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 10
        effect.layer?.masksToBounds = true
        let iv = NSImageView()
        iv.imageScaling = .scaleNone
        iv.wantsLayer = true
        iv.layer?.cornerRadius = 6
        iv.layer?.masksToBounds = true
        let label = NSTextField(labelWithString: "")
        label.font = .systemFont(ofSize: 10.5, weight: .medium)
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let stack = NSStackView(views: [iv, label])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 10, bottom: 8, right: 10)
        stack.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: effect.leadingAnchor), stack.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            stack.topAnchor.constraint(equalTo: effect.topAnchor), stack.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
        ])
        panel.contentView = effect
        return panel
    }

    /// The frame of this app's open menu under the pointer (the submenu being looked at), from the
    /// window server, in Cocoa's coordinates.
    static func openMenuFrame(containing point: NSPoint) -> NSRect? {
        let pid = Int(ProcessInfo.processInfo.processIdentifier)
        let level = Int(CGWindowLevelForKey(.popUpMenuWindow))
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]],
              let primary = NSScreen.screens.first?.frame else { return nil }
        let menus: [NSRect] = list.compactMap { w in
            guard (w[kCGWindowOwnerPID as String] as? Int) == pid, (w[kCGWindowLayer as String] as? Int) == level,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = b["X"], let y = b["Y"], let wd = b["Width"], let h = b["Height"] else { return nil }
            return NSRect(x: x, y: primary.maxY - y - h, width: wd, height: h)
        }
        return menus.first { $0.contains(point) } ?? menus.last
    }
}
