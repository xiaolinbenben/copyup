import AppKit
import Dependencies
import DependenciesTestSupport
import Testing
#if APP_STORE
@testable import CopyUpStore
#else
@testable import CopyUp
#endif

@MainActor
struct CopyUpMenuRowViewTests {
    @Test
    func setupShowsTheClipboardIconAndConnectsTheMainMenu() throws {
        let manager = MenuManager()
        manager.setup()
        let item = manager.statusBarItem
        defer { NSStatusBar.system.removeStatusItem(item) }

        let image = try #require(item.button?.image)
        #expect(item.isVisible)
        #expect(image.isTemplate)
        #expect(item.menu === manager.clipMenu)
    }

    @Test
    func clickingImageStarDoesNotPasteOrDuplicate() throws {
        let image = NSImage.create(with: .blue, size: NSSize(width: 4, height: 4))
        let content = try #require(PasteboardContent(image: image))
        let entry = CopyUpMenuEntry(
            kind: .history(.init(rawValue: content.hash)),
            title: "",
            image: image,
            listNumber: 1,
            showsNumber: false,
            favorite: SnippetInput(history: content).map(MenuFavorite.single),
            isFavorited: false
        )
        var saved = [SnippetInput]()
        let callbacks = CopyUpMenuCallbacks(
            selectTab: { _ in },
            selectEntry: { _, _ in Issue.record("Clicking the star should not paste") },
            deleteEntry: { _ in Issue.record("Clicking the star should not delete") },
            favoriteEntry: { favorite in
                guard case .single(let input) = favorite else { return false }
                saved.append(input)
                return true
            },
            clearHistory: {},
            editFavorites: {},
            showPreferences: {},
            quit: {}
        )
        let row = CopyUpMenuRowView(width: 360, entry: entry, numericShortcut: nil, callbacks: callbacks)
        let buttons = row.subviews.compactMap { $0 as? NSButton }
        let star = try #require(buttons.first { $0.action == NSSelectorFromString("favoriteEntry") })

        star.performClick(nil)
        star.performClick(nil)

        #expect(saved.count == 1)
        #expect(saved.first?.imageData == content.imageData)
    }

