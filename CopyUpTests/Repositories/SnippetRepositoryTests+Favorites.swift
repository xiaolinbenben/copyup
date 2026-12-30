//
//  SnippetRepositoryTests+Favorites.swift
//
//  CopyUp
//  GitHub: https://github.com/xiaolinbenben/copyup
//  HP: https://copyup.beisi.tech
//
//  Created by Shunsuke Furubayashi on 2026/05/26.
//
//  Copyright © 2015-2026 Clipy Project.
//

import AEXML
import AppKit
import Dependencies
import SQLiteData
import Testing
#if APP_STORE
@testable import CopyUpStore
#else
@testable import CopyUp
#endif

// MARK: - Saving favorites
extension SnippetRepositoryTests {
    @Test
    func textFavoritesKeepWhitespaceEvenWhenTitlesMatch() throws {
        let folder = try #require(repository.insertFolder())
        let texts = ["return value", "    return value  ", " \n\treturn value  \r\n    next()\r\n"]
        for text in texts {
            let content = try #require(PasteboardContent(assets: [.init(type: .string, data: Data(text.utf8))]))
            let input = try #require(SnippetInput(history: content))
            #expect(input.title == "return value")
            _ = try #require(try repository.insertSnippet(to: folder.id, input: input))
        }
        let saved = try #require(repository.fetchFolderDetail(id: folder.id))
        #expect(saved.snippets.map(\.content) == texts)
    }

    @Test
    func longTextFavoriteTruncatesOnlyTheTitle() throws {
        let text = "  " + String(repeating: "a", count: 60) + "\n"
        let content = try #require(PasteboardContent(assets: [.init(type: .string, data: Data(text.utf8))]))
        let input = try #require(SnippetInput(history: content))
        #expect(input.title == String(repeating: "a", count: 47) + "...")
        #expect(input.content == text)
    }

    @Test(arguments: ["", "   ", "\t \r\n"])
    func whitespaceOnlyHistoryCannotBeFavorited(_ text: String) throws {
        let content = try #require(PasteboardContent(assets: [.init(type: .string, data: Data(text.utf8))]))
        #expect(SnippetInput(history: content) == nil)
    }

