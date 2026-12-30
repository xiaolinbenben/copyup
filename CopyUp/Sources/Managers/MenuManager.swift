//
//  MenuManager.swift
//
//  CopyUp
//  GitHub: https://github.com/xiaolinbenben/copyup
//  HP: https://copyup.beisi.tech
//
//  Created by Econa77 on 2016/03/08.
//
//  Copyright © 2015-2018 Clipy Project.
//

import Cocoa
import Dependencies

final class MenuManager: NSObject {

    // MARK: - Properties
    // Menus
    private lazy var menuPanelView = CopyUpMenuPanelView(callbacks: menuCallbacks())
    private(set) lazy var clipMenu: NSMenu = {
        let menu = NSMenu(title: Constants.Application.name)
        let item = NSMenuItem()
        item.view = menuPanelView
        menu.addItem(item)
        menu.delegate = self
        return menu
    }()
    // StatusMenu
    private(set) lazy var statusBarItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    // Icon Cache
    private let snippetIcon = NSImage(resource: .iconText)
    // Other
    private let shortenSymbol = "..."

    @Dependency(\.pasteboardHistoryRepository)
    private var pasteboardHistoryRepository
    @Dependency(\.snippetRepository)
    private var snippetRepository
    private var selectedTab: CopyUpMenuTab = .history

    // MARK: - Initialize
    override init() {
        super.init()
        snippetIcon.isTemplate = true
        snippetIcon.size = NSSize(width: 12, height: 13)
    }

    func setup() {
        let image = NSImage(resource: .statusbarMenuBlack)
        image.isTemplate = true
        statusBarItem.button?.image = image
        statusBarItem.button?.toolTip = "\(Constants.Application.name) \(Bundle.main.appVersion ?? "")"
        statusBarItem.menu = clipMenu
    }

}

// MARK: - Popup Menu
extension MenuManager {
    func popUpMenu(_ type: MenuType) {
        switch type {
        case .history:
            selectedTab = .history
        case .snippet:
            selectedTab = .favorites
        }
        clipMenu.popUp(positioning: nil, at: popupLocation(for: CopyUpMenuPanelView.preferredSize), in: nil)
    }

    func popUpSnippetFolder(_ folderDetail: SnippetFolderDetail) {
        let folderMenu = NSMenu(title: folderDetail.folder.title)
        // Folder title
        let labelItem = NSMenuItem(title: folderDetail.folder.title, action: nil)
        labelItem.isEnabled = false
        folderMenu.addItem(labelItem)
        // Snippets
        var index = firstIndexOfMenuItems()
        folderDetail.snippets
            .filter { $0.isEnabled }
            .forEach { snippet in
                let subMenuItem = makeSnippetMenuItem(snippet, listNumber: index)
                folderMenu.addItem(subMenuItem)
                index += 1
            }
        folderMenu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
}

// MARK: - Menus
private extension MenuManager {
    func popupLocation(for panelSize: NSSize) -> NSPoint {
        let mouseLocation = NSEvent.mouseLocation
        guard let visibleFrame = NSScreen.screens
            .first(where: { $0.frame.contains(mouseLocation) })?
            .visibleFrame ?? NSScreen.main?.visibleFrame else {
            return mouseLocation
        }

        let padding: CGFloat = 12
        let spaceAbove = visibleFrame.maxY - mouseLocation.y
        let spaceBelow = mouseLocation.y - visibleFrame.minY
        let popupX = min(max(mouseLocation.x, visibleFrame.minX + padding), visibleFrame.maxX - panelSize.width - padding)
        let popupY: CGFloat
        if spaceAbove >= spaceBelow {
            popupY = min(mouseLocation.y + panelSize.height, visibleFrame.maxY - padding)
        } else {
            popupY = max(mouseLocation.y, visibleFrame.minY + panelSize.height + padding)
        }
        return NSPoint(x: popupX, y: popupY)
    }

