//
//  PasteboardContent.swift
//
//  CopyUp
//  GitHub: https://github.com/xiaolinbenben/copyup
//  HP: https://copyup.beisi.tech
//
//  Created by Shunsuke Furubayashi on 2026/05/28.
//
//  Copyright © 2015-2026 Clipy Project.
//

import Cocoa
import CryptoKit
import SwiftHEXColors
import UniformTypeIdentifiers

struct PasteboardContent: Equatable {
    struct Asset: Equatable {
        let type: NSPasteboard.PasteboardType
        let data: Data
        var itemIndex: Int = 0

        var imageFileURL: URL? {
            guard type == .fileURL, let url = URL(dataRepresentation: data, relativeTo: nil),
                  url.isFileURL, UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true else { return nil }
            return url
        }

        var isImageData: Bool {
            type == .png || type == .tiff || type == .deprecatedTIFF || type == .jpeg
        }
    }

    // MARK: - Properties
    let types: [NSPasteboard.PasteboardType]
    let assets: [Asset]
    var hash: String {
        var data = Data()
        assets.forEach { asset in
            data.append(value: Data(asset.type.rawValue.utf8))
            data.append(value: asset.data)
        }
        // Distinguish separate items from alternate representations of a single item.
        if assets.contains(where: { $0.itemIndex != 0 }) {
            let indices = assets.map { Int64($0.itemIndex).bigEndian }
            indices.withUnsafeBytes { data.append(value: Data($0)) }
        }
        return SHA256.hash(data: data)
            .map { String(format: "%02x", $0) }
            .joined()
    }

    var isOnlyStringType: Bool {
        types == [.string] || types == [.deprecatedString]
    }
    var stringValue: String {
        guard let data = data(for: .string) ?? data(for: .deprecatedString) else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }
    var colorCodeImage: NSImage? {
        guard let color = NSColor(hexString: stringValue) else { return nil }
        return NSImage.create(with: color, size: NSSize(width: 20, height: 20))
    }
    private var itemGroups: [[Asset]] {
        Dictionary(grouping: assets, by: \.itemIndex).sorted { $0.key < $1.key }.map(\.value)
    }
    var imageAssets: [Asset] {
        // Finder can add a shared preview alongside the file URLs. Save each original only once.
        itemGroups.compactMap { group in
            group.first { $0.imageFileURL != nil } ?? group.first(where: \.isImageData)
        }
    }
    var imageData: Data? {
        guard let first = imageAssets.first else { return nil }
        if let url = first.imageFileURL, let original = try? Data(contentsOf: url, options: .mappedIfSafe) {
            return original
        }
        // Finder's embedded image may only be a preview. Never borrow one from a different item.
        return assets.first { $0.itemIndex == first.itemIndex && $0.isImageData }?.data
    }
    var pasteboardItems: [NSPasteboardItem] {
        itemGroups.compactMap { assets in
            let item = NSPasteboardItem()
            for asset in assets where asset.type != .deprecatedFilenames {
                item.setData(asset.data, forType: asset.type)
            }
            return item.types.isEmpty ? nil : item
        }
    }

    // MARK: - Initialize
    init?(assets: [Asset]) {
        guard !assets.isEmpty else { return nil }
        self.types = assets.map(\.type)
        self.assets = assets
    }

    init?(pasteboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) {
        let items = pasteboard.pasteboardItems ?? []
        var itemAssets = [Asset]()
        var itemIndex = 0
        for item in items {
            let allowed = item.types.filter { types.contains($0) }
            let group = PasteboardAvailableType.preferredTypes(from: allowed).compactMap { type -> Asset? in
                guard let data = item.data(forType: type) else { return nil }
                return Asset(type: type, data: data, itemIndex: itemIndex)
            }
            // Disabled formats and synthetic file references need no empty replay item.
            guard !group.isEmpty else { continue }
            itemAssets.append(contentsOf: group)
            itemIndex += 1
        }
        // Root-only types include generated TIFF and legacy filenames. Do not re-add
        // representations that an item already offered and we deliberately skipped.
        let itemTypes = Set(items.flatMap(\.types))
        let rootAssets = PasteboardAvailableType.preferredTypes(from: types)
            .filter { !itemTypes.contains($0) }
            .compactMap { type -> Asset? in
                guard let data = pasteboard.data(forType: type) else { return nil }
                return Asset(type: type, data: data)
            }
        let assets = (itemAssets + rootAssets).sorted(by: types)
        guard !assets.isEmpty else { return nil }
        self.init(assets: assets)
    }

    init?(image: NSImage) {
        guard let data = image.tiffRepresentation else { return nil }
        self.init(assets: [Asset(type: .tiff, data: data)])
    }
}

extension PasteboardContent {
    func writeObjects(to pasteboard: NSPasteboard) -> Bool {
        let pasteboardItems = self.pasteboardItems
        let filenamesAsset = self.assets.first(where: { $0.type == .deprecatedFilenames })

        pasteboard.clearContents()
        // File URLs are normally written as per-item fileURL data.
        // Keep NSFilenamesPboardType on the pasteboard root for legacy history entries
        // and apps that only understand the deprecated filenames flavor.
        if let filenamesAsset, !pasteboard.setData(filenamesAsset.data, forType: filenamesAsset.type) {
            return false
        }
        return pasteboardItems.isEmpty ? filenamesAsset != nil : pasteboard.writeObjects(pasteboardItems)
    }
}

private extension PasteboardContent {
    func data(for type: NSPasteboard.PasteboardType) -> Data? {
        assets.first(where: { $0.type == type })?.data
    }
}

private extension [PasteboardContent.Asset] {
    func sorted(by types: [NSPasteboard.PasteboardType]) -> Self {
        types.flatMap { type in
            filter { $0.type == type }
        }
    }
}

private extension Data {
    mutating func append(value: Data) {
        var length = UInt64(value.count).bigEndian
        Swift.withUnsafeBytes(of: &length) {
            append(contentsOf: $0)
        }
        append(value)
    }
}
