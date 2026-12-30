//
//  SnippetRepositoryTests.swift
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
import Combine
import Dependencies
import DependenciesTestSupport
import KeyHolder
import Testing
#if APP_STORE
@testable import CopyUpStore
#else
@testable import CopyUp
#endif

@MainActor
@Suite(
    .dependencies {
        try $0.bootstrapDatabase()
    }
)
struct SnippetRepositoryTests {
    let repository: SnippetRepository

    init() {
        self.repository = SnippetRepository()
    }

    @Test(.timeLimit(.minutes(1)))
    func observeFolderDetails() async throws {
        var folderDetails = [[SnippetFolderDetail]]()
        let cancellable = repository.observeFolderDetails().sink { value in
            folderDetails.append(value)
        }
        defer { _ = cancellable }

        try await waitUntil { folderDetails.count >= 1 }

        let folder = try #require(repository.insertFolder())
        try await waitUntil { folderDetails.count >= 2 }

        let snippet = try #require(try repository.insertSnippet(to: folder.id))
        try await waitUntil { folderDetails.count >= 3 }

        let snippet2 = try #require(try repository.insertSnippet(to: folder.id))
        try await waitUntil { folderDetails.count >= 4 }

        let folder2 = try #require(repository.insertFolder())
        try await waitUntil { folderDetails.count >= 5 }

        #expect(
            folderDetails == [
                [],
                [SnippetFolderDetail(folder: folder, snippets: [])],
                [SnippetFolderDetail(folder: folder, snippets: [snippet])],
                [SnippetFolderDetail(folder: folder, snippets: [snippet, snippet2])],
                [SnippetFolderDetail(folder: folder, snippets: [snippet, snippet2]), SnippetFolderDetail(folder: folder2, snippets: [])]
            ]
        )
    }

    @Test
    func insertFoldersAndSnippetsMaintainsOrderedFolderDetails() throws {
        #expect(try repository.fetchFolderDetails().isEmpty)

        let folder = try #require(repository.insertFolder())
        #expect(folder.title == "untitled folder")
        #expect(folder.index == 0)
        #expect(folder.isEnabled)

        #expect(try repository.fetchFolderDetails() == [SnippetFolderDetail(folder: folder, snippets: [])])
        #expect(repository.fetchFolderDetail(id: folder.id) == SnippetFolderDetail(folder: folder, snippets: []))

        let snippet = try #require(try repository.insertSnippet(to: folder.id))
        #expect(snippet.folderID == folder.id)
        #expect(snippet.title == "untitled snippet")
        #expect(snippet.content == "")
        #expect(snippet.index == 0)
        #expect(snippet.isEnabled)

        #expect(try repository.fetchFolderDetails() == [SnippetFolderDetail(folder: folder, snippets: [snippet])])
        #expect(repository.fetchFolderDetail(id: folder.id) == SnippetFolderDetail(folder: folder, snippets: [snippet]))
        #expect(repository.fetchSnippet(id: snippet.id) == snippet)

        let snippet2 = try #require(try repository.insertSnippet(to: folder.id))
        #expect(snippet2.folderID == folder.id)
        #expect(snippet2.title == "untitled snippet")
        #expect(snippet2.content == "")
        #expect(snippet2.index == 1)
        #expect(snippet2.isEnabled)

        #expect(try repository.fetchFolderDetails() == [SnippetFolderDetail(folder: folder, snippets: [snippet, snippet2])])
        #expect(repository.fetchFolderDetail(id: folder.id) == SnippetFolderDetail(folder: folder, snippets: [snippet, snippet2]))
        #expect(repository.fetchSnippet(id: snippet2.id) == snippet2)

        let folder2 = try #require(repository.insertFolder())
        #expect(folder2.title == "untitled folder")
        #expect(folder2.index == 1)
        #expect(folder2.isEnabled)

        #expect(
            try repository.fetchFolderDetails() == [
                SnippetFolderDetail(folder: folder, snippets: [snippet, snippet2]),
                SnippetFolderDetail(folder: folder2, snippets: [])
            ]
        )
        #expect(repository.fetchFolderDetail(id: folder2.id) == SnippetFolderDetail(folder: folder2, snippets: []))
    }

    @Test
    func insertFolders() throws {
        let inserted = try repository.insertFolders([
            .init(title: "Empty", snippets: []),
            .init(
                title: "Filled",
                snippets: [
                    SnippetInput(title: "First", content: "one"),
                    SnippetInput(title: "Second", content: "two")
                ]
            )
        ])
        #expect(inserted.count == 2)
        #expect(inserted.map(\.folder.title) == ["Empty", "Filled"])
        #expect(inserted.map(\.folder.index) == [0, 1])
        #expect(inserted[0].snippets.isEmpty)
        #expect(inserted[1].snippets.map(\.title) == ["First", "Second"])
        #expect(inserted[1].snippets.map(\.content) == ["one", "two"])
        #expect(inserted[1].snippets.map(\.index) == [0, 1])
    }

    @Test
    func menuQueriesReturnOrderedEnabledIDsAndRequestedRows() throws {
        #expect(repository.menuFavoriteIDs().isEmpty)
        #expect(repository.menuFavorites(ids: []).isEmpty)
        let disabledFolder = try #require(repository.insertFolder())
        repository.updateFolderIsEnabled(disabledFolder.id, isEnabled: false)
        _ = try repository.insertSnippet(to: disabledFolder.id)
        #expect(try repository.firstEnabledFolderID() == nil)

        let firstFolder = try #require(repository.insertFolder())
        let first = try #require(try repository.insertSnippet(to: firstFolder.id))
        let second = try #require(try repository.insertSnippet(to: firstFolder.id))
        let secondFolder = try #require(repository.insertFolder())
        let third = try #require(try repository.insertSnippet(to: secondFolder.id))

        #expect(repository.menuFavoriteIDs() == [first.id, second.id, third.id])
        #expect(repository.menuFavorites(ids: [third.id, first.id, third.id]) == [first.id: first, third.id: third])
        #expect(try repository.firstEnabledFolderID() == firstFolder.id)
        repository.updateFolderIndexes([secondFolder.id, firstFolder.id, disabledFolder.id])
        repository.updateSnippetIndexes([second.id, first.id])
        #expect(repository.menuFavoriteIDs() == [third.id, second.id, first.id])
        #expect(try repository.firstEnabledFolderID() == secondFolder.id)
        repository.updateSnippetIsEnabled(second.id, isEnabled: false)
        #expect(repository.menuFavoriteIDs() == [third.id, first.id])
    }

    @Test
    func favoriteMatchesReturnsExactInputPositionsIncludingDisabledFavorites() throws {
        let folder = try #require(repository.insertFolder())
        let text = SnippetInput(title: "Code", content: "    'a' \n")
        let image = SnippetInput(title: "Image", content: "", imageData: Data([0, 1, 2]))
        let saved = try #require(try repository.insertSnippet(to: folder.id, input: text))
        repository.updateSnippetIsEnabled(saved.id, isEnabled: false)
        let disabled = try #require(repository.insertFolder())
        _ = try repository.insertSnippet(to: disabled.id, input: image)
        repository.updateFolderIsEnabled(disabled.id, isEnabled: false)

        #expect(repository.favoriteMatches([:]).isEmpty)
        let matches = repository.favoriteMatches([
            0: .init(title: "Code", content: "'a'"),
            1: text, 2: image,
            3: .init(title: "Image", content: "", imageData: Data([0, 1, 3])),
            4: .init(title: "Empty", content: ""),
            9: .init(title: "Other title", content: text.content),
            501: image
        ])
        #expect(matches == IndexSet([1, 2, 9, 501]))
    }

    @Test
    func exportUsesCurrentFavoritesAndPreservesWhitespace() throws {
        let folder = try #require(repository.insertFolder())
        let removed = try #require(try repository.insertSnippet(to: folder.id))
        let text = "\n  let x = a < b && b > 0\r\n\treturn x  \r\n"
        let image = NSImage.create(with: .blue, size: NSSize(width: 4, height: 4))
        let data = try #require(image.tiffRepresentation)
        let snippet = try #require(try repository.insertSnippet(to: folder.id, input: .init(title: "Code", content: text)))
        _ = try repository.insertSnippet(to: folder.id, input: .init(title: "Image", content: "", imageData: data))
        repository.deleteSnippet(removed.id)
        repository.updateSnippetTitle(snippet.id, title: "Edited")

        var options = AEXMLOptions()
        options.parserSettings.shouldTrimWhitespace = false
        let document = try AEXMLDocument(xml: repository.exportFavoritesXML(), options: options)
        let elements = document.root[Constants.Xml.folderElement][Constants.Xml.snippetsElement].children
        let exported = try elements.map(SnippetInput.init(xml:))
        #expect(exported.map(\.title) == ["Edited", "Image"])
        #expect(exported.first?.content == text)
        #expect(exported.last?.imageData == data)
    }

    @Test
    func xmlRoundTripPreservesEnabledStatesControlCharactersAndImages() throws {
        let image = NSImage.create(with: .blue, size: NSSize(width: 4, height: 4))
        let bytes = try #require(image.tiffRepresentation)
        let text = "\u{1B}[31m红色\u{1B}[0m\r\n\t\u{B}\u{C} "
        let original = try repository.insertFolders([
            .init(title: "Hidden\u{1F}", snippets: [.init(title: "Terminal\u{1B}", content: text)], isEnabled: false),
            .init(title: "Shown", snippets: [
                .init(title: "Image", content: "", imageData: bytes, isEnabled: false),
                .init(title: "Code", content: "  <&>\r\n")
            ])
        ])
        let backup = try repository.exportFavoritesXML()
        for detail in original { repository.deleteFolder(detail.folder.id) }

        let restored = try repository.importFavoritesXML(backup)
        try #require(restored.map(\.snippets.count) == [1, 2])
        #expect(try repository.fetchFolderDetails() == restored)
        #expect(restored.map(\.folder.title) == ["Hidden\u{1F}", "Shown"])
        #expect(restored.map(\.folder.isEnabled) == [false, true])
        #expect(restored[0].snippets[0].title == "Terminal\u{1B}")
        #expect(restored[0].snippets[0].content == text)
        #expect(restored[0].snippets[0].isEnabled)
        #expect(restored[1].snippets.map(\.isEnabled) == [false, true])
        #expect(restored[1].snippets[0].imageData == bytes)
        #expect(restored[1].snippets[1].content == "  <&>\r\n")
        #expect(repository.menuFavoriteIDs() == [restored[1].snippets[1].id])
    }

    @Test
    func oldXMLWithoutEnabledAttributesImportsAsEnabled() throws {
        let xml = """
        <folders><folder><title>Old</title><snippets>
          <snippet><title>Empty</title><content /></snippet>
        </snippets></folder></folders>
        """
        let restored = try repository.importFavoritesXML(Data(xml.utf8))
        let favorite = try #require(restored.first?.snippets.first)
        #expect(favorite.content.isEmpty)
        #expect(repository.menuFavoriteIDs() == [favorite.id])
    }

    @Test(arguments: [
        #"<snippet enabled="wrong"><title>T</title><content>C</content></snippet>"#,
        #"<snippet><title encoding="base64">/w==</title><content>C</content></snippet>"#,
        #"<snippet><title>T</title><content encoding="base64">???</content></snippet>"#,
        #"<snippet><title>T</title><content encoding="base64">YQBi</content></snippet>"#,
        #"<snippet><title>T</title><content encoding="unknown">C</content></snippet>"#,
        "<snippet><title>T</title></snippet>",
        "<snippet><title>T</title><image>YWJj</image></snippet>",
        "<snippet><title>T</title><content>C</content><image>YWJj</image></snippet>"
    ])
    func corruptXMLDoesNotPartiallyImport(_ invalidSnippet: String) throws {
        let xml = """
        <folders>
          <folder><title>First</title><snippets><snippet><title>T</title><content>C</content></snippet></snippets></folder>
          <folder><title>Second</title><snippets>\(invalidSnippet)</snippets></folder>
        </folders>
        """
        #expect(throws: CocoaError.self) { try repository.importFavoritesXML(Data(xml.utf8)) }
        #expect(try repository.fetchFolderDetails().isEmpty)
    }

    @Test
    func embeddedNULCannotMatchOrOverwriteAShorterFavorite() throws {
        let folder = try #require(repository.insertFolder())
        let original = try #require(try repository.insertSnippet(to: folder.id, input: .init(title: "A", content: "a")))
        let input = SnippetInput(title: "A", content: "a\0b")
        #expect(repository.favoriteMatches([0: input]).isEmpty)
        #expect(throws: CocoaError.self) { try repository.insertSnippet(to: folder.id, input: input) }
        #expect(repository.fetchFolderDetail(id: folder.id)?.snippets == [original])
    }

    @Test(.timeLimit(.minutes(1)))
    func openEditorTracksMenuChangesWithoutResettingTextSelection() async throws {
        let editor = withDependencies {
            $0.snippetRepository = repository
        } operation: {
            CPYSnippetsEditorWindowController(window: nil)
        }
        let outline = NSOutlineView()
        let column = NSTableColumn(identifier: .init("title"))
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        let body = CPYPlaceHolderTextView()
        let controls: [String: NSView] = [
            "outlineView": outline, "textView": body, "folderSettingView": NSView(),
            "folderTitleTextField": NSTextField(), "folderShortcutRecordView": RecordView(frame: .zero)
        ]
        defer { withExtendedLifetime(controls) {} }
        for (key, control) in controls { editor.setValue(control, forKey: key) }
        outline.dataSource = editor
        outline.delegate = editor
        editor.observeFolders()
        #expect(outline.numberOfRows == 0)
        let inserted = try repository.insertFolders([.init(title: "Favorites", snippets: [.init(title: "First", content: "one")])])
        let folder = try #require(inserted.first?.folder)
        let first = try #require(inserted.first?.snippets.first)
        try await waitUntil { outline.numberOfRows == 2 }
        let second = try #require(try repository.insertSnippet(to: folder.id, input: .init(title: "Code", content: "hello")))
        try await waitUntil { outline.numberOfRows == 3 }
        let selected = try #require(outline.item(atRow: 2) as? NSObject)
        outline.selectRowIndexes(IndexSet(integer: 2), byExtendingSelection: false)
        try #require(body.string == "hello")
        body.setSelectedRange(NSRange(location: 2, length: 1))

        let image = NSImage.create(with: .blue, size: NSSize(width: 4, height: 4))
        let data = try #require(image.tiffRepresentation)
        _ = try repository.insertSnippet(to: folder.id, input: .init(title: "Image", content: "", imageData: data))
        try await waitUntil { outline.numberOfRows == 4 }
        #expect(editor.outlineView(outline, objectValueFor: column, byItem: outline.item(atRow: 3)) as? String == "Image")
        repository.deleteSnippet(first.id)
        try await waitUntil { outline.numberOfRows == 3 }
        #expect(outline.item(atRow: outline.selectedRow) as? NSObject === selected)
        #expect(body.selectedRange() == NSRange(location: 2, length: 1))
        repository.deleteSnippet(second.id)
        try await waitUntil { outline.numberOfRows == 2 }
        #expect(body.isHidden)
        #expect(body.string.isEmpty)
    }
}