    func refreshMenuPanel() {
        let list: CopyUpMenuList
        switch selectedTab {
        case .history:
            let byLastUsed = AppEnvironment.current.defaults.bool(forKey: Constants.UserDefaults.reorderClipsAfterPasting)
            let ids = pasteboardHistoryRepository.menuHistoryIDs(byLastUsed: byLastUsed)
            list = CopyUpMenuList(
                count: ids.count,
                kind: { .history(ids[$0]) },
                load: { [weak self] indices in
                    self?.historyEntries(ids: ids, indices: indices) ?? [:]
                }
            )
        case .favorites:
            let ids = snippetRepository.menuFavoriteIDs()
            list = CopyUpMenuList(
                count: ids.count,
                kind: { .favorite(ids[$0]) },
                load: { [weak self] indices in
                    self?.favoriteEntries(ids: ids, indices: indices) ?? [:]
                }
            )
        }
        menuPanelView.update(tab: selectedTab, list: list)
    }

    func menuCallbacks() -> CopyUpMenuCallbacks {
        CopyUpMenuCallbacks(
            selectTab: { [weak self] tab in
                self?.selectedTab = tab
                self?.refreshMenuPanel()
            },
            selectEntry: { [weak self] kind, modifiers in
                self?.selectEntry(kind, modifiers: modifiers)
            },
            deleteEntry: { [weak self] kind in
                self?.deleteEntry(kind)
            },
            favoriteEntry: { [weak self] input in
                self?.favoriteEntry(input) ?? false
            },
            clearHistory: { [weak self] in
                self?.clipMenu.cancelTracking()
                (NSApp.delegate as? AppDelegate)?.clearAllHistory()
            },
            editFavorites: { [weak self] in
                self?.clipMenu.cancelTracking()
                (NSApp.delegate as? AppDelegate)?.showSnippetEditorWindow()
            },
            showPreferences: { [weak self] in
                self?.clipMenu.cancelTracking()
                (NSApp.delegate as? AppDelegate)?.showPreferenceWindow()
            },
            quit: { [weak self] in
                self?.clipMenu.cancelTracking()
                (NSApp.delegate as? AppDelegate)?.terminate()
            }
        )
    }

    func historyEntries(ids: [PasteboardHistory.ID], indices: [Int]) -> [Int: CopyUpMenuEntry] {
        let showsNumber = AppEnvironment.current.defaults.bool(forKey: Constants.UserDefaults.menuItemsAreMarkedWithNumbers)
        let showsColorPreview = AppEnvironment.current.defaults.bool(forKey: Constants.UserDefaults.showColorPreviewInTheMenu)
        let firstIndex = firstIndexOfMenuItems()
        let histories = pasteboardHistoryRepository.menuHistories(ids: indices.map { ids[$0] })
        var entries = [Int: CopyUpMenuEntry]()
        var singles = [Int: SnippetInput]()
        for index in indices {
            let id = ids[index]
            guard let history = histories[id] else { continue }
            let content = PasteboardContent(assets: history.assets)
            let images = content?.imageAssets ?? []
            let image: NSImage?
            let favorite: MenuFavorite?
            var isFavorited = false
            if images.count > 1 {
                image = content?.imageData.flatMap { NSImage(data: $0) }
                favorite = .images(images)
                isFavorited = images.allSatisfy { asset in
                    guard let input = try? SnippetInput(imageAsset: asset) else { return false }
                    return snippetRepository.favoriteMatches([0: input]).contains(0)
                }
            } else {
                let input = content.flatMap(SnippetInput.init(history:))
                image = input?.imageData.flatMap { NSImage(data: $0) }
                singles[index] = input?.imageData == nil || image != nil ? input : nil
                favorite = singles[index].map(MenuFavorite.single)
            }
            entries[index] = CopyUpMenuEntry(
                kind: .history(id),
                title: image == nil ? title(for: history.title, content: content) : "",
                image: image,
                colorPreview: showsColorPreview && image == nil ? content?.colorCodeImage : nil,
                listNumber: firstIndex + index,
                showsNumber: showsNumber,
                favorite: favorite,
                isFavorited: isFavorited
            )
        }
        for index in snippetRepository.favoriteMatches(singles) {
            entries[index]?.isFavorited = true
        }
        return entries
    }

