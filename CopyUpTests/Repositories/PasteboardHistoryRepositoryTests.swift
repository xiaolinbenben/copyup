//
//  PasteboardHistoryRepositoryTests.swift
//
//  CopyUp
//  GitHub: https://github.com/xiaolinbenben/copyup
//  HP: https://copyup.beisi.tech
//
//  Created by Shunsuke Furubayashi on 2026/05/28.
//
//  Copyright © 2015-2026 Clipy Project.
//

import AppKit
import DependenciesTestSupport
import SQLiteData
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
struct PasteboardHistoryRepositoryTests {
    let repository: PasteboardHistoryRepository

    init() {
        self.repository = PasteboardHistoryRepository()
    }

    @Test
    func saveAndFetchHistory() throws {
        #expect(repository.menuHistoryIDs(byLastUsed: true).isEmpty)

        let content = try #require(PasteboardContent("Hello"))
        let id = PasteboardHistory.ID(rawValue: content.hash)
        let history = PasteboardHistory(id: id, title: "Hello", updateAt: 1)

        repository.save(id: id, content: content, updateAt: 1)

        #expect(!repository.menuHistoryIDs(byLastUsed: true).isEmpty)
        #expect(repository.fetchHistory(id: id) == history)
        #expect(repository.fetchContent(id: id) == content)
    }

    @Test
    func longHistoryTruncatesOnlyTheTitleAtACharacterBoundary() throws {
        let title = String(repeating: "a", count: 9_999) + "👩‍💻"
        let content = try #require(PasteboardContent(title + "more"))
        let id = PasteboardHistory.ID(rawValue: content.hash)
        repository.save(id: id, content: content, updateAt: 1)
        #expect(repository.fetchHistory(id: id)?.title == title)
        #expect(repository.fetchContent(id: id) == content)
    }

    @Test
    func fetchContentReturnsNilForMissingHistory() {
        #expect(repository.fetchContent(id: PasteboardHistory.ID(rawValue: "missing")) == nil)
    }

    @Test
    func fetchContentPreservesAssetOrderAndItemBoundaries() throws {
        let content = try #require(
            PasteboardContent(
                assets: [
                    PasteboardContent.Asset(type: .fileURL, data: Data("file1".utf8)),
                    PasteboardContent.Asset(type: .string, data: Data("Hello".utf8), itemIndex: 1),
                    PasteboardContent.Asset(type: .fileURL, data: Data("file2".utf8), itemIndex: 1)
                ]
            )
        )
        let id = PasteboardHistory.ID(rawValue: content.hash)

        repository.save(id: id, content: content, updateAt: 1)

