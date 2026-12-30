//
//  ClipService.swift
//
//  CopyUp
//  GitHub: https://github.com/xiaolinbenben/copyup
//  HP: https://copyup.beisi.tech
//
//  Created by Econa77 on 2016/11/17.
//
//  Copyright © 2015-2018 Clipy Project.
//

import Cocoa
import Dependencies
import Foundation
import RxSwift

final class ClipService {

    // MARK: - Properties
    private let pasteboard: NSPasteboard
    private var cachedChangeCount = 0
    private let lock = NSRecursiveLock(name: "tech.beisi.copyup.ClipUpdatable")
    private var disposeBag = DisposeBag()

    @Dependency(\.pasteboardHistoryRepository)
    private var pasteboardHistoryRepository

    init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    // MARK: - Clips
    func startMonitoring(
        on ticks: Observable<Int> = .interval(.milliseconds(500), scheduler: SerialDispatchQueueScheduler(qos: .userInteractive))
    ) {
        disposeBag = DisposeBag()
        // Only capture copies made after monitoring starts.
        lock.withLock { cachedChangeCount = pasteboard.changeCount }
        ticks
            .subscribe(onNext: { [weak self] _ in self?.pollPasteboard() })
            .disposed(by: disposeBag)
    }

    func clearAll() {
        lock.withLock {
            // Skip any copy still waiting for the next poll without clearing the system pasteboard.
            cachedChangeCount = pasteboard.changeCount
            pasteboardHistoryRepository.deleteAll()
        }
    }

    func delete(id: PasteboardHistory.ID) {
        pasteboardHistoryRepository.deleteHistory(id: id)
    }

    func markUsed(id: PasteboardHistory.ID) {
        pasteboardHistoryRepository.markUsed(id: id, at: Int(Date().timeIntervalSince1970))
    }

    var pasteboardChangeCount: Int { pasteboard.changeCount }

    func writeWithoutRecording(_ write: (NSPasteboard) -> Bool) -> Int? {
        lock.withLock {
            let written = write(pasteboard)
            cachedChangeCount = pasteboard.changeCount
            return written ? cachedChangeCount : nil
        }
    }

}

// MARK: - Create Clip
extension ClipService {
    func pollPasteboard(in environment: Environment = AppEnvironment.current) {
        lock.lock(); defer { lock.unlock() }

        let changeCount = pasteboard.changeCount
        guard changeCount != cachedChangeCount else { return }
        cachedChangeCount = changeCount
        guard !environment.excludeAppService.isExcluded(changeCount: changeCount) else { return }

        // Keep root-only representations and check privacy markers on every item.
        let pasteboardTypes = (pasteboard.types ?? []) + (pasteboard.pasteboardItems?.flatMap(\.types) ?? [])
        guard !environment.excludeAppService.copiedProcessIsExcludedApplications(types: pasteboardTypes) else { return }
        let defaults = environment.defaults
        let storeTypes = defaults.object(forKey: Constants.UserDefaults.storeTypes) as? [String: NSNumber] ?? [:]
        let types = PasteboardAvailableType.availableTypes(
            from: pasteboardTypes,
            storeAvailableTypes: storeTypes.filter { $0.value.boolValue }.compactMap { PasteboardAvailableType(rawValue: $0.key) },
            ignoresConcealedType: defaults.bool(forKey: Constants.UserDefaults.ignoreConcealedPasteboardType)
        )
        guard !types.isEmpty,
              let content = PasteboardContent(pasteboard: pasteboard, types: types),
              pasteboard.changeCount == changeCount else { return }
        save(content, defaults: defaults)
    }

    func create(with image: NSImage, in environment: Environment = AppEnvironment.current) {
        lock.lock(); defer { lock.unlock() }

        guard !environment.excludeAppService.frontProcessIsExcludedApplication(),
              let content = PasteboardContent(image: image) else { return }
        save(content, defaults: environment.defaults)
    }

    private func save(_ content: PasteboardContent, defaults: UserDefaults) {
        // Copy already copied history
        let isCopySameHistory = defaults.bool(forKey: Constants.UserDefaults.copySameHistory)
        let historyID = PasteboardHistory.ID(rawValue: content.hash)
        if !isCopySameHistory, pasteboardHistoryRepository.fetchHistory(id: historyID) != nil { return }

        // Don't save empty string history
        if content.isOnlyStringType && content.stringValue.isEmpty { return }

        // Overwrite same history
        let isOverwriteHistory = defaults.bool(forKey: Constants.UserDefaults.overwriteSameHistory)
        let savedID = isCopySameHistory && !isOverwriteHistory ? PasteboardHistory.ID(rawValue: UUID().uuidString) : historyID

        let unixTime = Int(Date().timeIntervalSince1970)
        pasteboardHistoryRepository.save(id: savedID, content: content, updateAt: unixTime)
    }
}