    @Test
    func imageFavoriteSurvivesClearingHistoryAndRemovingSourceFile() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).png")
        let image = NSImage.create(with: .blue, size: NSSize(width: 20, height: 10))
        let tiff = try #require(image.tiffRepresentation)
        let bitmap = try #require(NSBitmapImageRep(data: tiff))
        let data = try #require(bitmap.representation(using: .png, properties: [:]))
        try data.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let source = NSPasteboard.withUniqueName()
        defer { source.releaseGlobally() }
        try #require(source.writeObjects([file as NSURL]))
        let content = try #require(PasteboardContent(pasteboard: source, types: [.fileURL]))
        let history = PasteboardHistoryRepository()
        let id = PasteboardHistory.ID(rawValue: content.hash)
        history.save(id: id, content: content, updateAt: 1)
        let stored = try #require(history.fetchContent(id: id))
        let input = try #require(SnippetInput(history: stored))
        let folder = try #require(repository.insertFolder())
        let favorite = try #require(try repository.insertSnippet(to: folder.id, input: input))
        try FileManager.default.removeItem(at: file)
        history.deleteAll()

        let saved = try #require(repository.fetchSnippet(id: favorite.id))
        #expect(saved.title == file.lastPathComponent)
        #expect(saved.content.isEmpty)
        let savedData = try #require(saved.imageData)
        #expect(savedData == data)
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        #expect(PasteService().copyImageToPasteboard(savedData, to: pasteboard))
        #expect(NSImage(pasteboard: pasteboard) != nil)
        #expect(pasteboard.data(forType: .fileURL) == nil)
        repository.deleteSnippet(saved.id)
        #expect(repository.fetchSnippet(id: saved.id) == nil)
    }

    private func withImageFiles(_ test: ([URL], [Data]) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = ["blue.png", "red.png"].map { directory.appending(path: $0) }
        let data = try [NSColor.blue, .red].map { color in
            let image = NSImage.create(with: color, size: NSSize(width: 6, height: 4))
            let tiff = try #require(image.tiffRepresentation)
            return try #require(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
        }
        for (file, bytes) in zip(files, data) { try bytes.write(to: file) }
        try test(files, data)
    }

    @Test
    func finderSelectionSavesEveryImageAndOnlyStarsCompleteGroups() throws {
        try withImageFiles { files, data in
            let source = NSPasteboard.withUniqueName()
            defer { source.releaseGlobally() }
            try #require(source.writeObjects(files as [NSURL]))
            let copied = try #require(PasteboardContent(pasteboard: source, types: [.fileURL]))
            #expect(copied.imageAssets.compactMap(\.imageFileURL) == files)
            // A shared preview must not replace or add to the two original files.
            let content = try #require(PasteboardContent(assets: copied.assets + [.init(type: .png, data: data[0])]))
            let history = PasteboardHistoryRepository()
            history.save(id: .init(rawValue: content.hash), content: content, updateAt: 1)
            let manager = withDependencies {
                $0.pasteboardHistoryRepository = history
                $0.snippetRepository = repository
            } operation: { MenuManager() }
            let menu = manager.clipMenu
            let panel = try #require(menu.item(at: 0)?.view as? CopyUpMenuPanelView)
            let scroll = try #require(panel.subviews.compactMap { $0 as? NSScrollView }.first)
            @MainActor func star() throws -> NSButton {
                manager.menuDidClose(menu)
                manager.menuWillOpen(menu)
                let row = try #require(scroll.documentView?.subviews.first as? CopyUpMenuRowView)
                return try #require(row.subviews.compactMap { $0 as? NSButton }.first { $0.action == NSSelectorFromString("favoriteEntry") })
            }
            try star().performClick(nil)
            let saved = try #require(try repository.fetchFolderDetails().first?.snippets)
            #expect(saved.map(\.title) == files.map(\.lastPathComponent))
            #expect(saved.compactMap(\.imageData) == data)
            #expect(try star().contentTintColor == NSColor.systemYellow)
            repository.deleteSnippet(try #require(saved.last?.id))
            let partial = try star()
            #expect(partial.contentTintColor != NSColor.systemYellow)
            partial.performClick(nil)
            manager.menuDidClose(menu)
            for file in files { try FileManager.default.removeItem(at: file) }
            history.deleteAll()
            let restored = try #require(try repository.fetchFolderDetails().first?.snippets)
            #expect(restored.first?.id == saved.first?.id)
            #expect(restored.compactMap(\.imageData) == data)
        }
    }

    @Test
    func singleFinderImageUsesOriginalInsteadOfPreview() throws {
        try withImageFiles { files, data in
            let content = try #require(PasteboardContent(assets: [
                .init(type: .fileURL, data: files[0].dataRepresentation),
                .init(type: .png, data: data[1])
            ]))
            let input = try #require(SnippetInput(history: content))
            #expect(input.title == files[0].lastPathComponent)
            #expect(input.imageData == data[0])
        }
    }

    @Test(arguments: [0, 4])
    func identicalImagesInOneBatchUseOneFavoriteSlot(existingCount: Int) throws {
        try withImageFiles { files, data in
            if existingCount > 0 {
                let favorites = (0..<existingCount).map { SnippetInput(title: "Text", content: String($0)) }
                _ = try repository.insertFolders([.init(title: "Favorites", snippets: favorites)])
            }
            try data[0].write(to: files[1])
            let images = files.enumerated().map { index, url in
                PasteboardContent.Asset(type: .fileURL, data: url.dataRepresentation, itemIndex: index)
            }
            try MenuFavorite.images(images).save(to: repository)
            let saved = try repository.fetchFolderDetails().flatMap(\.snippets)
            #expect(saved.count == existingCount + 1)
            #expect(saved.last?.title == files[0].lastPathComponent)
            #expect(saved.compactMap(\.imageData) == [data[0]])
        }
    }

    @Test
    func mixedCopiedImagesAreFavoritedInItemOrderWithoutDuplicatingExistingImages() throws {
        try withImageFiles { _, data in
            let bitmap = try #require(NSBitmapImageRep(data: data[1]))
            let jpeg = try #require(bitmap.representation(using: .jpeg, properties: [:]))
            let content = try #require(PasteboardContent(assets: [
                .init(type: .png, data: data[0], itemIndex: 1),
                .init(type: .jpeg, data: jpeg)
            ]))
            #expect(content.imageData == jpeg)
            #expect(SnippetInput(history: content) == nil)
            let selection = MenuFavorite.images(content.imageAssets)
            try selection.save(to: repository)
            try selection.save(to: repository)
            let saved = try #require(try repository.fetchFolderDetails().first?.snippets)
            #expect(saved.compactMap(\.imageData) == [jpeg, data[0]])
        }
    }

    @Test
    func unreadableImageCancelsEntireGroupWithoutCreatingFolder() throws {
        try withImageFiles { files, _ in
            try Data("invalid".utf8).write(to: files[1])
            let selection = MenuFavorite.images(files.map { .init(type: .fileURL, data: $0.dataRepresentation) })
            #expect(throws: CocoaError.self) { try selection.save(to: repository) }
            #expect(try repository.fetchFolderDetails().isEmpty)
        }
    }

    @Test
    func multipleImagesRespectRemainingFavoriteSlots() throws {
        try withImageFiles { files, data in
            let text = (0..<4).map { SnippetInput(title: "Text", content: String($0)) }
            let before = try repository.insertFolders([.init(title: "Favorites", snippets: text)])
            let images = files.map { PasteboardContent.Asset(type: .fileURL, data: $0.dataRepresentation) }
            let selection = MenuFavorite.images(images)
            #if APP_STORE
            try selection.save(to: repository)
            #expect(repository.menuFavoriteIDs().count == 6)
            #else
            #expect(throws: FavoriteLimitExceeded.self) { try selection.save(to: repository) }
            #expect(try repository.fetchFolderDetails() == before)
            repository.deleteSnippet(try #require(before.first?.snippets.last?.id))
            try MenuFavorite.single(SnippetInput(imageAsset: images[0])).save(to: repository)
            try selection.save(to: repository)
            #expect(repository.menuFavoriteIDs().count == 5)
            #endif
            let folder = try #require(repository.fetchFolderDetail(id: before[0].folder.id))
            #expect(folder.snippets.compactMap(\.imageData) == data)
        }
    }

    #if APP_STORE
    @Test
    func storeAllowsImportsAndNewFavoritesAboveFive() throws {
        let inputs = (0..<7).map { SnippetInput(title: "Favorite \($0)", content: "\($0)") }
        let imported = try repository.insertFolders([.init(title: "Favorites", snippets: inputs)])
        let folder = try #require(imported.first?.folder)
        _ = try repository.insertSnippet(to: folder.id)
        #expect(repository.fetchFolderDetail(id: folder.id)?.snippets.count == 8)
    }
    #else
    @Test
    func freeEditionPreservesExcessFavoritesUntilUserDeletesThem() throws {
        @Dependency(\.defaultDatabase) var database
        let folder = try #require(repository.insertFolder())
        let existing = (0..<6).map {
            Snippet.Draft(folderID: folder.id, title: "Old \($0)", content: "\($0)", index: $0, isEnabled: true)
        }
        try database.write { connection in
            try Snippet.insert { existing }.execute(connection)
        }
        let saved = try #require(repository.fetchFolderDetail(id: folder.id)?.snippets)
        try #require(saved.count == 6)
        #expect(throws: FavoriteLimitExceeded.self) { try repository.insertSnippet(to: folder.id) }
        #expect(repository.fetchFolderDetail(id: folder.id)?.snippets == saved)

        repository.deleteSnippet(saved[0].id)
        #expect(throws: FavoriteLimitExceeded.self) { try repository.insertSnippet(to: folder.id) }
        repository.deleteSnippet(saved[1].id)
        _ = try #require(try repository.insertSnippet(to: folder.id))
        #expect(repository.fetchFolderDetail(id: folder.id)?.snippets.count == 5)
    }

    @Test
    func freeEditionRejectsWholeImportWhenOnlyOneSlotRemains() throws {
        let inputs = (0..<4).map { SnippetInput(title: "Favorite \($0)", content: "\($0)") }
        let saved = try repository.insertFolders([.init(title: "Favorites", snippets: inputs)])
        let xml = """
        <folders>
          <folder><title>First</title><snippets>
            <snippet><title>Fifth</title><content>fifth</content></snippet>
          </snippets></folder>
          <folder enabled="false"><title>Second</title><snippets>
            <snippet enabled="false"><title>Sixth</title><content>sixth</content></snippet>
          </snippets></folder>
        </folders>
        """
        #expect(throws: FavoriteLimitExceeded.self) { try repository.importFavoritesXML(Data(xml.utf8)) }
        #expect(try repository.fetchFolderDetails() == saved)
    }
    #endif

    @Test
    func screenshotFavoriteUsesImageEvenWhenTextIsAvailable() throws {
        let image = NSImage.create(with: .red, size: NSSize(width: 12, height: 8))
        let data = try #require(image.tiffRepresentation)
        let content = try #require(PasteboardContent(assets: [
            .init(type: .string, data: Data("caption".utf8)),
            .init(type: .tiff, data: data)
        ]))
        let input = try #require(SnippetInput(history: content))
        let folders = try repository.insertFolders([.init(title: "Images", snippets: [input])])
        let saved = try #require(folders.first?.snippets.first)
        #expect(saved.imageData == data)
        #expect(saved.content.isEmpty)

        let document = AEXMLDocument()
        input.appendXML(to: document.addChild(name: Constants.Xml.snippetsElement))
        let exported = try AEXMLDocument(xml: document.xml)
        let restored = try SnippetInput(xml: exported.root[Constants.Xml.snippetElement])
        #expect(restored.title == input.title)
        #expect(restored.imageData == data)
        #expect(restored.content.isEmpty)
    }
}
