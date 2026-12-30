//
//  SQLiteDataMigratorTests.swift
//
//  CopyUp
//  GitHub: https://github.com/xiaolinbenben/copyup
//  HP: https://copyup.beisi.tech
//
//  Created by Shunsuke Furubayashi on 2026/05/26.
//
//  Copyright © 2015-2026 Clipy Project.
//

import Foundation
import SQLiteData
import Testing
@testable import CopyUp

@MainActor
@Suite
struct SQLiteDataMigratorTests {
    @Test
    func migrationV1() throws {
        let database = try DatabaseQueue()
        var migrator = DatabaseMigrator()
        migrator.registerMigrationV1()
        try migrator.migrate(database)

        try database.read { database in
            let tables = try tableNames(database)
            #expect(
                tables == [
                    "grdb_migrations",
                    "pasteboardHistories",
                    "pasteboardHistoryAssets",
                    "pasteboardHistoryThumbnailAssets",
                    "snippetFolders",
                    "snippets"
                ]
            )
        }

        try expectV1Indexes(database)
        try expectV1Tables(database)
    }

    @Test
    func addingImageDataPreservesTextFavorites() throws {
        let database = try DatabaseQueue()
        var original = DatabaseMigrator()
        original.registerMigrationV1()
        original.registerMigrationV2()
        try original.migrate(database)
        try database.write { connection in
            try connection.execute(sql: """
                INSERT INTO snippetFolders (id) VALUES ('00000000-0000-0000-0000-000000000001');
                INSERT INTO snippets (id, folderID, content)
                VALUES ('00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000001', 'saved text');
                """)
        }
        var migrator = DatabaseMigrator()
        migrator.registerMigration()
        try migrator.migrate(database)
        try database.read { connection in
            let favorite = try #require(try Snippet.all.fetchOne(connection))
            #expect(favorite.content == "saved text")
            #expect(favorite.imageData == nil)
        }
    }

    @Test
    func itemIndicesAreBackfilledOnceByHistoryAndTypeInAssetOrder() throws {
        let database = try DatabaseQueue()
        var original = DatabaseMigrator()
        original.registerMigrationV1()
        original.registerMigrationV2()
        try original.migrate(database)
        try database.write { connection in
            try connection.execute(sql: """
                INSERT INTO pasteboardHistories (id) VALUES ('a'), ('b');
                INSERT INTO pasteboardHistoryAssets (id, pasteboardHistoryID, "index", pasteboardType, data)
                VALUES ('third', 'a', 3, 'public.file-url', X'01'),
                       ('first', 'a', 0, 'public.file-url', X'02'),
                       ('second', 'a', 0, 'public.file-url', X'03'),
                       ('caption', 'a', 1, 'public.utf8-plain-text', X'04'),
                       ('other', 'b', 0, 'public.file-url', X'05');
                CREATE TRIGGER preventFirstItemRewrite BEFORE UPDATE ON pasteboardHistoryAssets
                WHEN OLD.id IN ('first', 'caption', 'other')
                BEGIN SELECT RAISE(ABORT, 'unnecessary asset rewrite'); END;
                """)
        }

        var migrator = DatabaseMigrator()
        migrator.registerMigration()
        try migrator.migrate(database)
        try database.write { connection in
            try connection.execute(sql: """
                INSERT INTO pasteboardHistoryAssets (id, pasteboardHistoryID, "index", pasteboardType, data, itemIndex)
                VALUES ('new', 'a', 4, 'public.png', X'06', 2)
                """)
        }
        try migrator.migrate(database)
        try database.read { connection in
            let indices = try PasteboardHistoryAsset.select { $0.itemIndex }.order { $0.rowid }.fetchAll(connection)
            #expect(indices == [2, 0, 1, 0, 0, 2])
        }
    }

    @Test
    func removingDerivedDataPreservesHistoryAndFavorites() throws {
        let database = try DatabaseQueue()
        var migrator = DatabaseMigrator()
        migrator.registerMigration()
        try migrator.migrate(database, upTo: "Store pasteboard item boundaries")
        try database.write { database in
            try database.execute(sql: """
                INSERT INTO pasteboardHistories (id, title, deviceID) VALUES ('a', 'saved text', 'old-device');
                INSERT INTO pasteboardHistoryAssets (pasteboardHistoryID, pasteboardType, data)
                VALUES ('a', 'public.png', X'0102');
                INSERT INTO pasteboardHistoryThumbnailAssets (pasteboardHistoryID, kind, data)
                VALUES ('a', 'image', X'03');
                INSERT INTO snippetFolders (id) VALUES ('00000000-0000-0000-0000-000000000001');
                INSERT INTO snippets (folderID, content, imageData)
                VALUES ('00000000-0000-0000-0000-000000000001', 'favorite', X'0405');
                """)
        }

        try migrator.migrate(database)
        try database.read { database in
            #expect(try tableNames(database) == [
                "grdb_migrations", "pasteboardHistories", "pasteboardHistoryAssets", "snippetFolders", "snippets"
            ])
            #expect(try triggers(database).isEmpty)
            #expect(try !columnNames(of: "pasteboardHistories", database: database).contains("deviceID"))
            #expect(try PasteboardHistory.all.fetchOne(database)?.title == "saved text")
            #expect(try PasteboardHistoryAsset.all.fetchOne(database)?.data == Data([1, 2]))
            let favorite = try #require(try Snippet.all.fetchOne(database))
            #expect(favorite.content == "favorite")
            #expect(favorite.imageData == Data([4, 5]))
        }
    }

    @Test
    func migrationV2() throws {
        let database = try DatabaseQueue()
        var migrator = DatabaseMigrator()
        migrator.registerMigrationV1()
        migrator.registerMigrationV2()
        try migrator.migrate(database)

        try database.read { database in
            let tables = try tableNames(database)
            #expect(
                tables == [
                    "grdb_migrations",
                    "pasteboardHistories",
                    "pasteboardHistoryAssets",
                    "pasteboardHistorySearches",
                    "pasteboardHistorySearches_config",
                    "pasteboardHistorySearches_content",
                    "pasteboardHistorySearches_data",
                    "pasteboardHistorySearches_docsize",
                    "pasteboardHistorySearches_idx",
                    "pasteboardHistoryThumbnailAssets",
                    "snippetFolders",
                    "snippetSearches",
                    "snippetSearches_config",
                    "snippetSearches_content",
                    "snippetSearches_data",
                    "snippetSearches_docsize",
                    "snippetSearches_idx",
                    "snippets"
                ]
            )
        }

        try expectV1Indexes(database)
        try expectV1Tables(database)
        try expectV2Triggers(database)
        try expectV2Tables(database)
    }
}

