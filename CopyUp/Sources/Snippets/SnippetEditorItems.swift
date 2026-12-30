//
//  SnippetEditorItems.swift
//
//  CopyUp
//  GitHub: https://github.com/xiaolinbenben/copyup
//  HP: https://copyup.beisi.tech
//
//  Created by Econa77 on 2016/05/18.
//
//  Copyright © 2015-2018 Clipy Project.
//

import AppKit

/// Snippet editor objects used only by the snippets editor outline view.
///
/// `NSOutlineView` infers visual state such as expansion and selection from item object
/// identity, so using SQLiteData table values directly can cause visual updates to be
/// treated as different items after reloads. Keep dedicated `NSObject` wrappers for this
/// screen so the outline view can maintain its UI state while the database remains table-based.
final class EditorSnippetFolder: NSObject {
    let id: SnippetFolder.ID
    var title: String
    var isEnabled: Bool
    var snippets: [EditorSnippet]

    convenience init(folderDetail: SnippetFolderDetail) {
        self.init(folder: folderDetail.folder)
        snippets = folderDetail.snippets.map(EditorSnippet.init)
    }

    init(folder: SnippetFolder) {
        self.id = folder.id
        self.title = folder.title
        self.isEnabled = folder.isEnabled
        self.snippets = []
        super.init()
    }
}

final class EditorSnippet: NSObject {
    let id: Snippet.ID
    var input: SnippetInput

    init(snippet: Snippet) {
        self.id = snippet.id
        self.input = SnippetInput(snippet: snippet)
        super.init()
    }
}

extension DraggedData {
    static func read(from pasteboard: NSPasteboard) -> DraggedData? {
        let type = NSPasteboard.PasteboardType(rawValue: Constants.Common.draggedDataType)
        guard let data = pasteboard.data(forType: type) else { return nil }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClasses: [DraggedData.self, NSUUID.self], from: data) as? DraggedData
    }
}