        #expect(repository.fetchContent(id: id) == content)
    }

    @Test
    func menuHistoryIDsUseNewestCopiesAndBreakTiesByInsertionOrder() throws {
        @Dependency(\.defaultDatabase) var database
        let rows = (0..<12).map {
            PasteboardHistory(id: .init(rawValue: "item-\($0)"), title: "Item \($0)", updateAt: $0 % 3)
        }
        try database.write { connection in
            try PasteboardHistory.insert { rows }.execute(connection)
        }

        #if APP_STORE
        let order = [11, 8, 5, 2, 10, 7, 4, 1, 9, 6, 3, 0]
        #else
        let order = [11, 8, 5, 2, 10, 7, 4, 1, 9, 6]
        #endif
        let expected = order.map { rows[$0].id }
        #expect(repository.menuHistoryIDs(byLastUsed: true) == expected)
        #expect(repository.menuHistoryIDs(byLastUsed: false) == order.sorted(by: >).map { rows[$0].id })
    }

    @Test
    func reusingOrCopyingAgainDoesNotChangeCreationOrder() throws {
        let firstContent = try #require(PasteboardContent("A"))
        let secondContent = try #require(PasteboardContent("B"))
        let first = PasteboardHistory.ID(rawValue: firstContent.hash)
        let second = PasteboardHistory.ID(rawValue: secondContent.hash)
        repository.save(id: first, content: firstContent, updateAt: 42)
        repository.save(id: second, content: secondContent, updateAt: 42)
        repository.markUsed(id: first, at: 42)
        #expect(repository.menuHistoryIDs(byLastUsed: true) == [first, second])
        #expect(repository.menuHistoryIDs(byLastUsed: false) == [second, first])
        repository.save(id: second, content: secondContent, updateAt: 42)
        #expect(repository.menuHistoryIDs(byLastUsed: true) == [second, first])
        repository.save(id: first, content: firstContent, updateAt: 42)
        #expect(repository.menuHistoryIDs(byLastUsed: true) == [first, second])
        #expect(repository.menuHistoryIDs(byLastUsed: false) == [second, first])
    }

    @Test
    func bothSortOrdersUseTheSameRetainedHistory() throws {
        let items = try (0...10).map { index in try #require(PasteboardContent("Item \(index)")) }
        let ids = items.map { PasteboardHistory.ID(rawValue: $0.hash) }
        for index in 0..<10 {
            repository.save(id: ids[index], content: items[index], updateAt: 42)
        }
        repository.markUsed(id: ids[0], at: 42)
        repository.save(id: ids[10], content: items[10], updateAt: 42)
        let created = repository.menuHistoryIDs(byLastUsed: false)
        let recent = repository.menuHistoryIDs(byLastUsed: true)
        #expect(Set(created) == Set(recent))
        #expect(created.last == ids[0])
        #expect(recent.prefix(2) == [ids[10], ids[0]])
        #if APP_STORE
        #expect(created == Array(ids.reversed()))
        #else
        #expect(created.count == 10)
        #expect(!created.contains(ids[1]))
        #endif
    }

    @Test
    func menuHistoriesFetchOnlyRequestedRowsAndOrderedPreviewAssets() throws {
        let preview: [PasteboardContent.Asset] = [
            .init(type: .fileURL, data: Data("file:///first.txt".utf8)),
            .init(type: .string, data: Data("Hello".utf8), itemIndex: 1),
            .init(type: .fileURL, data: Data("file:///second.txt".utf8), itemIndex: 1)
        ]
        var assets = preview
        assets.insert(.init(type: .rtf, data: Data("rich text".utf8)), at: 1)
        let mixed = try #require(PasteboardContent(assets: assets))
        let image = try #require(PasteboardContent(image: NSImage.create(with: .blue, size: NSSize(width: 4, height: 4))))
        let document = try #require(PasteboardContent(assets: [.init(type: .pdf, data: Data("PDF".utf8))]))
        let other = try #require(PasteboardContent("Not requested"))
        for content in [mixed, image, document, other] {
            repository.save(id: .init(rawValue: content.hash), content: content, updateAt: 1)
        }

        let textID = PasteboardHistory.ID(rawValue: mixed.hash)
        let imageID = PasteboardHistory.ID(rawValue: image.hash)
        let documentID = PasteboardHistory.ID(rawValue: document.hash)
        let rows = repository.menuHistories(ids: [imageID, documentID, textID, textID, .init(rawValue: "missing")])
        #expect(Set(rows.keys) == Set([textID, imageID, documentID]))
        #expect(rows[textID]?.title == "Hello")
        #expect(rows[textID]?.assets == preview)
        #expect(rows[imageID]?.assets == image.assets)
        #expect(rows[documentID]?.assets.isEmpty == true)
        #expect(repository.menuHistories(ids: []).isEmpty)
        #expect(repository.fetchContent(id: textID) == mixed)
    }

    @Test
    func saveExistingHistoryUpdatesStoredHistory() throws {
        let content = try #require(PasteboardContent("Same"))
        let id = PasteboardHistory.ID(rawValue: content.hash)

        repository.save(id: id, content: content, updateAt: 1)
        repository.save(id: id, content: content, updateAt: 2)

        #expect(
            repository.fetchHistory(id: id) == PasteboardHistory(
                id: id,
                title: "Same",
                updateAt: 2
            )
        )
        #expect(repository.menuHistoryIDs(byLastUsed: true) == [id])
    }

    @Test
    func deleteHistory() throws {
        let content = try #require(PasteboardContent("Hello"))
        let id = PasteboardHistory.ID(rawValue: content.hash)

        repository.save(id: id, content: content, updateAt: 1)
        #expect(repository.fetchHistory(id: id) != nil)

        repository.deleteHistory(id: id)
        #expect(repository.fetchHistory(id: id) == nil)
    }

    @Test
    func deleteAll() throws {
        let content = try #require(PasteboardContent("First"))
        let content2 = try #require(PasteboardContent("Second"))
        let id = PasteboardHistory.ID(rawValue: content.hash)
        let id2 = PasteboardHistory.ID(rawValue: content2.hash)

        repository.save(id: id, content: content, updateAt: 1)
        repository.save(id: id2, content: content2, updateAt: 2)
        #expect(!repository.menuHistoryIDs(byLastUsed: true).isEmpty)

        repository.deleteAll()

        #expect(repository.menuHistoryIDs(byLastUsed: true).isEmpty)
    }

    @Test
    func appliesEditionLimitWhenSavingHistory() throws {
        @Dependency(\.defaultDatabase) var database
        for index in 0..<12 {
            let content = try #require(PasteboardContent("Item \(index)"))
            repository.save(id: .init(rawValue: content.hash), content: content, updateAt: index / 2)
        }

        let histories = try database.read { database in
            try PasteboardHistory.all.order { $0.updateAt.desc() }.fetchAll(database)
        }
        #if APP_STORE
        #expect(histories.count == 12)
        #else
        #expect(histories.count == 10)
        #expect(Set(histories.map(\.title)) == Set((2..<12).map { "Item \($0)" }))
        #endif
    }

    @Test
    func appliesEditionLimitToPreexistingHistoryOnStartup() throws {
        @Dependency(\.defaultDatabase) var database
        let existing = (0..<12).map { PasteboardHistory(id: .init(rawValue: "\($0)"), title: "Item \($0)", updateAt: $0) }
        try database.write { connection in
            try PasteboardHistory.insert { existing.reversed() }.execute(connection)
        }
        repository.enforceHistoryLimit()

        let histories = try database.read { database in
            try PasteboardHistory.all.order { $0.updateAt.desc() }.fetchAll(database)
        }
        #if APP_STORE
        #expect(histories == Array(existing.reversed()))
        #else
        #expect(histories == Array(existing.suffix(10).reversed()))
        #endif
    }
}

private extension PasteboardContent {
    init?(_ string: String) {
        guard let data = string.data(using: .utf8) else {
            return nil
        }
        guard let content = PasteboardContent(assets: [PasteboardContent.Asset(type: .string, data: data)]) else {
            return nil
        }
        self = content
    }
}

private extension PasteboardHistory {
    init(id: PasteboardHistory.ID, title: String, updateAt: Int) {
        self.init(
            id: id,
            title: title,
            pasteboardTypes: [.string],
            updateAt: updateAt
        )
    }
}