// MARK: - Editing folders and snippets
extension SnippetRepositoryTests {
    @Test
    func updateFolder() throws {
        let folder = try #require(repository.insertFolder())

        repository.updateFolderTitle(folder.id, title: "Updated")
        #expect(repository.fetchFolderDetail(id: folder.id)?.folder.title == "Updated")

        repository.updateFolderIsEnabled(folder.id, isEnabled: false)
        #expect(repository.fetchFolderDetail(id: folder.id)?.folder.isEnabled == false)

        let folder2 = try #require(repository.insertFolder())
        repository.updateFolderIndexes([folder2.id, folder.id])
        #expect(repository.fetchFolderDetail(id: folder2.id)?.folder.index == 0)
        #expect(repository.fetchFolderDetail(id: folder.id)?.folder.index == 1)
        #expect(try repository.fetchFolderDetails().map(\.folder.id) == [folder2.id, folder.id])
    }

    @Test
    func deleteFolder() throws {
        let folder = try #require(repository.insertFolder())
        let snippet = try #require(try repository.insertSnippet(to: folder.id))

        repository.deleteFolder(folder.id)
        #expect(try repository.fetchFolderDetails().isEmpty)
        #expect(repository.fetchSnippet(id: snippet.id) == nil)
    }

    @Test
    func updateSnippet() throws {
        let folder = try #require(repository.insertFolder())
        let snippet = try #require(try repository.insertSnippet(to: folder.id))

        repository.updateSnippetTitle(snippet.id, title: "Updated")
        #expect(repository.fetchSnippet(id: snippet.id)?.title == "Updated")

        repository.updateSnippetContent(snippet.id, content: "Updated Content")
        #expect(repository.fetchSnippet(id: snippet.id)?.content == "Updated Content")

        repository.updateSnippetIsEnabled(snippet.id, isEnabled: false)
        #expect(repository.fetchSnippet(id: snippet.id)?.isEnabled == false)

        let snippet2 = try #require(try repository.insertSnippet(to: folder.id))
        repository.updateSnippetIndexes([snippet2.id, snippet.id])
        #expect(repository.fetchSnippet(id: snippet2.id)?.index == 0)
        #expect(repository.fetchSnippet(id: snippet.id)?.index == 1)
        #expect(repository.fetchFolderDetail(id: folder.id)?.snippets.map(\.id) == [snippet2.id, snippet.id])
    }

