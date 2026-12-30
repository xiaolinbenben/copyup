// 
//  SnippetRepository.swift
//
//  CopyUp
//  GitHub: https://github.com/xiaolinbenben/copyup
//  HP: https://copyup.beisi.tech
// 
//  Created by Shunsuke Furubayashi on 2026/05/23.
// 
//  Copyright © 2015-2026 Clipy Project.
//

import Combine
import Dependencies
import Foundation
import SQLiteData

struct SnippetInput {
    var title: String
    var content: String
    var imageData: Data?
    var isEnabled = true

    // The database driver binds text as a C string and would silently truncate at NUL.
    static func validateText(_ text: String) throws {
        guard !text.utf8.contains(0) else {
            throw CocoaError(.fileWriteInapplicableStringEncoding, userInfo: [
                NSLocalizedDescriptionKey: String(localized: "Favorites cannot contain a NUL character. No changes were saved.")
            ])
        }
    }
}

struct SnippetFolderInput {
    var title: String
    var snippets: [SnippetInput]
    var isEnabled = true
}

protocol SnippetRepositoryProtocol {
    func observeFolderDetails() -> AnyPublisher<[SnippetFolderDetail], Never>
    func fetchFolderDetails() throws -> [SnippetFolderDetail]
    func fetchFolderDetail(id: SnippetFolder.ID) -> SnippetFolderDetail?
    func menuFavoriteIDs() -> [Snippet.ID]
    func menuFavorites(ids: [Snippet.ID]) -> [Snippet.ID: Snippet]
    func firstEnabledFolderID() throws -> SnippetFolder.ID?
    func favoriteMatches(_ inputs: [Int: SnippetInput]) -> IndexSet

    func insertFolder() -> SnippetFolder?
    func insertFolders(_ folders: [SnippetFolderInput]) throws -> [SnippetFolderDetail]
    func updateFolderTitle(_ id: SnippetFolder.ID, title: String)
    func updateFolderIsEnabled(_ id: SnippetFolder.ID, isEnabled: Bool)
    func updateFolderIndexes(_ folderIDs: [SnippetFolder.ID])
    func deleteFolder(_ id: SnippetFolder.ID)

    func fetchSnippet(id: Snippet.ID) -> Snippet?
    func insertSnippets(to id: SnippetFolder.ID, inputs: [SnippetInput]) throws -> [Snippet]
    func updateSnippetTitle(_ id: Snippet.ID, title: String)
    func updateSnippetContent(_ id: Snippet.ID, content: String)
    func updateSnippetIsEnabled(_ id: Snippet.ID, isEnabled: Bool)
    func updateSnippetIndexes(_ snippetIDs: [Snippet.ID])
    func moveSnippet(_ id: Snippet.ID, to folderID: SnippetFolder.ID, snippetIDs: [Snippet.ID])
    func deleteSnippet(_ id: Snippet.ID)
}

extension SnippetRepositoryProtocol {
    func insertSnippet(to id: SnippetFolder.ID, input: SnippetInput = SnippetInput(title: "untitled snippet", content: "")) throws -> Snippet? {
        try insertSnippets(to: id, inputs: [input]).first
    }
}

final class SnippetRepository: SnippetRepositoryProtocol {
    @Dependency(\.defaultDatabase)
    private var database

    func observeFolderDetails() -> AnyPublisher<[SnippetFolderDetail], Never> {
        let folders = FetchAll(SnippetFolder.all.order(by: \.index), database: database)
        let snippets = FetchAll(Snippet.all.order(by: \.index), database: database)
        return Publishers.CombineLatest(folders.publisher, snippets.publisher)
            .map { folderRows, snippetRows in
                Self.folderDetails(folders: folderRows, snippets: snippetRows)
            }
            .eraseToAnyPublisher()
    }

    func fetchFolderDetails() throws -> [SnippetFolderDetail] {
        try database.read { database in
            let folders = try SnippetFolder.all.order(by: \.index)
                .fetchAll(database)
            let snippets = try Snippet.all.order(by: \.index)
                .fetchAll(database)
            return Self.folderDetails(folders: folders, snippets: snippets)
        }
    }

    func fetchFolderDetail(id: SnippetFolder.ID) -> SnippetFolderDetail? {
        withErrorReporting {
            try database.read { database in
                guard let folder = try SnippetFolder.find(id).fetchOne(database) else {
                    return nil
                }
                let snippets = try Snippet.where { $0.folderID.eq(id) }.order(by: \.index).fetchAll(database)
                return SnippetFolderDetail(folder: folder, snippets: snippets)
            }
        }
    }