    @Test
    func numericShortcutConsumesCommandWhileMousePreservesIt() throws {
        let image = NSImage.create(with: .blue, size: NSSize(width: 4, height: 4))
        let entry = CopyUpMenuEntry(
            kind: .history(.init(rawValue: "image")), title: "", image: image, listNumber: 1,
            showsNumber: false, favorite: nil, isFavorited: false
        )
        var selections = [NSEvent.ModifierFlags]()
        let callbacks = CopyUpMenuCallbacks(
            selectTab: { _ in },
            selectEntry: { _, modifiers in selections.append(modifiers) },
            deleteEntry: { _ in Issue.record("Selecting a row should not delete it") },
            favoriteEntry: { _ in false },
            clearHistory: {}, editFavorites: {}, showPreferences: {}, quit: {}
        )
        let panel = CopyUpMenuPanelView(callbacks: callbacks)
        panel.configure(showsClearHistoryButton: false, usesNumericShortcuts: true, numericShortcutsStartAtZero: false)
        panel.update(tab: .history, list: CopyUpMenuList(count: 1, kind: { _ in entry.kind }, load: { _ in [0: entry] }))
        let shortcut = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
            windowNumber: 0, context: nil, characters: "1", charactersIgnoringModifiers: "1",
            isARepeat: false, keyCode: 18
        ))
        #expect(panel.performKeyEquivalent(with: shortcut))
        #expect(selections == [[]])

        let row = CopyUpMenuRowView(width: 360, entry: entry, numericShortcut: "⌘1", callbacks: callbacks)
        let click = try #require(NSEvent.mouseEvent(
            with: .leftMouseDown, location: .zero, modifierFlags: .command, timestamp: 0,
            windowNumber: 0, context: nil, eventNumber: 1, clickCount: 1, pressure: 1
        ))
        row.mouseDown(with: click)
        #expect(selections == [[], .command])
    }

    @Test
    func freeEditionFooterScrollsAfterLastRow() throws {
        let panel = CopyUpMenuPanelView(callbacks: CopyUpMenuCallbacks(
            selectTab: { _ in }, selectEntry: { _, _ in }, deleteEntry: { _ in }, favoriteEntry: { _ in false },
            clearHistory: {}, editFavorites: {}, showPreferences: {}, quit: {}
        ))
        panel.frame.size.width = 360
        let scroll = try #require(panel.subviews.compactMap { $0 as? NSScrollView }.first)
        let document = try #require(scroll.documentView)
        let kind: (Int) -> CopyUpMenuEntry.Kind = { .history(.init(rawValue: String($0))) }
        let list = CopyUpMenuList(count: 10, kind: kind) { indices in
            Dictionary(uniqueKeysWithValues: indices.map { i in
                (i, CopyUpMenuEntry(kind: kind(i), title: "Row \(i)", image: nil, listNumber: i + 1,
                                    showsNumber: false, favorite: nil, isFavorited: false))
            })
        }
        panel.update(tab: .history, list: list)
        panel.layoutSubtreeIfNeeded()
        let button = document.subviews.flatMap(\.subviews).compactMap { $0 as? NSButton }.first {
            $0.action == NSSelectorFromString("openAppStore")
        }
        #expect(scroll.frame.minY == 0)
        #if APP_STORE
        #expect(button == nil)
        #else
        let storeButton = try #require(button)
        let footer = try #require(storeButton.superview)
        let label = try #require(footer.subviews.compactMap { $0 as? NSTextField }.first)
        let clip = scroll.contentView
        #expect(!clip.bounds.intersects(footer.frame))
        clip.scroll(to: NSPoint(x: 0, y: document.frame.height - clip.bounds.height))
        let lastY = try #require(document.subviews.compactMap { $0 as? CopyUpMenuRowView }.map { $0.frame.maxY }.max())
        #expect(footer.frame.minY > lastY)
        #expect(footer.frame.maxY == clip.bounds.maxY)
        #expect(label.stringValue.contains("10"))
        #expect(label.intrinsicContentSize.width <= label.frame.width)
        #expect(label.frame.maxX < storeButton.frame.minX)
        panel.update(tab: .favorites, list: CopyUpMenuList(count: 0, kind: kind, load: { _ in [:] }))
        let emptyLabel = try #require(document.subviews.compactMap { $0 as? NSTextField }.first)
        #expect(footer.frame.minY > emptyLabel.frame.maxY)
        #expect(footer.frame.maxY < clip.bounds.maxY)
        #expect(label.stringValue.contains("5"))
        #expect(label.intrinsicContentSize.width <= label.frame.width)
        #endif
    }

    @Test
    func longListLoadsOnlyVisibleRowsAndKeepsAbsoluteShortcuts() throws {
        var loaded = [Int]()
        var selected = [String]()
        let callbacks = CopyUpMenuCallbacks(
            selectTab: { _ in },
            selectEntry: { kind, flags in
                if case .history(let id) = kind { selected.append(id.rawValue) }
                #expect(flags.isEmpty)
            },
            deleteEntry: { _ in }, favoriteEntry: { _ in false },
            clearHistory: {}, editFavorites: {}, showPreferences: {}, quit: {}
        )
        let panel = CopyUpMenuPanelView(callbacks: callbacks)
        panel.configure(showsClearHistoryButton: false, usesNumericShortcuts: true, numericShortcutsStartAtZero: false)
        let scroll = try #require(panel.subviews.compactMap { $0 as? NSScrollView }.first)
        let document = try #require(scroll.documentView)
        let clip = scroll.contentView
        let size = panel.frame.size
        let image = NSImage.create(with: .blue, size: NSSize(width: 2, height: 8))
        let kind: (Int) -> CopyUpMenuEntry.Kind = { .history(.init(rawValue: String($0))) }
        let list = CopyUpMenuList(count: 1000, kind: kind) { indices in
            loaded += indices
            var entries = [Int: CopyUpMenuEntry]()
            for index in indices {
                entries[index] = CopyUpMenuEntry(
                    kind: kind(index), title: "Row \(index)", image: index.isMultiple(of: 2) ? image : nil,
                    listNumber: index + 1, showsNumber: false, favorite: nil, isFavorited: false
                )
            }
            return entries
        }
        panel.update(tab: .history, list: list)
        #expect(clip.bounds.minY == 0)
        #expect(loaded.first == 0)
        #expect(loaded.count <= 11)
        let first = try #require(document.subviews.first as? CopyUpMenuRowView)
        #expect(first.preferredHeight == first.frame.width * 0.75)
        let initialCount = loaded.count
        panel.layoutSubtreeIfNeeded()
        #expect(loaded.count == initialCount)

        clip.scroll(to: NSPoint(x: 0, y: document.frame.midY))
        #expect(first.superview == nil)
        #expect(loaded.contains { (490...510).contains($0) })
        #expect(loaded.count <= initialCount + 11)
        let beforeEnd = loaded.count
        clip.scroll(to: NSPoint(x: 0, y: document.frame.height - clip.bounds.height))
        #expect(loaded.contains(999))
        #expect(loaded.count <= beforeEnd + 11)
        #expect(abs(clip.bounds.maxY - document.frame.height) < 1)
        #expect(document.subviews.count <= 11)
        #expect(document.subviews.contains { row in
            row.subviews.contains { ($0 as? NSTextField)?.stringValue == "Row 999" }
        })

        let atEnd = loaded.count
        for key in ["1", "0"] {
            let event = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                windowNumber: 0, context: nil, characters: key, charactersIgnoringModifiers: key,
                isARepeat: false, keyCode: 0
            ))
            #expect(panel.performKeyEquivalent(with: event))
        }
        #expect(selected == ["0", "9"])
        #expect(loaded.count == atEnd)
        clip.scroll(to: .zero)
        #expect(loaded.dropFirst(atEnd).first == 0)
        #expect(document.subviews.contains { $0 is CopyUpMenuRowView && $0.frame.minY == 0 })

        clip.scroll(to: NSPoint(x: 0, y: document.frame.midY))
        panel.update(tab: .favorites, list: CopyUpMenuList(count: 0, kind: kind, load: { _ in
            Issue.record("Empty tabs should not load rows")
            return [:]
        }))
        #expect(panel.frame.size == size)
        #expect(clip.bounds.minY == 0)
        #expect(document.subviews.first is NSTextField)
        panel.update(tab: .history, list: list)
        #expect(clip.bounds.minY == 0)
        #expect(document.subviews.first is CopyUpMenuRowView)
        panel.clear()
        #expect(document.subviews.isEmpty)
    }

    @Test
    func measuringImagesAboveViewportAndDeletingAtEndKeepsPosition() throws {
        let callbacks = CopyUpMenuCallbacks(
            selectTab: { _ in }, selectEntry: { _, _ in }, deleteEntry: { _ in }, favoriteEntry: { _ in false },
            clearHistory: {}, editFavorites: {}, showPreferences: {}, quit: {}
        )
        let panel = CopyUpMenuPanelView(callbacks: callbacks)
        let scroll = try #require(panel.subviews.compactMap { $0 as? NSScrollView }.first)
        let document = try #require(scroll.documentView)
        let clip = scroll.contentView
        let image = NSImage.create(with: .blue, size: NSSize(width: 2, height: 8))
        var loadedCount = 0
        func images(_ count: Int) -> CopyUpMenuList {
            let kind: (Int) -> CopyUpMenuEntry.Kind = { .history(.init(rawValue: String($0))) }
            return CopyUpMenuList(count: count, kind: kind) { indices in
                loadedCount += indices.count
                return Dictionary(uniqueKeysWithValues: indices.map { index in
                    (index, CopyUpMenuEntry(
                        kind: kind(index), title: "", image: image, listNumber: index + 1,
                        showsNumber: false, favorite: nil, isFavorited: false
                    ))
                })
            }
        }
        panel.update(tab: .history, list: images(1000))
        #expect(loadedCount <= document.subviews.count + 2)
        clip.scroll(to: NSPoint(x: 0, y: document.frame.midY))
        let anchor = try #require(document.subviews.min { $0.frame.minY < $1.frame.minY })
        clip.scroll(to: NSPoint(x: 0, y: anchor.frame.minY - 20))
        #expect(abs(anchor.frame.minY - clip.bounds.minY - 20) < 1)

        panel.update(tab: .favorites, list: images(7))
        clip.scroll(to: NSPoint(x: 0, y: 120))
        panel.update(tab: .favorites, list: images(6))
        #expect(clip.bounds.minY == 120)
        clip.scroll(to: NSPoint(x: 0, y: document.frame.height - clip.bounds.height))
        panel.update(tab: .favorites, list: images(5))
        #expect(clip.bounds.minY > 0)
        #expect(abs(clip.bounds.maxY - document.frame.height) < 1)
    }
}