    func favoriteEntries(ids: [Snippet.ID], indices: [Int]) -> [Int: CopyUpMenuEntry] {
        let showsNumber = AppEnvironment.current.defaults.bool(forKey: Constants.UserDefaults.menuItemsAreMarkedWithNumbers)
        let firstIndex = firstIndexOfMenuItems()
        let snippets = snippetRepository.menuFavorites(ids: indices.map { ids[$0] })
        var entries = [Int: CopyUpMenuEntry]()
        for index in indices {
            guard let snippet = snippets[ids[index]] else { continue }
            entries[index] = CopyUpMenuEntry(
                kind: .favorite(snippet.id),
                title: trimTitle(snippet.title),
                image: snippet.imageData.flatMap { NSImage(data: $0) },
                listNumber: firstIndex + index,
                showsNumber: showsNumber,
                favorite: nil,
                isFavorited: true
            )
        }
        return entries
    }

    func selectEntry(_ kind: CopyUpMenuEntry.Kind, modifiers: NSEvent.ModifierFlags) {
        clipMenu.cancelTracking()
        switch kind {
        case .history(let id):
            guard let content = pasteboardHistoryRepository.fetchContent(id: id) else {
                NSSound.beep()
                return
            }
            AppEnvironment.current.pasteService.paste(id: id, content: content, modifiers: modifiers)
        case .favorite(let id):
            guard let snippet = snippetRepository.fetchSnippet(id: id) else {
                NSSound.beep()
                return
            }
            AppEnvironment.current.pasteService.paste(snippet)
        }
    }

    func deleteEntry(_ kind: CopyUpMenuEntry.Kind) {
        switch kind {
        case .history(let id):
            pasteboardHistoryRepository.deleteHistory(id: id)
        case .favorite(let id):
            snippetRepository.deleteSnippet(id)
        }
        refreshMenuPanel()
    }

    func favoriteEntry(_ favorite: MenuFavorite) -> Bool {
        do {
            try favorite.save(to: snippetRepository)
        } catch {
            clipMenu.cancelTracking()
            NSApp.activate(ignoringOtherApps: true)
            NSAlert(error: error).runModal()
            return false
        }
        // A multi-image selection may overlap other visible history entries.
        refreshMenuPanel()
        return true
    }

    func title(for historyTitle: String, content: PasteboardContent?) -> String {
        let title = historyTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { return trimTitle(title) }
        if let content,
           let fileName = content.assets
            .first(where: { $0.type == .fileURL })
            .flatMap({ URL(dataRepresentation: $0.data, relativeTo: nil)?.lastPathComponent }),
           !fileName.isEmpty {
            return trimTitle(fileName)
        }
        return "File"
    }

    func menuItemTitle(_ title: String, listNumber: NSInteger, isMarkWithNumber: Bool) -> String {
        return (isMarkWithNumber) ? "\(listNumber). \(title)" : title
    }

