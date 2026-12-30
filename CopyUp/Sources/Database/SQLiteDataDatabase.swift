//
//  SQLiteDataDatabase.swift
//
//  CopyUp
//  GitHub: https://github.com/xiaolinbenben/copyup
//  HP: https://copyup.beisi.tech
//
//  Created by Shunsuke Furubayashi on 2026/05/22.
//
//  Copyright © 2015-2026 Clipy Project.
//

import Dependencies
import Foundation
import SQLiteData

enum SQLiteDataDatabase {
    static func databaseURL() throws -> URL {
        var applicationSupportDirectory = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        if let bundleIdentifier = Bundle.main.bundleIdentifier {
            applicationSupportDirectory.append(path: bundleIdentifier)
            try? FileManager.default.createDirectory(
                at: applicationSupportDirectory,
                withIntermediateDirectories: true,
                attributes: nil
            )
        }
        return applicationSupportDirectory.appendingPathComponent("sqlite.db")
    }
}

extension DependencyValues {
    mutating func bootstrapDatabase() throws {
        @Dependency(\.context) var context

        var configuration = Configuration()
        #if DEBUG
        configuration.prepareDatabase {
            switch context {
            case .live, .preview:
                $0.trace { print($0.expandedDescription) }
            case .test:
                break
            }
        }
        #endif
        let database = try SQLiteData.defaultDatabase(
            path: SQLiteDataDatabase.databaseURL().absoluteString,
            configuration: configuration
        )

        var migrator = DatabaseMigrator()
        migrator.registerMigration()
        #if DEBUG
        switch context {
        case .live, .preview:
            migrator.eraseDatabaseOnSchemaChange = true
        case .test:
            break
        }
        #endif
        #if !APP_STORE
        let legacyImport = context == .live ? DatabaseMigration(realmConfiguration: realmConfiguration) : nil
        try legacyImport?.prepareImport(in: database)
        #endif
        try migrator.migrate(database)
        #if !APP_STORE
        try legacyImport?.importIfPending(in: database)
        #endif

        defaultDatabase = database
    }
}