// MARK: - Clipboard history and favorites
extension CopyUpMenuRowViewTests {
    @Test(.dependencies { try $0.bootstrapDatabase() })
    func colorPreviewUsesCompleteHistoryTextAndRespectsPreference() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        AppEnvironment.push(defaults: defaults)
        defer {
            AppEnvironment.popLast()
            defaults.removePersistentDomain(forName: suite)
        }
        defaults.set(20, forKey: Constants.UserDefaults.maxMenuItemTitleLength)
        let history = PasteboardHistoryRepository()
        let snippets = SnippetRepository()
        let manager = withDependencies {
            $0.pasteboardHistoryRepository = history
            $0.snippetRepository = snippets
        } operation: { MenuManager() }
        let code = PasteboardContent.Asset(type: .string, data: Data("#ff0000".utf8))
        let full = try #require(PasteboardContent(assets: [code]))
        let multiline = try #require(PasteboardContent(assets: [.init(type: .string, data: Data("#00ff00\ntext".utf8))]))
        let image = NSImage.create(with: .blue, size: NSSize(width: 12, height: 1))
        let pixels = try #require(PasteboardContent(image: image))
        let mixed = try #require(PasteboardContent(assets: pixels.assets + [code]))
        for (index, content) in [full, mixed, multiline].enumerated() {
            history.save(id: .init(rawValue: content.hash), content: content, updateAt: index)
        }

