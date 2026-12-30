//
//  PasteboardHistoryRepository.swift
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
import Dependencies
import SQLiteData

protocol PasteboardHistoryRepositoryProtocol {
    func menuHistoryIDs(byLastUsed: Bool) -> [PasteboardHistory.ID]
    func menuHistories(ids: [PasteboardHistory.ID]) -> [PasteboardHistory.ID: (title: String, assets: [PasteboardContent.Asset])]
    func fetchHistory(id: PasteboardHistory.ID) -> PasteboardHistory?
    func fetchContent(id: PasteboardHistory.ID) -> PasteboardContent?

    func save(id: PasteboardHistory.ID, content: PasteboardContent, updateAt: Int)
    func markUsed(id: PasteboardHistory.ID, at time: Int)
    func deleteHistory(id: PasteboardHistory.ID)
    func deleteAll()
    func enforceHistoryLimit()
}

final class PasteboardHistoryRepository: PasteboardHistoryRepositoryProtocol {
    @Dependency(\.defaultDatabase)
    private var database

    func menuHistoryIDs(byLastUsed: Bool) -> [PasteboardHistory.ID] {
        withErrorReporting {
            try database.read { database in
                let recent = PasteboardHistory.select { $0.id }
                    .order { ($0.updateAt.desc(), $0.rowid.desc()) }
                if byLastUsed {
                    return try recent.limit(Edition.historyLimit ?? -1).fetchAll(database)
                }
                // Upserts preserve rowid. Reorder only the records retained by this edition.
                let created = PasteboardHistory.select { $0.id }.order { $0.rowid.desc() }
                if let limit = Edition.historyLimit {
                    return try created.where { $0.id.in(recent.limit(limit)) }.fetchAll(database)
                }
                return try created.fetchAll(database)
            }
        } ?? []
    }

    func menuHistories(ids: [PasteboardHistory.ID]) -> [PasteboardHistory.ID: (title: String, assets: [PasteboardContent.Asset])] {
        guard !ids.isEmpty else { return [:] }
        return withErrorReporting {
            try database.read { database in
                let titles = try PasteboardHistory.find(ids)
                    .select { MenuHistoryTitle.Columns(id: $0.id, title: $0.title) }
                    .fetchAll(database)
                var entries = Dictionary(uniqueKeysWithValues: titles.map {
                    ($0.id, (title: $0.title, assets: [PasteboardContent.Asset]()))
                })
                let types: [NSPasteboard.PasteboardType] = [.string, .deprecatedString, .png, .tiff, .deprecatedTIFF, .jpeg, .fileURL]
                let assets = try PasteboardHistoryAsset
                    .where { $0.pasteboardHistoryID.in(ids) && $0.pasteboardType.in(types) }
                    .order { ($0.pasteboardHistoryID, $0.index, $0.rowid) }
                    .fetchCursor(database)
                while let asset = try assets.next() {
                    entries[asset.pasteboardHistoryID]?.assets.append(
                        .init(type: asset.pasteboardType, data: asset.data, itemIndex: asset.itemIndex)
                    )
                }
                return entries
            }
        } ?? [:]
    }

    func fetchHistory(id: PasteboardHistory.ID) -> PasteboardHistory? {
        withErrorReporting {
            try database.read { database in
                try PasteboardHistory.find(id).fetchOne(database)
            }
        }
    }

    func fetchContent(id: PasteboardHistory.ID) -> PasteboardContent? {
        withErrorReporting {
            try database.read { database in
                let assets = try PasteboardHistoryAsset
                    .where { $0.pasteboardHistoryID.eq(id) }
                    .order { ($0.index, $0.rowid) }
                    .fetchAll(database)
                return PasteboardContent(
                    assets: assets.map {
                        PasteboardContent.Asset(type: $0.pasteboardType, data: $0.data, itemIndex: $0.itemIndex)
                    }
                )
            }
        }
    }

    func save(id: PasteboardHistory.ID, content: PasteboardContent, updateAt: Int) {
        withErrorReporting {
            try database.write { database in
                let history = PasteboardHistory(
                    id: id,
                    title: String(content.stringValue.prefix(10_000)),
                    pasteboardTypes: content.types,
                    updateAt: try Self.nextUseTime(updateAt, in: database)
                )
                let exists = try PasteboardHistory
                    .find(id)
                    .fetchOne(database) != nil
                try PasteboardHistory
                    .upsert { history }
                    .execute(database)
                // When a history already exists, its ID is derived from the content hash,
                // so the assets are guaranteed to be identical and do not need to be inserted again.
                if !exists {
                    let assets = content.assets.enumerated().map { index, asset in
                        PasteboardHistoryAsset.Draft(
                            pasteboardHistoryID: id,
                            index: index,
                            pasteboardType: asset.type,
                            data: asset.data,
                            itemIndex: asset.itemIndex
                        )
                    }
                    try PasteboardHistoryAsset.insert { assets }.execute(database)
                }
                if let limit = Edition.historyLimit {
                    try Self.pruneHistories(in: database, keeping: limit)
                }
            }
        }
    }

    func markUsed(id: PasteboardHistory.ID, at time: Int) {
        withErrorReporting {
            try database.write { database in
                let next = try Self.nextUseTime(time, in: database)
                try PasteboardHistory.find(id)
                    .update { $0.updateAt = next }
                    .execute(database)
            }
        }
    }

    func deleteHistory(id: PasteboardHistory.ID) {
        withErrorReporting {
            try database.write { database in
                try PasteboardHistory
                    .delete()
                    .where { $0.id.eq(id) }
                    .execute(database)
            }
        }
    }

    func deleteAll() {
        withErrorReporting {
            try database.write { database in
                try PasteboardHistory.delete().execute(database)
            }
        }
    }

    func enforceHistoryLimit() {
        guard let limit = Edition.historyLimit else { return }
        withErrorReporting {
            try database.write { database in
                try Self.pruneHistories(in: database, keeping: limit)
            }
        }
    }
}

@Selection
private struct MenuHistoryTitle {
    let id: PasteboardHistory.ID
    let title: String
}

private extension PasteboardHistoryRepository {
    // updateAt is the history's ordering key. Multiple uses in a single second
    // must sort in write order, including when the selected item has an older rowid.
    static func nextUseTime(_ time: Int, in database: Database) throws -> Int {
        let latest = try PasteboardHistory.select { $0.updateAt }.order { $0.updateAt.desc() }
            .limit(1).fetchOne(database)
        return latest.map { max(time, $0 + 1) } ?? time
    }

    static func pruneHistories(in database: Database, keeping limit: Int) throws {
        // Copies can share a timestamp. Prefer the most recently inserted rows on ties.
        try database.execute(sql: """
            DELETE FROM pasteboardHistories WHERE rowid IN (
                SELECT rowid FROM pasteboardHistories
                ORDER BY updateAt DESC, rowid DESC LIMIT -1 OFFSET ?
            )
            """, arguments: [limit])
    }
}

private enum PasteboardHistoryRepositoryKey: DependencyKey {
    static let liveValue: any PasteboardHistoryRepositoryProtocol = PasteboardHistoryRepository()
}

extension DependencyValues {
    var pasteboardHistoryRepository: PasteboardHistoryRepositoryProtocol {
        get { self[PasteboardHistoryRepositoryKey.self] }
        set { self[PasteboardHistoryRepositoryKey.self] = newValue }
    }
}
