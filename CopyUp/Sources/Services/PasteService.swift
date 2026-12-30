//
//  PasteService.swift
//
//  CopyUp
//  GitHub: https://github.com/xiaolinbenben/copyup
//  HP: https://copyup.beisi.tech
//
//  Created by Econa77 on 2016/11/23.
//
//  Copyright © 2015-2018 Clipy Project.
//

import Cocoa
import Foundation
import Sauce

final class PasteService {

    // MARK: - Properties
    fileprivate let lock = NSRecursiveLock(name: "tech.beisi.copyup.Pastable")
    private let postPasteCommand: (AccessibilityService) -> Bool

    init(postPasteCommand: @escaping (AccessibilityService) -> Bool = PasteService.sendCommandV) {
        self.postPasteCommand = postPasteCommand
    }
}

// MARK: - Copy
extension PasteService {
    func paste(_ snippet: Snippet) {
        if let data = snippet.imageData {
            guard copyImageToPasteboard(data, to: .general) else {
                NSSound.beep()
                return
            }
        } else if !copyToPasteboard(with: snippet.content) {
            NSSound.beep()
            return
        }
        paste(ifUnchangedSince: NSPasteboard.general.changeCount)
    }

    func copyImageToPasteboard(_ data: Data, to pasteboard: NSPasteboard) -> Bool {
        guard let image = NSImage(data: data) else { return false }
        lock.lock(); defer { lock.unlock() }
        pasteboard.clearContents()
        return pasteboard.writeObjects([image])
    }

    func paste(
        id: PasteboardHistory.ID, content: PasteboardContent, modifiers: NSEvent.ModifierFlags,
        in environment: Environment = AppEnvironment.current
    ) {
        let defaults = environment.defaults
        func isActive(_ setting: String, modifier: String) -> Bool {
            guard defaults.bool(forKey: setting) else { return false }
            switch defaults.integer(forKey: modifier) {
            case 0: return modifiers.contains(.command)
            case 1: return modifiers.contains(.shift)
            case 2: return modifiers.contains(.control)
            case 3: return modifiers.contains(.option)
            default: return false
            }
        }

        // Delete-only takes precedence even when another action uses the same modifier.
        if isActive(Constants.Beta.deleteHistory, modifier: Constants.Beta.deleteHistoryModifier) {
            environment.clipService.delete(id: id)
            return
        }

        let isPastePlainText = isActive(Constants.Beta.pastePlainText, modifier: Constants.Beta.pastePlainTextModifier)
        let shouldDelete = isActive(Constants.Beta.pasteAndDeleteHistory, modifier: Constants.Beta.pasteAndDeleteHistoryModifier)
        let changeCount = environment.clipService.writeWithoutRecording {
            copyToPasteboard(with: content, asPlainText: isPastePlainText, to: $0)
        }
        guard let changeCount else {
            NSSound.beep()
            return
        }
        if !shouldDelete { environment.clipService.markUsed(id: id) }
        paste(ifUnchangedSince: changeCount, deleteAfterPosting: shouldDelete ? id : nil, in: environment)
    }

    func copyToPasteboard(with string: String, to pasteboard: NSPasteboard = .general) -> Bool {
        lock.lock(); defer { lock.unlock() }

        pasteboard.declareTypes([.string], owner: nil)
        return pasteboard.setString(string, forType: .string)
    }

    func copyToPasteboard(with content: PasteboardContent, asPlainText: Bool, to pasteboard: NSPasteboard) -> Bool {
        if asPlainText {
            let text = content.stringValue
            if !text.isEmpty {
                return copyToPasteboard(with: text, to: pasteboard)
            }
        }

        lock.lock(); defer { lock.unlock() }
        return content.writeObjects(to: pasteboard)
    }
}

// MARK: - Paste
private extension PasteService {
    func paste(
        ifUnchangedSince changeCount: Int, deleteAfterPosting id: PasteboardHistory.ID? = nil,
        in environment: Environment = AppEnvironment.current
    ) {
        DispatchQueue.main.async {
            guard environment.clipService.pasteboardChangeCount == changeCount,
                  self.postPasteCommand(environment.accessibilityService) else { return }
            if let id { environment.clipService.delete(id: id) }
        }
    }

    static func sendCommandV(_ accessibility: AccessibilityService) -> Bool {
        guard accessibility.isAccessibilityEnabled(isPrompt: false), CGPreflightPostEventAccess() else {
            accessibility.showAccessibilityAuthenticationAlert()
            return false
        }
        let vKeyCode = Sauce.shared.keyCode(for: .v, cocoaModifiers: .command)
        guard let source = CGEventSource(stateID: .combinedSessionState),
              let keyVDown = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: true),
              let keyVUp = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: false) else { return false }
        source.setLocalEventsFilterDuringSuppressionState([.permitLocalMouseEvents, .permitSystemDefinedEvents], state: .eventSuppressionStateSuppressionInterval)
        keyVDown.flags = .maskCommand
        keyVUp.flags = .maskCommand
        keyVDown.post(tap: .cgAnnotatedSessionEventTap)
        keyVUp.post(tap: .cgAnnotatedSessionEventTap)
        return true
    }
}
