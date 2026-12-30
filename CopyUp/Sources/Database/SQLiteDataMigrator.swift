//
//  SQLiteDataMigrator.swift
//
//  CopyUp
//  GitHub: https://github.com/xiaolinbenben/copyup
//  HP: https://copyup.beisi.tech
//
//  Created by Shunsuke Furubayashi on 2026/05/22.
//
//  Copyright © 2015-2026 Clipy Project.
//

// swiftlint:disable function_body_length

import SQLiteData

extension DatabaseMigrator {
    mutating func registerMigration() {
        registerMigrationV1()
        registerMigrationV2()
        registerMigration("Store favorite images") { database in
            try #sql(
                """
                ALTER TABLE "snippets" ADD COLUMN "imageData" BLOB
                """
            )
            .execute(database)
        }
        registerMigration("Store pasteboard item boundaries") { database in
            try #sql(
                """
                ALTER TABLE "pasteboardHistoryAssets" ADD COLUMN "itemIndex" INTEGER NOT NULL DEFAULT 0
                """
            )
            .execute(database)

            // Older histories grouped each type by occurrence. Only rewrite rows beyond the first item.
            try #sql(
                """
                WITH ranked AS (
                  SELECT rowid AS assetRowID,
                         ROW_NUMBER() OVER (
                           PARTITION BY "pasteboardHistoryID", "pasteboardType"
                           ORDER BY "index", rowid
                         ) - 1 AS itemNumber
                  FROM "pasteboardHistoryAssets"
                )
                UPDATE "pasteboardHistoryAssets"
                SET "itemIndex" = ranked.itemNumber
                FROM ranked
                WHERE "pasteboardHistoryAssets".rowid = ranked.assetRowID AND ranked.itemNumber > 0
                """
            )
            .execute(database)
        }
        registerMigration("Remove unused thumbnails and search indexes") { database in
            try database.execute(sql: """
                DROP TRIGGER insert_pasteboardHistories_into_pasteboardHistorySearches;
                DROP TRIGGER update_pasteboardHistories_in_pasteboardHistorySearches;
                DROP TRIGGER delete_pasteboardHistories_from_pasteboardHistorySearches;
                DROP TRIGGER insert_snippets_into_snippetSearches;
                DROP TRIGGER update_snippets_in_snippetSearches;
                DROP TRIGGER delete_snippets_from_snippetSearches;
                DROP TABLE pasteboardHistorySearches;
                DROP TABLE snippetSearches;
                DROP TABLE pasteboardHistoryThumbnailAssets;
                """)
        }
        registerMigration("Remove history device identifiers") { database in
            try database.execute(sql: "ALTER TABLE pasteboardHistories DROP COLUMN deviceID")
        }
    }

    mutating func registerMigrationV1() {
        registerMigration("Create initial tables") { database in
            try #sql(
                """
                CREATE TABLE "pasteboardHistories" (
                  "id" TEXT PRIMARY KEY NOT NULL ON CONFLICT REPLACE DEFAULT (uuid()),
                  "title" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
                  "pasteboardTypes" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '[]',
                  "deviceID" TEXT,
                  "updateAt" INTEGER NOT NULL ON CONFLICT REPLACE DEFAULT (unixepoch())
                ) STRICT
                """
            )
            .execute(database)

            try #sql(
                """
                CREATE INDEX "index_pasteboardHistories_on_updateAt"
                ON "pasteboardHistories" ("updateAt")
                """
            )
            .execute(database)

            try #sql(
                """
                CREATE TABLE "pasteboardHistoryAssets" (
                  "id" TEXT PRIMARY KEY NOT NULL ON CONFLICT REPLACE DEFAULT (uuid()),
                  "pasteboardHistoryID" TEXT NOT NULL,
                  "index" INTEGER NOT NULL ON CONFLICT REPLACE DEFAULT 0,
                  "pasteboardType" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
                  "data" BLOB NOT NULL,
                  FOREIGN KEY ("pasteboardHistoryID")
                    REFERENCES "pasteboardHistories" ("id")
                    ON DELETE CASCADE
                ) STRICT
                """
            )
            .execute(database)

            try #sql(
                """
                CREATE INDEX "index_pasteboardHistoryAssets_on_pasteboardHistoryID_index"
                ON "pasteboardHistoryAssets" ("pasteboardHistoryID", "index")
                """
            )
            .execute(database)

            try #sql(
                """
                CREATE TABLE "pasteboardHistoryThumbnailAssets" (
                  "pasteboardHistoryID" TEXT PRIMARY KEY NOT NULL,
                  "kind" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
                  "data" BLOB NOT NULL,
                  FOREIGN KEY ("pasteboardHistoryID")
                    REFERENCES "pasteboardHistories" ("id")
                    ON DELETE CASCADE
                ) STRICT
                """
            )
            .execute(database)

            try #sql(
                """
                CREATE TABLE "snippetFolders" (
                  "id" TEXT PRIMARY KEY NOT NULL ON CONFLICT REPLACE DEFAULT (uuid()),
                  "title" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
                  "index" INTEGER NOT NULL ON CONFLICT REPLACE DEFAULT 0,
                  "isEnabled" INTEGER NOT NULL ON CONFLICT REPLACE DEFAULT 1
                ) STRICT
                """
            )
            .execute(database)

            try #sql(
                """
                CREATE TABLE "snippets" (
                  "id" TEXT PRIMARY KEY NOT NULL ON CONFLICT REPLACE DEFAULT (uuid()),
                  "folderID" TEXT NOT NULL,
                  "title" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
                  "content" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
                  "index" INTEGER NOT NULL ON CONFLICT REPLACE DEFAULT 0,
                  "isEnabled" INTEGER NOT NULL ON CONFLICT REPLACE DEFAULT 1,
                  FOREIGN KEY ("folderID")
                    REFERENCES "snippetFolders" ("id")
                    ON DELETE CASCADE
                ) STRICT
                """
            )
            .execute(database)

            try #sql(
                """
                CREATE INDEX "index_snippetFolders_on_index"
                ON "snippetFolders" ("index")
                """
            )
            .execute(database)

            try #sql(
                """
                CREATE INDEX "index_snippets_on_folderID"
                ON "snippets" ("folderID")
                """
            )
            .execute(database)

            try #sql(
                """
                CREATE INDEX "index_snippets_on_index"
                ON "snippets" ("index")
                """
            )
            .execute(database)

            try #sql(
                """
                CREATE INDEX "index_snippets_on_folderID_index"
                ON "snippets" ("folderID", "index")
                """
            )
            .execute(database)
        }
    }

    mutating func registerMigrationV2() {
        registerMigration("Create search indexes") { database in
            try #sql(
                """
                CREATE VIRTUAL TABLE "pasteboardHistorySearches"
                USING fts5(
                  "id" UNINDEXED,
                  "title",
                  tokenize = 'trigram'
                )
                """
            )
            .execute(database)

            try #sql(
                """
                CREATE TRIGGER "insert_pasteboardHistories_into_pasteboardHistorySearches"
                AFTER INSERT ON "pasteboardHistories"
                BEGIN
                  DELETE FROM "pasteboardHistorySearches"
                  WHERE "id" = new."id";

                  INSERT INTO "pasteboardHistorySearches" ("id", "title")
                  VALUES (new."id", new."title");
                END
                """
            )
            .execute(database)

            try #sql(
                """
                CREATE TRIGGER "update_pasteboardHistories_in_pasteboardHistorySearches"
                AFTER UPDATE OF "id", "title" ON "pasteboardHistories"
                BEGIN
                  DELETE FROM "pasteboardHistorySearches"
                  WHERE "id" = old."id";

                  INSERT INTO "pasteboardHistorySearches" ("id", "title")
                  VALUES (new."id", new."title");
                END
                """
            )
            .execute(database)

            try #sql(
                """
                CREATE TRIGGER "delete_pasteboardHistories_from_pasteboardHistorySearches"
                AFTER DELETE ON "pasteboardHistories"
                BEGIN
                  DELETE FROM "pasteboardHistorySearches"
                  WHERE "id" = old."id";
                END
                """
            )
            .execute(database)

            try #sql(
                """
                CREATE VIRTUAL TABLE "snippetSearches"
                USING fts5(
                  "id" UNINDEXED,
                  "title",
                  "content",
                  tokenize = 'trigram'
                )
                """
            )
            .execute(database)

            try #sql(
                """
                CREATE TRIGGER "insert_snippets_into_snippetSearches"
                AFTER INSERT ON "snippets"
                BEGIN
                  DELETE FROM "snippetSearches"
                  WHERE "id" = new."id";

                  INSERT INTO "snippetSearches" ("id", "title", "content")
                  VALUES (new."id", new."title", new."content");
                END
                """
            )
            .execute(database)

            try #sql(
                """
                CREATE TRIGGER "update_snippets_in_snippetSearches"
                AFTER UPDATE OF "id", "title", "content" ON "snippets"
                BEGIN
                  DELETE FROM "snippetSearches"
                  WHERE "id" = old."id";

                  INSERT INTO "snippetSearches" ("id", "title", "content")
                  VALUES (new."id", new."title", new."content");
                END
                """
            )
            .execute(database)

            try #sql(
                """
                CREATE TRIGGER "delete_snippets_from_snippetSearches"
                AFTER DELETE ON "snippets"
                BEGIN
                  DELETE FROM "snippetSearches"
                  WHERE "id" = old."id";
                END
                """
            )
            .execute(database)
        }
    }
}

// swiftlint:enable function_body_length