        let menu = manager.clipMenu
        let panel = try #require(menu.item(at: 0)?.view)
        let scroll = try #require(panel.subviews.compactMap { $0 as? NSScrollView }.first)
        let document = try #require(scroll.documentView)
        for enabled in [true, false] {
            defaults.set(enabled, forKey: Constants.UserDefaults.showColorPreviewInTheMenu)
            manager.menuWillOpen(menu)
            defer { manager.menuDidClose(menu) }
            document.layoutSubtreeIfNeeded()
            let labels = document.subviews.flatMap(\.subviews).compactMap { $0 as? NSTextField }
            let label = try #require(labels.first { $0.stringValue == "#ff0000" })
            let row = try #require(label.superview)
            let preview = row.subviews.compactMap { $0 as? CopyUpAspectFillImageView }.first
            #expect(labels.contains { $0.stringValue == "#00ff00" })
            let images = document.subviews.flatMap(\.subviews).compactMap { $0 as? CopyUpAspectFillImageView }
            #expect(images.count == (enabled ? 2 : 1))
            #expect(images.contains { $0.frame == $0.superview?.bounds })
            if enabled {
                let swatch = try #require(preview)
                #expect(swatch.frame.size == NSSize(width: 20, height: 20))
                #expect(swatch.frame.maxX < label.frame.minX)
                let star = try #require(row.subviews.compactMap { $0 as? NSButton }.first {
                    $0.action == NSSelectorFromString("favoriteEntry")
                })
                star.performClick(nil)
                let saved = try #require(try snippets.fetchFolderDetails().first?.snippets.first)
                #expect(saved.content == "#ff0000")
                #expect(saved.imageData == nil)
            } else {
                #expect(preview == nil)
            }
        }
    }

    @Test(.dependencies { try $0.bootstrapDatabase() })
    func reopeningAndSwitchingTabsRefreshesStarsAndDeletions() throws {
        let history = PasteboardHistoryRepository()
        let snippets = SnippetRepository()
        let manager = withDependencies {
            $0.pasteboardHistoryRepository = history
            $0.snippetRepository = snippets
        } operation: { MenuManager() }
        let menu = manager.clipMenu
        #expect(menu.delegate === manager)

        func open() throws -> (NSView, CopyUpMenuTabControl) {
            menu.update()
            let panel = try #require(menu.item(at: 0)?.view as? CopyUpMenuPanelView)
            let scroll = try #require(panel.subviews.compactMap { $0 as? NSScrollView }.first)
            let document = try #require(scroll.documentView)
            #expect(document.subviews.isEmpty)
            manager.menuWillOpen(menu)
            let tabs = try #require(panel.subviews.compactMap { $0 as? CopyUpMenuTabControl }.first)
            #expect(tabs.selectedTab == .history)
            return (document, tabs)
        }
        let (empty, _) = try open()
        #expect(empty.subviews.first is NSTextField)
        manager.menuDidClose(menu)
        #expect(empty.subviews.isEmpty)

        let pdf = try #require(PasteboardContent(assets: [.init(type: .pdf, data: Data("pdf".utf8))]))
        let text = try #require(PasteboardContent(assets: [.init(type: .string, data: Data(" Hi ".utf8))]))
        let textID = PasteboardHistory.ID(rawValue: text.hash)
        history.save(id: .init(rawValue: "before"), content: pdf, updateAt: 1)
        history.save(id: textID, content: text, updateAt: 2)
        history.save(id: .init(rawValue: "after"), content: pdf, updateAt: 3)

        let (document, tabs) = try open()
        func button(_ action: String) throws -> NSButton {
            let rows = document.subviews.filter { $0 is CopyUpMenuRowView }.sorted { $0.frame.minY < $1.frame.minY }
            let row = try #require(rows.dropFirst(rows.count / 2).first)
            let buttons = row.subviews.compactMap { $0 as? NSButton }
            return try #require(buttons.first { $0.action == NSSelectorFromString(action) })
        }
        let star = try button("favoriteEntry")
        star.performClick(nil)
        #expect(star.contentTintColor == NSColor.systemYellow)
        #expect(try snippets.fetchFolderDetails().first?.snippets.map(\.content) == [" Hi "])

        tabs.onSelect?(.favorites)
        #expect(document.subviews.filter { $0 is CopyUpMenuRowView }.count == 1)
        tabs.onSelect?(.history)
        let savedStar = try button("favoriteEntry")
        #expect(savedStar.contentTintColor == NSColor.systemYellow)
        savedStar.performClick(nil)
        #expect(snippets.menuFavoriteIDs().count == 1)
        try button("deleteEntry").performClick(nil)
        #expect(history.fetchContent(id: textID) == nil)
        #expect(document.subviews.filter { $0 is CopyUpMenuRowView }.count == 2)
        tabs.onSelect?(.favorites)
        try button("deleteEntry").performClick(nil)
        #expect(snippets.menuFavoriteIDs().isEmpty)
        #expect(document.subviews.first is NSTextField)
        manager.menuDidClose(menu)
        #expect(document.subviews.isEmpty)

        let (reopened, _) = try open()
        #expect(reopened.subviews.filter { $0 is CopyUpMenuRowView }.count == 2)
        manager.menuDidClose(menu)
    }

    @Test
    func plainTextModifierKeepsImagesWithoutText() throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let service = PasteService()
        let image = NSImage.create(with: .blue, size: NSSize(width: 4, height: 4))
        let content = try #require(PasteboardContent(image: image))
        #expect(service.copyToPasteboard(with: content, asPlainText: true, to: pasteboard))
        #expect(pasteboard.data(forType: .tiff) == content.imageData)
        #expect(pasteboard.string(forType: .string) == nil)

        let mixed = try #require(PasteboardContent(assets: content.assets + [.init(type: .string, data: Data("caption".utf8))]))
        #expect(service.copyToPasteboard(with: mixed, asPlainText: false, to: pasteboard))
        #expect(pasteboard.data(forType: .tiff) == content.imageData)
        #expect(service.copyToPasteboard(with: mixed, asPlainText: true, to: pasteboard))
        #expect(pasteboard.string(forType: .string) == "caption")
        #expect(pasteboard.data(forType: .tiff) == nil)
    }
}

