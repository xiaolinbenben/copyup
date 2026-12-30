//
//  ExcludeAppService.swift
//
//  CopyUp
//  GitHub: https://github.com/xiaolinbenben/copyup
//  HP: https://copyup.beisi.tech
//
//  Created by Econa77 on 2017/02/10.
//
//  Copyright © 2015-2018 Clipy Project.
//

import AppKit
import Foundation
import RxSwift
import RxCocoa

final class ExcludeAppService {

    // MARK: - Properties
    private let lock = NSLock()
    private let excludedApplications: [CPYAppInfo]
    private var frontApplicationIdentifier: String?
    private var excludedChangeCount: Int?
    private var disposeBag = DisposeBag()

    // MARK: - Initialize
    init(applications: [CPYAppInfo]) {
        self.excludedApplications = applications
    }

}

// MARK: - Monitor Applications
extension ExcludeAppService {
    func startMonitoring() {
        disposeBag = DisposeBag()
        // Monitoring top active application
        NSWorkspace.shared.notificationCenter.rx.notification(NSWorkspace.didActivateApplicationNotification)
            .map { $0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication }
            .startWith(NSWorkspace.shared.frontmostApplication)
            .subscribe(onNext: { [weak self] application in
                self?.activateApplication(identifier: application?.bundleIdentifier)
            })
            .disposed(by: disposeBag)
    }

    func activateApplication(identifier: String?, pasteboard: NSPasteboard = .general) {
        lock.withLock {
            // A copy from the previous app may still be waiting for the next poll.
            if isFrontApplicationExcluded {
                excludedChangeCount = pasteboard.changeCount
            }
            frontApplicationIdentifier = identifier
        }
    }
}

// MARK: - Exclude
extension ExcludeAppService {
    private var isFrontApplicationExcluded: Bool {
        excludedApplications.contains { $0.identifier == frontApplicationIdentifier }
    }

    func frontProcessIsExcludedApplication() -> Bool {
        lock.withLock { isFrontApplicationExcluded }
    }

    func isExcluded(changeCount: Int) -> Bool {
        lock.withLock { isFrontApplicationExcluded || excludedChangeCount == changeCount }
    }
}

// MARK: - Special Applications
extension ExcludeAppService {
    /// Applications that mark pasteboard data when the frontmost application cannot identify the copy source,
    /// such as menu bar applications that do not take focus.
    private enum Application: String {
        case onePassword = "com.agilebits.onepassword"

        // MARK: - Excluded
        func isExcluded(applications: [CPYAppInfo]) -> Bool {
            return applications.contains { $0.identifier.hasPrefix(rawValue) }
        }

    }

    func copiedProcessIsExcludedApplications(types: [NSPasteboard.PasteboardType]) -> Bool {
        guard let application = types.compactMap({ Application(rawValue: $0.rawValue) }).first else { return false }
        return application.isExcluded(applications: excludedApplications)
    }
}
