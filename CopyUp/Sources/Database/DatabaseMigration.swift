//
//  DatabaseMigration.swift
//
//  CopyUp
//  GitHub: https://github.com/xiaolinbenben/copyup
//  HP: https://copyup.beisi.tech
//
//  Created by Shunsuke Furubayashi on 2026/05/22.
//
//  Copyright © 2015-2026 Clipy Project.
//

import AppKit
import RealmSwift
import SQLiteData

struct DatabaseMigration {
    let realmConfiguration: Realm.Configuration

    // GRDB tracks schema migrations in grdb_migrations. Reserve SQLite's user_version
    // for the pending import so the marker survives a crash before or after schema creation.
    private static let pendingImport = 0x43505550 // CPUP

    enum ImportError: LocalizedError {
        case destinationNotEmpty

        var errorDescription: String? {
            String(localized: "The new database already contains data. CopyUp stopped the import to avoid overwriting it.")
        }
    }

    private func legacyRealmExists() throws -> Bool {
        guard let url = realmConfiguration.fileURL else { return true }
        do {
            _ = try url.resourceValues(forKeys: [.isRegularFileKey])
            return true
        } catch CocoaError.fileReadNoSuchFile {
            return false
        }
    }

    func clearLegacyHistory() throws {
        guard try legacyRealmExists() else { return }
        let realm = try Realm(configuration: realmConfiguration)
        try realm.write {
            realm.delete(realm.objects(CPYClip.self))
        }
    }

    func prepareImport(in database: any DatabaseWriter) throws {
        try database.write { connection in
            guard try !connection.tableExists("pasteboardHistories"), try !connection.tableExists("snippetFolders"),
                  try legacyRealmExists() else { return }
            try connection.execute(sql: "PRAGMA user_version = \(Self.pendingImport)")
        }
    }

    func importIfPending(in database: any DatabaseWriter) throws {
        try database.write { connection in
            guard try Int.fetchOne(connection, sql: "PRAGMA user_version") == Self.pendingImport else { return }
            // Never replace data written after an interrupted upgrade.
            guard try PasteboardHistory.all.fetchOne(connection) == nil,
                  try SnippetFolder.all.fetchOne(connection) == nil else { throw ImportError.destinationNotEmpty }
            if let url = realmConfiguration.fileURL {
                _ = try url.resourceValues(forKeys: [.isRegularFileKey])
            }
            let realm = try Realm(configuration: realmConfiguration)
            let histories = migratePasteboardHistories(from: realm)
            let snippets = migrateSnippets(from: realm)
            try PasteboardHistory.insert { histories.0 }.execute(connection)
            try PasteboardHistoryAsset.insert { histories.1 }.execute(connection)
            try SnippetFolder.insert { snippets.0 }.execute(connection)
            try Snippet.insert { snippets.1 }.execute(connection)
            try connection.execute(sql: "PRAGMA user_version = 0")
        }
    }

    private func migratePasteboardHistories(from realm: Realm) -> ([PasteboardHistory], [PasteboardHistoryAsset]) {
        var historiesByID = [PasteboardHistory.ID: PasteboardHistory]()
        var assetsByHistoryID = [PasteboardHistory.ID: [PasteboardHistoryAsset]]()

        realm.objects(CPYClip.self)
            .forEach { clip in
                guard let archive = try? Data(contentsOf: URL(fileURLWithPath: clip.dataPath)),
                      let data = try? NSKeyedUnarchiver.unarchivedObject(ofClass: CPYClipData.self, from: archive),
                      let content = data.toPasteboardContent() else { return }

                // If multiple histories contain the same data, keep only the latest history.
                let id = PasteboardHistory.ID(rawValue: content.hash)
                if historiesByID[id]?.updateAt ?? Int.min < clip.updateTime {
                    historiesByID[id] = PasteboardHistory(
                        id: id,
                        title: clip.title,
                        pasteboardTypes: content.types,
                        updateAt: clip.updateTime
                    )
                }
                if assetsByHistoryID[id] == nil {
                    assetsByHistoryID[id] = content.assets.enumerated().map { index, asset in
                        PasteboardHistoryAsset(
                            id: .init(UUID()),
                            pasteboardHistoryID: id,
                            index: index,
                            pasteboardType: asset.type,
                            data: asset.data,
                            itemIndex: asset.itemIndex
                        )
                    }
                }
            }
        return (
            // Realm recorded only the last update. Insert oldest first for deterministic creation order.
            historiesByID.values.sorted { ($0.updateAt, $0.id.rawValue) < ($1.updateAt, $1.id.rawValue) },
            assetsByHistoryID.values.flatMap { $0 }
        )
    }

    private func migrateSnippets(from realm: Realm) -> ([SnippetFolder], [Snippet]) {
        var folders = [SnippetFolder]()
        var snippets = [Snippet]()

        for folder in realm.objects(CPYFolder.self) {
            let id = SnippetFolder.ID(rawValue: UUID(uuidString: folder.identifier) ?? UUID())
            folders.append(
                SnippetFolder(
                    id: id,
                    title: folder.title,
                    index: folder.index,
                    isEnabled: folder.enable
                )
            )
            for snippet in folder.snippets {
                snippets.append(
                    Snippet(
                        id: Snippet.ID(rawValue: UUID(uuidString: snippet.identifier) ?? UUID()),
                        folderID: id,
                        title: snippet.title,
                        content: snippet.content,
                        index: snippet.index,
                        isEnabled: snippet.enable
                    )
                )
            }
        }

        return (folders, snippets)
    }
}