private extension SQLiteDataMigratorTests {
    func expectV1Indexes(_ database: DatabaseQueue) throws {
        try database.read { database in
            let indexes = try indexes(database)
            #expect(
                indexes == [
                    "index_pasteboardHistories_on_updateAt",
                    "index_pasteboardHistoryAssets_on_pasteboardHistoryID_index",
                    "index_snippetFolders_on_index",
                    "index_snippets_on_folderID",
                    "index_snippets_on_folderID_index",
                    "index_snippets_on_index"
                ]
            )
        }
    }

    func expectV1Tables(_ database: DatabaseQueue) throws {
        try database.read { database in
            let columnNames = try columnNames(of: "pasteboardHistories", database: database)
            #expect(
                columnNames == [
                    "deviceID",
                    "id",
                    "pasteboardTypes",
                    "title",
                    "updateAt"
                ]
            )
        }
        try database.read { database in
            let columnNames = try columnNames(of: "pasteboardHistoryAssets", database: database)
            #expect(
                columnNames == [
                    "data",
                    "id",
                    "index",
                    "pasteboardHistoryID",
                    "pasteboardType"
                ]
            )
        }
        try database.read { database in
            let columnNames = try columnNames(of: "pasteboardHistoryThumbnailAssets", database: database)
            #expect(
                columnNames == [
                    "data",
                    "kind",
                    "pasteboardHistoryID"
                ]
            )
        }
        try database.read { database in
            let columnNames = try columnNames(of: "snippetFolders", database: database)
            #expect(
                columnNames == [
                    "id",
                    "index",
                    "isEnabled",
                    "title"
                ]
            )
        }
        try database.read { database in
            let columnNames = try columnNames(of: "snippets", database: database)
            #expect(
                columnNames == [
                    "content",
                    "folderID",
                    "id",
                    "index",
                    "isEnabled",
                    "title"
                ]
            )
        }
    }

    func expectV2Triggers(_ database: DatabaseQueue) throws {
        try database.read { database in
            let triggers = try triggers(database)
            #expect(
                triggers == [
                    "delete_pasteboardHistories_from_pasteboardHistorySearches",
                    "delete_snippets_from_snippetSearches",
                    "insert_pasteboardHistories_into_pasteboardHistorySearches",
                    "insert_snippets_into_snippetSearches",
                    "update_pasteboardHistories_in_pasteboardHistorySearches",
                    "update_snippets_in_snippetSearches"
                ]
            )
        }
    }

    func expectV2Tables(_ database: DatabaseQueue) throws {
        try database.read { database in
            let columnNames = try columnNames(of: "pasteboardHistorySearches", database: database)
            #expect(
                columnNames == [
                    "id",
                    "title"
                ]
            )
        }
        try database.read { database in
            let columnNames = try columnNames(of: "snippetSearches", database: database)
            #expect(
                columnNames == [
                    "content",
                    "id",
                    "title"
                ]
            )
        }
    }
}

private extension SQLiteDataMigratorTests {
    func tableNames(_ database: Database) throws -> [String] {
        try #sql(
            """
            SELECT "name"
            FROM "sqlite_master"
            WHERE "type" = 'table'
            ORDER BY "name"
            """,
            as: String.self
        )
        .fetchAll(database)
    }

    func indexes(_ database: Database) throws -> [String] {
        try #sql(
            """
            SELECT "name"
            FROM "sqlite_master"
            WHERE "type" = 'index'
            AND "name" GLOB 'index_*'
            ORDER BY "name"
            """,
            as: String.self
        )
        .fetchAll(database)
    }

    func triggers(_ database: Database) throws -> [String] {
        try #sql(
            """
            SELECT "name"
            FROM "sqlite_master"
            WHERE "type" = 'trigger'
            ORDER BY "name"
            """,
            as: String.self
        )
        .fetchAll(database)
    }

    func columnNames(of tableName: String, database: Database) throws -> [String] {
        try #sql(
            """
            SELECT "name"
            FROM pragma_table_info('\(raw: tableName)')
            ORDER BY "name"
            """,
            as: String.self
        )
        .fetchAll(database)
    }
}