    func menuFavoriteIDs() -> [Snippet.ID] {
        withErrorReporting {
            try database.read { database in
                try SnippetFolder
                    .join(Snippet.all) { $0.id.eq($1.folderID) }
                    .where { $0.isEnabled && $1.isEnabled }
                    .order { ($0.index, $0.id, $1.index, $1.id) }
                    .select { $1.id }
                    .fetchAll(database)
            }
        } ?? []
    }

    func menuFavorites(ids: [Snippet.ID]) -> [Snippet.ID: Snippet] {
        guard !ids.isEmpty else { return [:] }
        return withErrorReporting {
            try database.read { database in
                Dictionary(uniqueKeysWithValues: try Snippet.find(ids).fetchAll(database).map { ($0.id, $0) })
            }
        } ?? [:]
    }

    func firstEnabledFolderID() throws -> SnippetFolder.ID? {
        try database.read { database in
            try SnippetFolder
                .where { $0.isEnabled }
                .order { ($0.index, $0.id) }
                .select { $0.id }
                .limit(1)
                .fetchOne(database)
        }
    }

    func favoriteMatches(_ inputs: [Int: SnippetInput]) -> IndexSet {
        let inputs = inputs.filter { !$0.value.content.utf8.contains(0) }
        guard !inputs.isEmpty else { return [] }
        return withErrorReporting {
            try database.read { database in
                let rows = inputs.map { index, input -> QueryFragment in
                    if let data = input.imageData {
                        return "(\(index), NULL, \(data.count), \(data))"
                    }
                    return "(\(index), \(bind: input.content), NULL, NULL)"
                }
                // Only compare BLOB bytes for equal lengths, and return no stored BLOBs.
                let matches = try #sql(
                    """
                    WITH inputs(position, textValue, byteCount, image) AS (VALUES \(rows.joined(separator: ", ")))
                    SELECT position FROM inputs WHERE EXISTS (
                        SELECT 1 FROM snippets WHERE CASE
                            WHEN inputs.byteCount IS NULL THEN imageData IS NULL AND content = inputs.textValue
                            WHEN length(imageData) = inputs.byteCount THEN imageData = inputs.image
                        END
                    )
                    """,
                    as: Int.self
                ).fetchAll(database)
                return IndexSet(matches)
            }
        } ?? []
    }

    func insertFolder() -> SnippetFolder? {
        withErrorReporting {
            return try database.write { database in
                let lastIndex = try SnippetFolder.order { $0.index.desc() }
                    .select { $0.index }
                    .fetchOne(database) ?? -1
                let folder = SnippetFolder.Draft(
                    title: "untitled folder",
                    index: lastIndex + 1,
                    isEnabled: true
                )
                return try SnippetFolder.insert { folder }.returning(\.self).fetchOne(database)
            }
        }
    }

    func insertFolders(_ folders: [SnippetFolderInput]) throws -> [SnippetFolderDetail] {
        try database.write { database in
            try Self.checkFavoriteLimit(adding: folders.reduce(0) { $0 + $1.snippets.count }, in: database)
            let lastIndex = try SnippetFolder.order { $0.index.desc() }
                .select { $0.index }
                .fetchOne(database) ?? -1
            var details = [SnippetFolderDetail]()
            try folders.enumerated().forEach { index, input in
                try SnippetInput.validateText(input.title)
                let folder = SnippetFolder.Draft(
                    title: input.title,
                    index: lastIndex + index + 1,
                    isEnabled: input.isEnabled
                )
                guard let insertedFolder = try SnippetFolder.insert(values: { folder }).returning(\.self).fetchOne(database) else {
                    return
                }
                let insertedSnippets = try Self.insertSnippets(input.snippets, into: insertedFolder.id, startingAt: 0, in: database)
                details.append(SnippetFolderDetail(folder: insertedFolder, snippets: insertedSnippets))
            }
            return details
        }
    }

    func updateFolderTitle(_ id: SnippetFolder.ID, title: String) {
        withErrorReporting {
            try database.write { database in
                try SnippetFolder.where { $0.id.eq(id) }
                    .update { $0.title = title }
                    .execute(database)
            }
        }
    }

    func updateFolderIsEnabled(_ id: SnippetFolder.ID, isEnabled: Bool) {
        withErrorReporting {
            try database.write { database in
                try SnippetFolder.where { $0.id.eq(id) }
                    .update { $0.isEnabled = isEnabled }
                    .execute(database)
            }
        }
    }

    func updateFolderIndexes(_ folderIDs: [SnippetFolder.ID]) {
        withErrorReporting {
            try database.write { database in
                try folderIDs.enumerated().forEach { index, folderID in
                    try SnippetFolder.where { $0.id.eq(folderID) }
                        .update { $0.index = index }
                        .execute(database)
                }
            }
        }
    }

    func deleteFolder(_ id: SnippetFolder.ID) {
        withErrorReporting {
            try database.write { database in
                try SnippetFolder.delete().where { $0.id.eq(id) }.execute(database)
            }
        }
    }

    func fetchSnippet(id: Snippet.ID) -> Snippet? {
        withErrorReporting {
            try database.read { database in
                try Snippet.find(id).fetchOne(database)
            }
        }
    }

    func insertSnippets(to id: SnippetFolder.ID, inputs: [SnippetInput]) throws -> [Snippet] {
        try database.write { database in
            try Self.checkFavoriteLimit(adding: inputs.count, in: database)
            let lastIndex = try Snippet.where { $0.folderID.eq(id) }
                .order { $0.index.desc() }
                .select { $0.index }
                .fetchOne(database) ?? -1
            return try Self.insertSnippets(inputs, into: id, startingAt: lastIndex + 1, in: database)
        }
    }

    func updateSnippetTitle(_ id: Snippet.ID, title: String) {
        withErrorReporting {
            try database.write { database in
                try Snippet.where { $0.id.eq(id) }
                    .update { $0.title = title }
                    .execute(database)
            }
        }
    }

    func updateSnippetContent(_ id: Snippet.ID, content: String) {
        withErrorReporting {
            try database.write { database in
                try Snippet.where { $0.id.eq(id) }
                    .update { $0.content = content }
                    .execute(database)
            }
        }
    }

    func updateSnippetIsEnabled(_ id: Snippet.ID, isEnabled: Bool) {
        withErrorReporting {
            try database.write { database in
                try Snippet.where { $0.id.eq(id) }
                    .update { $0.isEnabled = isEnabled }
                    .execute(database)
            }
        }
    }

    func updateSnippetIndexes(_ snippetIDs: [Snippet.ID]) {
        withErrorReporting {
            try database.write { database in
                try snippetIDs.enumerated().forEach { index, snippetID in
                    try Snippet.where { $0.id.eq(snippetID) }
                        .update { $0.index = index }
                        .execute(database)
                }
            }
        }
    }

    func moveSnippet(_ id: Snippet.ID, to folderID: SnippetFolder.ID, snippetIDs: [Snippet.ID]) {
        withErrorReporting {
            try database.write { database in
                try Snippet.where { $0.id.eq(id) }
                    .update { $0.folderID = folderID }
                    .execute(database)
                try snippetIDs.enumerated().forEach { index, snippetID in
                    try Snippet.where { $0.id.eq(snippetID) }
                        .update { $0.index = index }
                        .execute(database)
                }
            }
        }
    }

    func deleteSnippet(_ id: Snippet.ID) {
        withErrorReporting {
            try database.write { database in
                try Snippet.delete().where { $0.id.eq(id) }.execute(database)
            }
        }
    }
}

