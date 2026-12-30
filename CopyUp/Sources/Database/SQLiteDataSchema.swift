//
//  SQLiteDataSchema.swift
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
import SQLiteData
import Tagged

@Table
struct PasteboardHistory: Identifiable, Equatable {
    typealias ID = Tagged<Self, String>

    @Column(primaryKey: true)
    let id: ID
    let title: String
    @Column(as: [NSPasteboard.PasteboardType].JSONRepresentation.self)
    let pasteboardTypes: [NSPasteboard.PasteboardType]
    let updateAt: Int
}

@Table
struct PasteboardHistoryAsset: Identifiable, Equatable {
    typealias ID = Tagged<Self, UUID>

    @Column(primaryKey: true)
    let id: ID
    let pasteboardHistoryID: PasteboardHistory.ID
    let index: Int
    let pasteboardType: NSPasteboard.PasteboardType
    let data: Data
    let itemIndex: Int
}

@Table
struct SnippetFolder: Identifiable, Equatable {
    typealias ID = Tagged<Self, UUID>

    @Column(primaryKey: true)
    let id: ID
    let title: String
    let index: Int
    let isEnabled: Bool
}

@Table
struct Snippet: Identifiable, Equatable {
    typealias ID = Tagged<Self, UUID>

    @Column(primaryKey: true)
    let id: ID
    let folderID: SnippetFolder.ID
    let title: String
    let content: String
    let index: Int
    let isEnabled: Bool
    var imageData: Data?
}

extension NSPasteboard.PasteboardType: @retroactive SQLiteType {}
extension NSPasteboard.PasteboardType: @retroactive QueryBindable {}
extension NSPasteboard.PasteboardType: @retroactive Codable {}