    func makeSnippetMenuItem(_ snippet: Snippet, listNumber: Int) -> NSMenuItem {
        let isMarkWithNumber = AppEnvironment.current.defaults.bool(forKey: Constants.UserDefaults.menuItemsAreMarkedWithNumbers)
        let isShowIcon = AppEnvironment.current.defaults.bool(forKey: Constants.UserDefaults.showIconInTheMenu)

        let title = trimTitle(snippet.title)
        let titleWithMark = menuItemTitle(title, listNumber: listNumber, isMarkWithNumber: isMarkWithNumber)

        let menuItem = NSMenuItem(title: titleWithMark, action: #selector(AppDelegate.selectSnippetMenuItem(_:)), keyEquivalent: "")
        menuItem.representedObject = snippet.id
        menuItem.toolTip = snippet.content
        menuItem.image = (isShowIcon) ? snippetIcon : nil

        return menuItem
    }

    func trimTitle(_ title: String?) -> String {
        if title == nil { return "" }
        let theString = title!.trimmingCharacters(in: .whitespacesAndNewlines) as NSString

        let aRange = NSRange(location: 0, length: 0)
        var lineStart = 0, lineEnd = 0, contentsEnd = 0
        theString.getLineStart(&lineStart, end: &lineEnd, contentsEnd: &contentsEnd, for: aRange)

        var titleString = (lineEnd == theString.length) ? theString as String : theString.substring(to: contentsEnd)

        var maxMenuItemTitleLength = AppEnvironment.current.defaults.integer(forKey: Constants.UserDefaults.maxMenuItemTitleLength)
        if maxMenuItemTitleLength < shortenSymbol.count {
            maxMenuItemTitleLength = shortenSymbol.count
        }

        if titleString.utf16.count > maxMenuItemTitleLength {
            titleString = (titleString as NSString).substring(to: maxMenuItemTitleLength - shortenSymbol.count) + shortenSymbol
        }

        return titleString as String
    }
}

// MARK: - Settings
private extension MenuManager {
    func firstIndexOfMenuItems() -> NSInteger {
        return AppEnvironment.current.defaults.bool(forKey: Constants.UserDefaults.menuItemsTitleStartWithZero) ? 0 : 1
    }
}

extension MenuManager: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menuPanelView.setFrameSize(CopyUpMenuPanelView.preferredSize)
    }

    func menuWillOpen(_ menu: NSMenu) {
        let defaults = AppEnvironment.current.defaults
        menuPanelView.configure(
            showsClearHistoryButton: defaults.bool(forKey: Constants.UserDefaults.addClearHistoryMenuItem),
            usesNumericShortcuts: defaults.bool(forKey: Constants.UserDefaults.addNumericKeyEquivalents),
            numericShortcutsStartAtZero: defaults.bool(forKey: Constants.UserDefaults.menuItemsTitleStartWithZero)
        )
        refreshMenuPanel()
    }

    func menuDidClose(_ menu: NSMenu) {
        menuPanelView.clear()
        selectedTab = .history
    }
}

enum MenuFavorite {
    case single(SnippetInput)
    case images([PasteboardContent.Asset])

    func save(to repository: any SnippetRepositoryProtocol) throws {
        var inputs = [SnippetInput]()
        switch self {
        case .single(let input):
            inputs = [input]
        case .images(let images):
            var seen = Set<Data>()
            for asset in images {
                let input = try SnippetInput(imageAsset: asset)
                guard let data = input.imageData, seen.insert(data).inserted else { continue }
                if repository.favoriteMatches([0: input]).isEmpty { inputs.append(input) }
            }
        }
        guard !inputs.isEmpty else { return }
        if let folderID = try repository.firstEnabledFolderID() {
            _ = try repository.insertSnippets(to: folderID, inputs: inputs)
        } else {
            _ = try repository.insertFolders([.init(title: String(localized: "Snippet"), snippets: inputs)])
        }
    }
}

extension SnippetInput {
    init(imageAsset asset: PasteboardContent.Asset) throws {
        let url = asset.imageFileURL
        let data = asset.isImageData ? asset.data : url.flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) }
        guard let data, NSImage(data: data) != nil else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [
                NSLocalizedDescriptionKey: String(localized: "One or more images could not be read. No favorites were added.")
            ])
        }
        self.init(title: url?.lastPathComponent ?? String(localized: "Image"), content: "", imageData: data)
    }

    init?(history: PasteboardContent) {
        let images = history.imageAssets
        guard images.count < 2 else { return nil }
        if let data = history.imageData {
            self.init(title: images.first?.imageFileURL?.lastPathComponent ?? String(localized: "Image"), content: "", imageData: data)
        } else {
            let text = history.stringValue
            let titleSource = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !titleSource.isEmpty, images.isEmpty else { return nil }
            self.init(title: Self.favoriteTitle(from: titleSource), content: text)
        }
    }

    private static func favoriteTitle(from content: String) -> String {
        let title = content
            .split(whereSeparator: \.isNewline)
            .first
            .map(String.init)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !title.isEmpty else { return String(localized: "Snippet") }
        if title.utf16.count <= 50 { return title }
        return (title as NSString).substring(to: 47) + "..."
    }
}
