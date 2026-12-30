//
//  PasteboardAvailableTypeTests.swift
//
//  CopyUp
//  GitHub: https://github.com/xiaolinbenben/copyup
//  HP: https://copyup.beisi.tech
//
//  Created by Shunsuke Furubayashi on 2026/05/31.
//
//  Copyright © 2015-2026 Clipy Project.
//

import AppKit
import Testing
#if APP_STORE
@testable import CopyUpStore
#else
@testable import CopyUp
#endif

@MainActor
@Suite
struct PasteboardAvailableTypeTests {
    @Test
    func availableTypesPreservesPasteboardTypeOrder() {
        let availableTypes = PasteboardAvailableType.availableTypes(
            from: [.pdf, .string, .fileURL, .rtf],
            storeAvailableTypes: [.string, .rtf, .pdf, .filenames],
            ignoresConcealedType: false
        )
        #expect(availableTypes == [.pdf, .string, .fileURL, .rtf])
    }

    @Test
    func availableTypesFiltersDisabledStoreTypes() {
        let availableTypes = PasteboardAvailableType.availableTypes(
            from: [.pdf, .string, .tiff, .rtf],
            storeAvailableTypes: [.string, .tiff],
            ignoresConcealedType: false
        )
        #expect(availableTypes == [.string, .tiff])
    }

    @Test
    func availableTypesFiltersDeprecatedTypesForDisabledStoreTypes() {
        let availableTypes = PasteboardAvailableType.availableTypes(
            from: [.deprecatedString, .deprecatedPDF, .deprecatedURL],
            storeAvailableTypes: [.url],
            ignoresConcealedType: false
        )
        #expect(availableTypes == [.deprecatedURL])
    }

    @Test
    func prefersModernStringWithinOneItem() {
        let availableTypes = PasteboardAvailableType.preferredTypes(from: [.deprecatedString, .string])
        #expect(availableTypes == [.string])
    }

    @Test
    func skipsTIFFWhenPNGIsAvailableInSameItem() {
        let availableTypes = PasteboardAvailableType.preferredTypes(from: [.tiff, .deprecatedTIFF, .png])
        #expect(availableTypes == [.png])
    }

    @Test
    func allowsJPEGWhenNoLosslessRepresentationIsAvailable() {
        for type in [NSPasteboard.PasteboardType.jpeg, .png, .tiff] {
            let types = PasteboardAvailableType.preferredTypes(from: [.jpeg, type])
            #expect(types == [type])
        }
    }

    @Test
    func prefersModernTIFFWithinOneItem() {
        let availableTypes = PasteboardAvailableType.preferredTypes(from: [.tiff, .deprecatedTIFF])
        #expect(availableTypes == [.tiff])
    }

    @Test
    func skipsDeprecatedTypesWhenModernTypesAreAvailableInSameItem() {
        let availableTypes = PasteboardAvailableType.preferredTypes(
            from: [
                .deprecatedString,
                .deprecatedFilenames,
                .fileURL,
                .string,
                .deprecatedPDF,
                .pdf
            ]
        )
        #expect(availableTypes == [.fileURL, .string, .pdf])
    }

    @Test
    func availableTypesUsesDeprecatedTypesWhenModernTypesAreUnavailable() {
        let availableTypes = PasteboardAvailableType.availableTypes(
            from: [.deprecatedURL, .deprecatedFilenames, .deprecatedString, .deprecatedPDF, .deprecatedTIFF],
            storeAvailableTypes: [.filenames, .string, .pdf, .url, .tiff],
            ignoresConcealedType: false
        )
        #expect(availableTypes == [.deprecatedURL, .deprecatedFilenames, .deprecatedString, .deprecatedPDF, .deprecatedTIFF])
    }

    @Test
    func availableTypesIgnoresUniversalClipboardWhenFileURLIsPrimary() {
        let availableTypes = PasteboardAvailableType.availableTypes(
            from: [.fileURL, .string, .universalClipboard],
            storeAvailableTypes: [.filenames, .string],
            ignoresConcealedType: false
        )
        #expect(availableTypes.isEmpty)
    }

    @Test
    func availableTypesIgnoresUniversalClipboardWhenDeprecatedFilenamesIsPrimary() {
        let availableTypes = PasteboardAvailableType.availableTypes(
            from: [.deprecatedFilenames, .string, .universalClipboard],
            storeAvailableTypes: [.filenames, .string],
            ignoresConcealedType: false
        )
        #expect(availableTypes.isEmpty)
    }

    @Test
    func availableTypesIgnoresFileURLForUniversalClipboardWhenItIsNotPrimary() {
        let availableTypes = PasteboardAvailableType.availableTypes(
            from: [.string, .fileURL, .universalClipboard],
            storeAvailableTypes: [.filenames, .string],
            ignoresConcealedType: false
        )
        #expect(availableTypes == [.string])
    }

    @Test
    func availableTypesIgnoresDeprecatedFilenamesForUniversalClipboardWhenItIsNotPrimary() {
        let availableTypes = PasteboardAvailableType.availableTypes(
            from: [.string, .deprecatedFilenames, .universalClipboard],
            storeAvailableTypes: [.filenames, .string],
            ignoresConcealedType: false
        )
        #expect(availableTypes == [.string])
    }

    @Test
    func availableTypesIgnoresTransientPasteboards() {
        let availableTypes = PasteboardAvailableType.availableTypes(
            from: [.string, .transient],
            storeAvailableTypes: [.string],
            ignoresConcealedType: false
        )
        #expect(availableTypes.isEmpty)
    }

    @Test
    func availableTypesKeepsConcealedPasteboardWhenFilteringIsDisabled() {
        let availableTypes = PasteboardAvailableType.availableTypes(
            from: [.string, .concealed],
            storeAvailableTypes: [.string],
            ignoresConcealedType: false
        )
        #expect(availableTypes == [.string, .concealed])
    }

    @Test
    func availableTypesPlacesConcealedPasteboardAfterStoredTypes() {
        let availableTypes = PasteboardAvailableType.availableTypes(
            from: [.concealed, .string],
            storeAvailableTypes: [.string],
            ignoresConcealedType: false
        )
        #expect(availableTypes == [.string, .concealed])
    }

    @Test
    func availableTypesIgnoresConcealedPasteboardWhenEnabled() {
        let availableTypes = PasteboardAvailableType.availableTypes(
            from: [.string, .concealed],
            storeAvailableTypes: [.string],
            ignoresConcealedType: true
        )
        #expect(availableTypes.isEmpty)
    }

    @Test
    func availableTypesDoesNotStoreOnlyConcealedPasteboards() {
        let availableTypes = PasteboardAvailableType.availableTypes(
            from: [.concealed],
            storeAvailableTypes: [.string],
            ignoresConcealedType: false
        )
        #expect(availableTypes.isEmpty)
    }
}
