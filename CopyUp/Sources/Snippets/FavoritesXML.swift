//
//  FavoritesXML.swift
//
//  CopyUp
//  GitHub: https://github.com/xiaolinbenben/copyup
//  HP: https://copyup.beisi.tech
//
//  Created by Econa77 on 2016/05/18.
//
//  Copyright © 2015-2018 Clipy Project.
//

import AEXML
import AppKit

extension SnippetRepositoryProtocol {
    func importFavoritesXML(_ data: Data) throws -> [SnippetFolderDetail] {
        var options = AEXMLOptions()
        options.parserSettings.shouldTrimWhitespace = false
        let root = try AEXMLDocument(xml: data, options: options).root
        guard root.name == Constants.Xml.rootElement, root.attributes.isEmpty, root.string.allSatisfy(\.isWhitespace) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let folders = try root.children.map { folder in
            let snippets = folder[Constants.Xml.snippetsElement]
            guard folder.name == Constants.Xml.folderElement, folder.children.count == 2,
                  snippets.error == nil, snippets.attributes.isEmpty, snippets.string.allSatisfy(\.isWhitespace) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return try SnippetFolderInput(
                title: folder[Constants.Xml.titleElement].favoriteText(),
                snippets: snippets.children.map(SnippetInput.init(xml:)),
                isEnabled: folder.favoriteIsEnabled()
            )
        }
        return try insertFolders(folders)
    }

    func exportFavoritesXML() throws -> Data {
        let document = AEXMLDocument()
        let root = document.addChild(name: Constants.Xml.rootElement)
        for detail in try fetchFolderDetails() {
            let folder = root.addChild(name: Constants.Xml.folderElement, attributes: ["enabled": String(detail.folder.isEnabled)])
            folder.addFavoriteText(name: Constants.Xml.titleElement, value: detail.folder.title)
            let snippets = folder.addChild(name: Constants.Xml.snippetsElement)
            for snippet in detail.snippets {
                SnippetInput(snippet: snippet).appendXML(to: snippets)
            }
        }
        // XML parsers normalize literal carriage returns, including the CR in Windows line endings.
        return Data(document.xml.replacingOccurrences(of: "\r", with: "&#13;", options: .literal).utf8)
    }
}

private extension AEXMLElement {
    func favoriteIsEnabled() throws -> Bool {
        // Backups made before the enabled flag was introduced always imported as enabled.
        guard !attributes.isEmpty else { return true }
        guard attributes.count == 1, let value = attributes["enabled"], let enabled = Bool(value) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return enabled
    }

    func addFavoriteText(name: String, value: String) {
        // XML 1.0 forbids these scalars even as numeric character references.
        let needsEncoding = value.unicodeScalars.contains {
            switch $0.value {
            case 0...8, 11, 12, 14...31, 0xFFFE, 0xFFFF: true
            default: false
            }
        }
        if needsEncoding {
            addChild(name: name, value: Data(value.utf8).base64EncodedString(), attributes: ["encoding": "base64"])
        } else {
            addChild(name: name, value: value)
        }
    }

    func favoriteText() throws -> String {
        guard error == nil, children.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        guard !attributes.isEmpty else { return string }
        guard attributes == ["encoding": "base64"], let bytes = Data(base64Encoded: string), let text = String(data: bytes, encoding: .utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return text
    }
}

extension SnippetInput {
    init(snippet: Snippet) {
        self.init(title: snippet.title, content: snippet.content, imageData: snippet.imageData, isEnabled: snippet.isEnabled)
    }

    func appendXML(to parent: AEXMLElement) {
        let element = parent.addChild(name: Constants.Xml.snippetElement, attributes: ["enabled": String(isEnabled)])
        element.addFavoriteText(name: Constants.Xml.titleElement, value: title)
        if let imageData {
            element.addChild(name: Constants.Xml.imageElement, value: imageData.base64EncodedString())
        } else {
            element.addFavoriteText(name: Constants.Xml.contentElement, value: content)
        }
    }

    init(xml element: AEXMLElement) throws {
        guard element.name == Constants.Xml.snippetElement, element.children.count == 2 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let title = try element[Constants.Xml.titleElement].favoriteText()
        let isEnabled = try element.favoriteIsEnabled()
        let image = element[Constants.Xml.imageElement]
        if image.error == nil {
            guard image.children.isEmpty, image.attributes.isEmpty, let data = Data(base64Encoded: image.string), NSImage(data: data) != nil else {
                throw CocoaError(.fileReadCorruptFile)
            }
            self.init(title: title, content: "", imageData: data, isEnabled: isEnabled)
        } else {
            let content = try element[Constants.Xml.contentElement].favoriteText()
            self.init(title: title, content: content, isEnabled: isEnabled)
        }
    }
}