extension CopyUpMenuRowViewTests {
    @Test(arguments: [CopyUpMenuTab.history, .favorites])
    func numericHintsAreVisibleWithoutHoverOnlyForAssignedRows(tab: CopyUpMenuTab) throws {
        let panel = CopyUpMenuPanelView(callbacks: CopyUpMenuCallbacks(
            selectTab: { _ in }, selectEntry: { _, _ in }, deleteEntry: { _ in }, favoriteEntry: { _ in false },
            clearHistory: {}, editFavorites: {}, showPreferences: {}, quit: {}
        ))
        panel.frame.size = NSSize(width: 360, height: 1200)
        let scroll = try #require(panel.subviews.compactMap { $0 as? NSScrollView }.first)
        let document = try #require(scroll.documentView)
        let image = NSImage.create(with: .blue, size: NSSize(width: 4, height: 1))
        let kinds = (0..<11).map { index -> CopyUpMenuEntry.Kind in
            tab == .history ? .history(.init(rawValue: String(index))) : .favorite(.init(rawValue: UUID()))
        }
        let list = CopyUpMenuList(count: kinds.count, kind: { kinds[$0] }, load: { indices in
            Dictionary(uniqueKeysWithValues: indices.map { index in
                (index, CopyUpMenuEntry(
                    kind: kinds[index], title: "Row \(index)", image: index == 0 ? image : nil,
                    listNumber: index + 1, showsNumber: false, favorite: nil, isFavorited: false
                ))
            })
        })
        for enabled in [true, false] {
            panel.configure(showsClearHistoryButton: false, usesNumericShortcuts: enabled, numericShortcutsStartAtZero: false)
            panel.update(tab: tab, list: list)
            panel.layoutSubtreeIfNeeded()
            let rows = document.subviews.compactMap { $0 as? CopyUpMenuRowView }.sorted { $0.frame.minY < $1.frame.minY }
            #expect(rows.count == kinds.count)
            for (index, row) in rows.enumerated() {
                let fields = row.subviews.compactMap { $0 as? NSTextField }.filter { !$0.isHidden }
                let shortcut = fields.first { $0.stringValue.hasPrefix("⌘") }
                guard enabled && index < 10 else {
                    #expect(shortcut == nil)
                    continue
                }
                let hint = try #require(shortcut)
                #expect(hint.stringValue == "⌘\((index + 1) % 10)")
                #expect(hint.frame.width >= hint.intrinsicContentSize.width)
                #expect(row.bounds.contains(hint.frame))
                if index == 0 {
                    let preview = try #require(row.subviews.compactMap { $0 as? CopyUpAspectFillImageView }.first)
                    #expect(preview.frame == row.bounds)
                } else {
                    let title = try #require(fields.first { $0.stringValue == "Row \(index)" })
                    #expect(title.frame.maxX < hint.frame.minX)
                }
            }
        }
    }
}
