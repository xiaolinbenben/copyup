//
//  CPYClipData.swift
//
//  CopyUp
//  GitHub: https://github.com/xiaolinbenben/copyup
//  HP: https://copyup.beisi.tech
//
//  Created by Econa77 on 2015/06/21.
//
//  Copyright © 2015-2018 Clipy Project.
//

import Cocoa

final class CPYClipData: NSObject, NSSecureCoding {
    static let supportsSecureCoding = true

    // MARK: - Properties
    fileprivate let kTypesKey       = "types"
    fileprivate let kStringValueKey = "stringValue"
    fileprivate let kRTFDataKey     = "RTFData"
    fileprivate let kPDFKey         = "PDF"
    fileprivate let kFileNamesKey   = "filenames"
    fileprivate let kURLsKey        = "URL"
    fileprivate let kImageKey       = "image"

    var types          = [NSPasteboard.PasteboardType]()
    var fileNames      = [String]()
    var URLs           = [String]()
    var stringValue    = ""
    var RTFData: Data?
    var PDF: Data?
    var image: NSImage?

    // MARK: - Initialize
    override init() {
        super.init()
    }

    // MARK: - NSSecureCoding
    func encode(with coder: NSCoder) {
        coder.encode(types.map(\.rawValue), forKey: kTypesKey)
        coder.encode(stringValue, forKey: kStringValueKey)
        coder.encode(RTFData, forKey: kRTFDataKey)
        coder.encode(PDF, forKey: kPDFKey)
        coder.encode(fileNames, forKey: kFileNamesKey)
        coder.encode(URLs, forKey: kURLsKey)
        coder.encode(image, forKey: kImageKey)
    }

    required init(coder: NSCoder) {
        let rawTypes = coder.decodeArrayOfObjects(ofClass: NSString.self, forKey: kTypesKey) as [String]? ?? []
        types = rawTypes.map { NSPasteboard.PasteboardType(rawValue: $0) }
        fileNames = coder.decodeArrayOfObjects(ofClass: NSString.self, forKey: kFileNamesKey) as [String]? ?? []
        URLs = coder.decodeArrayOfObjects(ofClass: NSString.self, forKey: kURLsKey) as [String]? ?? []
        stringValue = coder.decodeObject(of: NSString.self, forKey: kStringValueKey) as String? ?? ""
        RTFData = coder.decodeObject(of: NSData.self, forKey: kRTFDataKey) as Data?
        PDF = coder.decodeObject(of: NSData.self, forKey: kPDFKey) as Data?
        image = coder.decodeObject(of: NSImage.self, forKey: kImageKey)
        super.init()
    }
}

extension CPYClipData {
    func toPasteboardContent() -> PasteboardContent? {
        let assets = types.compactMap { type -> [PasteboardContent.Asset]? in
            switch type {
            case .deprecatedString where !stringValue.isEmpty:
                guard let data = stringValue.data(using: .utf8) else { return nil }
                return [.init(type: .string, data: data)]

            case .deprecatedRTFD:
                guard let data = RTFData else { return nil }
                return [.init(type: .rtfd, data: data)]
            case .deprecatedRTF:
                guard let data = RTFData else { return nil }
                return [.init(type: .rtf, data: data)]

            case .deprecatedPDF:
                guard let data = PDF else { return nil }
                return [.init(type: .pdf, data: data)]

            case .deprecatedFilenames where !fileNames.isEmpty:
                guard let data = propertyListData(from: fileNames) else { return nil }
                return [.init(type: .deprecatedFilenames, data: data)]

            case .deprecatedURL where !URLs.isEmpty:
                return URLs
                    .compactMap { URL(string: $0) }
                    .compactMap { $0.dataRepresentation }
                    .enumerated()
                    .map { index, data in .init(type: .URL, data: data, itemIndex: index) }

            case .deprecatedTIFF:
                guard let data = image?.tiffRepresentation else { return nil }
                return [.init(type: .tiff, data: data)]

            default:
                return nil
            }
        }
        .flatMap { $0 }
        return PasteboardContent(assets: assets)
    }

    private func propertyListData(from propertyList: [String]) -> Data? {
        try? PropertyListSerialization.data(
            fromPropertyList: propertyList,
            format: .binary,
            options: 0
        )
    }
}
