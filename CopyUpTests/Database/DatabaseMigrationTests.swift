//
//  DatabaseMigrationTests.swift
//
//  CopyUp
//  GitHub: https://github.com/xiaolinbenben/copyup
//  HP: https://copyup.beisi.tech
//
//  Created by Shunsuke Furubayashi on 2026/06/04.
//
//  Copyright © 2015-2026 Clipy Project.
//

import AppKit
import RealmSwift
import SQLiteData
import Testing
@testable import CopyUp

@MainActor
@Suite(.serialized)
final class DatabaseMigrationTests {
    let database: DatabaseQueue
    let realmConfiguration: Realm.Configuration
    private var migration: DatabaseMigration { DatabaseMigration(realmConfiguration: realmConfiguration) }
    let temporaryDirectoryURL: URL

    init() throws {
        self.temporaryDirectoryURL = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: temporaryDirectoryURL, withIntermediateDirectories: true)
        realmConfiguration = Realm.Configuration(fileURL: temporaryDirectoryURL.appending(path: "legacy.realm"))
        database = try DatabaseQueue(path: temporaryDirectoryURL.appending(path: "sqlite.db").path)
    }

    deinit {
        try? FileManager.default.removeItem(at: temporaryDirectoryURL)
    }

    private func migrate(_ database: DatabaseQueue) throws {
        try migration.prepareImport(in: database)
        var migrator = DatabaseMigrator()
        migrator.registerMigration()
        try migrator.migrate(database)
        try migration.importIfPending(in: database)
    }

    @Test
    func failedImportRollsBackAndRetriesOnceAfterReopening() throws {
        let realm = try Realm(configuration: realmConfiguration)
        let folder = CPYFolder()
        let snippet = CPYSnippet()
        snippet.content = "  saved\n"
        folder.snippets.append(snippet)
        try realm.write { realm.add(folder) }

        try migration.prepareImport(in: database)
        var migrator = DatabaseMigrator()
        migrator.registerMigration()
        try migrator.migrate(database)
        try database.write { connection in
            try connection.execute(sql: """
                CREATE TRIGGER failImport BEFORE INSERT ON snippets
                BEGIN SELECT RAISE(ABORT, 'interrupted'); END
                """)
        }
        #expect(throws: DatabaseError.self) { try migration.importIfPending(in: database) }
        try database.write { connection in
            #expect(try SnippetFolder.all.fetchAll(connection).isEmpty)
            try connection.execute(sql: "DROP TRIGGER failImport")
        }
        try database.close()
        let reopened = try DatabaseQueue(path: temporaryDirectoryURL.appending(path: "sqlite.db").path)
        try migrate(reopened)
        try reopened.write { connection in
            #expect(try Snippet.all.fetchAll(connection).map(\.content) == ["  saved\n"])
            try SnippetFolder.delete().execute(connection)
        }
        try migrate(reopened)
        let folders = try reopened.read { try SnippetFolder.all.fetchAll($0) }
        let snippets = try reopened.read { try Snippet.all.fetchAll($0) }
        #expect(folders.isEmpty)
        #expect(snippets.isEmpty)
    }

    @Test
    func pendingImportDoesNotOverwriteNewSQLiteData() throws {
        let realm = try Realm(configuration: realmConfiguration)
        try realm.write { realm.add(CPYFolder()) }
        try migration.prepareImport(in: database)
        var migrator = DatabaseMigrator()
        migrator.registerMigration()
        try migrator.migrate(database)
        try database.write { connection in
            try connection.execute(sql: """
                INSERT INTO snippetFolders (id, title) VALUES ('00000000-0000-0000-0000-000000000001', 'New')
                """)
        }
        #expect(throws: DatabaseMigration.ImportError.destinationNotEmpty) { try migrate(database) }
        let folders = try database.read { try SnippetFolder.all.fetchAll($0) }
        #expect(folders.map(\.title) == ["New"])
    }

    @Test
    func existingSQLiteDatabaseDoesNotImportOldFavoritesEvenWhenEmpty() throws {
        var migrator = DatabaseMigrator()
        migrator.registerMigrationV1()
        try migrator.migrate(database)
        let realm = try Realm(configuration: realmConfiguration)
        try realm.write { realm.add(CPYFolder()) }
        try migrate(database)
        let folders = try database.read { try SnippetFolder.all.fetchAll($0) }
        #expect(folders.isEmpty)
    }

    @Test
    func freshInstallDoesNotCreateRealm() throws {
        try migrate(database)
        try migration.clearLegacyHistory()
        #expect(!Realm.fileExists(for: realmConfiguration))
    }

    @Test
    func clearingLegacyHistoryPreservesFoldersAndFavorites() throws {
        let realm = try Realm(configuration: realmConfiguration)
        let folder = CPYFolder()
        let snippet = CPYSnippet()
        snippet.content = "favorite"
        folder.snippets.append(snippet)
        try realm.write {
            realm.add(folder)
            for title in ["first", "second"] {
                let clip = CPYClip()
                clip.title = title
                clip.dataHash = title
                clip.dataPath = temporaryDirectoryURL.appending(path: title).path
                realm.add(clip)
            }
        }

        try migration.clearLegacyHistory()
        try migration.clearLegacyHistory()

        #expect(realm.objects(CPYClip.self).isEmpty)
        #expect(realm.objects(CPYFolder.self).count == 1)
        #expect(realm.objects(CPYFolder.self).first?.snippets.first?.content == "favorite")
    }

    @Test
    func clearingUnreadableLegacyHistoryReportsFailureWithoutReplacingFile() throws {
        let url = try #require(realmConfiguration.fileURL)
        let original = Data("unreadable".utf8)
        try original.write(to: url)
        #expect(throws: (any Error).self) { try migration.clearLegacyHistory() }
        #expect(try Data(contentsOf: url) == original)
    }

    @Test
    func unreadableRealmLeavesImportPending() throws {
        let url = try #require(realmConfiguration.fileURL)
        try Data("unreadable".utf8).write(to: url)
        #expect(throws: (any Error).self) { try migrate(database) }
        try FileManager.default.removeItem(at: url)
        #expect(throws: (any Error).self) { try migrate(database) }
        #expect(!Realm.fileExists(for: realmConfiguration))

        let realm = try Realm(configuration: realmConfiguration)
        try realm.write { realm.add(CPYFolder()) }
        try migrate(database)
        let folders = try database.read { try SnippetFolder.all.fetchAll($0) }
        #expect(folders.count == 1)
    }

    @Test
    func importedHistoryIsInsertedOldestFirst() throws {
        let realm = try Realm(configuration: realmConfiguration)
        try realm.write {
            for time in [3, 1, 2] {
                let data = CPYClipData()
                data.types = [.deprecatedString]
                data.stringValue = "Item \(time)"
                let url = temporaryDirectoryURL.appending(path: UUID().uuidString)
                try NSKeyedArchiver.archivedData(withRootObject: data, requiringSecureCoding: false).write(to: url)
                let clip = CPYClip()
                clip.dataPath = url.path()
                clip.dataHash = data.stringValue
                clip.updateTime = time
                realm.add(clip)
            }
        }
        try migrate(database)
        let times = try database.read { connection in
            try PasteboardHistory.select { $0.updateAt }.order { $0.rowid.desc() }.fetchAll(connection)
        }
        #expect(times == [3, 2, 1])
    }

    @Test
    func migrateHistoriesKeepsLatestHistoryForSameData() throws {
        let realm = try Realm(configuration: realmConfiguration)

        let data = CPYClipData()
        data.types = [.deprecatedString, .deprecatedFilenames, .deprecatedURL, .deprecatedRTF, .deprecatedPDF, .deprecatedTIFF]
        data.fileNames = ["/tmp/file.txt", "/tmp/file2.txt"]
        data.URLs = ["https://copyup.beisi.tech", "https://copyup.beisi.tech/help"]
        data.stringValue = "String"
        data.RTFData = Data("rtf".utf8)
        data.PDF = Data("pdf".utf8)
        data.image = NSImage.create(with: .red, size: NSSize(width: 10, height: 10))

        let firstURL = temporaryDirectoryURL.appending(path: UUID().uuidString)
        let secondURL = temporaryDirectoryURL.appending(path: UUID().uuidString)
        // The legacy app wrote archives without requiring secure coding.
        let archive = try NSKeyedArchiver.archivedData(withRootObject: data, requiringSecureCoding: false)
        try archive.write(to: firstURL)
        try archive.write(to: secondURL)

        let firstClip = CPYClip()
        firstClip.dataPath = firstURL.path()
        firstClip.title = "String"
        firstClip.dataHash = "first"
        firstClip.updateTime = 1

        let secondClip = CPYClip()
        secondClip.dataPath = secondURL.path()
        secondClip.title = "String"
        secondClip.dataHash = "second"
        secondClip.updateTime = 2

        try realm.write {
            realm.add(firstClip)
            realm.add(secondClip)
        }

        try migrate(database)
        try migrate(database)

        try database.read { database in
            let histories = try PasteboardHistory.all.fetchAll(database)
            let assets = try PasteboardHistoryAsset.all
                .order(by: \.index)
                .fetchAll(database)

            let content = try #require(data.toPasteboardContent())
            let id = PasteboardHistory.ID(rawValue: content.hash)
            #expect(histories.count == 1)
            #expect(histories.first?.id == id)
            #expect(histories.first?.title == "String")
            #expect(histories.first?.pasteboardTypes == [.string, .deprecatedFilenames, .URL, .URL, .rtf, .pdf, .tiff])
            #expect(histories.first?.updateAt == 2)

            #expect(assets.count == 7)
            #expect(assets.map(\.pasteboardHistoryID).allSatisfy { $0 == id })
            #expect(assets.map(\.pasteboardType) == [.string, .deprecatedFilenames, .URL, .URL, .rtf, .pdf, .tiff])
            #expect(assets.map(\.itemIndex) == [0, 0, 0, 1, 0, 0, 0])
        }
    }

    @Test
    func migrateSnippetsPreservesFolderAndSnippetData() throws {
        let realm = try Realm(configuration: realmConfiguration)

        let folderID = UUID()
        let snippetID = UUID()

        let folder = CPYFolder()
        folder.identifier = folderID.uuidString
        folder.title = "Folder"
        folder.index = 2
        folder.enable = false

        let snippet = CPYSnippet()
        snippet.identifier = snippetID.uuidString
        snippet.title = "Snippet"
        snippet.content = "Content"
        snippet.index = 1
        snippet.enable = false
        folder.snippets.append(snippet)

        try realm.write {
            realm.add(folder)
        }

        try migrate(database)

        try database.read { database in
            let folders = try SnippetFolder.all.fetchAll(database)
            let snippets = try Snippet.all.fetchAll(database)
            #expect(
                folders == [
                    SnippetFolder(
                        id: SnippetFolder.ID(rawValue: folderID),
                        title: "Folder",
                        index: 2,
                        isEnabled: false
                    )
                ]
            )
            #expect(
                snippets == [
                    Snippet(
                        id: Snippet.ID(rawValue: snippetID),
                        folderID: SnippetFolder.ID(rawValue: folderID),
                        title: "Snippet",
                        content: "Content",
                        index: 1,
                        isEnabled: false
                    )
                ]
            )
        }
    }
}