    @Test
    func moveSnippet() throws {
        let folder = try #require(repository.insertFolder())
        let snippet = try #require(try repository.insertSnippet(to: folder.id))
        let snippet2 = try #require(try repository.insertSnippet(to: folder.id))

        let folder2 = try #require(repository.insertFolder())
        let snippet3 = try #require(try repository.insertSnippet(to: folder2.id))
        let snippet4 = try #require(try repository.insertSnippet(to: folder2.id))
        let snippet5 = try #require(try repository.insertSnippet(to: folder2.id))

        repository.moveSnippet(snippet4.id, to: folder.id, snippetIDs: [snippet.id, snippet4.id, snippet2.id])
        #expect(repository.fetchFolderDetail(id: folder.id)?.snippets.map(\.id) == [snippet.id, snippet4.id, snippet2.id])
        #expect(repository.fetchFolderDetail(id: folder.id)?.snippets.map(\.index) == [0, 1, 2])
        #expect(repository.fetchFolderDetail(id: folder2.id)?.snippets.map(\.id) == [snippet3.id, snippet5.id])
        #expect(repository.fetchFolderDetail(id: folder2.id)?.snippets.map(\.index) == [0, 2])
    }

    @Test
    func deleteSnippet() throws {
        let folder = try #require(repository.insertFolder())
        let snippet = try #require(try repository.insertSnippet(to: folder.id))

        repository.deleteSnippet(snippet.id)
        #expect(repository.fetchFolderDetail(id: folder.id) == SnippetFolderDetail(folder: folder, snippets: []))
        #expect(repository.fetchSnippet(id: snippet.id) == nil)
    }
}

private func waitUntil(condition: @escaping @MainActor () async -> Bool) async throws {
    try await confirmation { confirmation in
        while true {
            if await condition() {
                confirmation()
                return
            } else {
                try await Task.sleep(for: .seconds(0.01))
            }
        }
    }
}