private extension SnippetRepository {
    static func insertSnippets(_ inputs: [SnippetInput], into id: SnippetFolder.ID, startingAt index: Int, in database: Database) throws -> [Snippet] {
        let snippets = try inputs.enumerated().map { offset, input in
            try SnippetInput.validateText(input.title)
            try SnippetInput.validateText(input.content)
            return Snippet.Draft(
                folderID: id, title: input.title, content: input.content,
                index: index + offset, isEnabled: input.isEnabled, imageData: input.imageData
            )
        }
        return try Snippet.insert { snippets }.returning(\.self).fetchAll(database)
    }

    static func checkFavoriteLimit(adding count: Int, in database: Database) throws {
        guard let limit = Edition.favoriteLimit, count > 0 else { return }
        let total = try #sql("SELECT count(*) FROM snippets", as: Int.self).fetchOne(database) ?? 0
        if total + count > limit {
            throw FavoriteLimitExceeded(limit: limit)
        }
    }

    static func folderDetails(folders: [SnippetFolder], snippets: [Snippet]) -> [SnippetFolderDetail] {
        let snippetsByFolderID = Dictionary(grouping: snippets, by: \.folderID)
        return folders.map { folder in
            SnippetFolderDetail(
                folder: folder,
                snippets: snippetsByFolderID[folder.id] ?? []
            )
        }
    }
}

private enum SnippetRepositoryKey: DependencyKey {
    static let liveValue: any SnippetRepositoryProtocol = SnippetRepository()
}

extension DependencyValues {
    var snippetRepository: SnippetRepositoryProtocol {
        get { self[SnippetRepositoryKey.self] }
        set { self[SnippetRepositoryKey.self] = newValue }
    }
}
