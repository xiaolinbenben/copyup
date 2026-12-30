//
//  CPYPreferencesWindowController.swift
//
//  CopyUp
//  GitHub: https://github.com/xiaolinbenben/copyup
//  HP: https://copyup.beisi.tech
//
//  Created by Econa77 on 2016/02/25.
//
//  Copyright © 2015-2018 Clipy Project.
//

import Cocoa
import KeyHolder
import Magnet
#if !APP_STORE
import Sparkle
#endif

final class CPYPreferencesWindowController: NSWindowController, NSWindowDelegate {
    static let sharedController = CPYPreferencesWindowController()

    private let defaultsController = NSUserDefaultsController(defaults: AppEnvironment.current.defaults, initialValues: nil)
    private let languageKey = "AppleLanguages"
    private lazy var languageHint = label(String(localized: "Relaunch to apply"))
    private let historyShortcut = RecordView()
    private let favoritesShortcut = RecordView()
    private let clearShortcut = RecordView()

    #if !APP_STORE
    private lazy var updater = SPUUpdater(
        hostBundle: .main, applicationBundle: .main,
        userDriver: SPUStandardUserDriver(hostBundle: .main, delegate: nil), delegate: self
    )
    private lazy var updateStatus = label("")
    private lazy var updateButton = NSButton(title: String(localized: "Update"), target: updater, action: #selector(SPUUpdater.checkForUpdates))
    #endif

    init() {
        super.init(window: nil)

        var sections = [generalSection(), historySection(), shortcutsSection()]
        #if !APP_STORE
        sections.append(updatesSection())
        #endif
        let content = column(sections, spacing: 13, horizontalInset: 60)
        content.edgeInsets.top = 14
        content.edgeInsets.bottom = 20
        content.widthAnchor.constraint(greaterThanOrEqualToConstant: 480).isActive = true

        let window = NSWindow(contentRect: NSRect(origin: .zero, size: content.fittingSize),
                              styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = String(localized: "CopyUp - Settings")
        window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .aqua ? NSColor(white: 0.985, alpha: 1) : .windowBackgroundColor
        }
        window.contentView = content
        window.delegate = self
        window.center()
        self.window = window
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func showWindow(_ sender: Any?) {
        #if !APP_STORE
        checkForUpdatesOnOpen()
        #endif
        super.showWindow(sender)
        window?.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) {
        window?.makeFirstResponder(nil)
        NSApp.deactivate()
    }
}

// MARK: - Settings
private extension CPYPreferencesWindowController {
    func generalSection() -> NSView {
        section(String(localized: "General"), rows: [
            languageRow(),
            checkbox(String(localized: "Open at login"), key: Constants.UserDefaults.loginItem)
        ])
    }

    func languageRow() -> NSView {
        let picker = NSPopUpButton()
        picker.addItem(withTitle: String(localized: "System Default"))
        let languages = Bundle.main.localizations.filter { $0 != "Base" }.sorted()
        // The global AppleLanguages value is inherited even when no app override exists.
        let domain = Bundle.main.bundleIdentifier.flatMap { defaultsController.defaults.persistentDomain(forName: $0) }
        let saved = domain?[languageKey] as? [String]
        let selected = saved.flatMap { Bundle.preferredLocalizations(from: languages, forPreferences: $0).first }
        for code in languages {
            guard let name = Locale(identifier: code).localizedString(forIdentifier: code) else { continue }
            picker.addItem(withTitle: name)
            picker.lastItem?.representedObject = code
            if code == selected { picker.select(picker.lastItem) }
        }
        picker.target = self
        picker.action = #selector(changeLanguage)

        let language = row(String(localized: "Language"), picker)
        languageHint.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        languageHint.isHidden = true
        language.addView(languageHint, in: .leading)
        return language
    }

    @objc func changeLanguage(_ sender: NSPopUpButton) {
        let defaults = defaultsController.defaults
        if let code = sender.selectedItem?.representedObject as? String {
            defaults.set([code], forKey: languageKey)
        } else {
            defaults.removeObject(forKey: languageKey)
        }
        let preferences = defaults.stringArray(forKey: languageKey)
        let next = Bundle.preferredLocalizations(from: Bundle.main.localizations, forPreferences: preferences)
        languageHint.isHidden = next.first == Bundle.main.preferredLocalizations.first
    }

    func historySection() -> NSView {
        let limits: String
        if let history = Edition.historyLimit, let favorites = Edition.favoriteLimit {
            limits = String(localized: "Free edition · Up to \(history) history items and \(favorites) favorites")
        } else {
            limits = String(localized: "App Store edition · Unlimited history and favorites")
        }

        let order = NSPopUpButton()
        order.addItems(withTitles: [String(localized: "Date created"), String(localized: "Last used")])
        order.bind(.selectedIndex, to: defaultsController, withKeyPath: "values.\(Constants.UserDefaults.reorderClipsAfterPasting)")

        return section(String(localized: "Clipboard History"), rows: [
            label(limits),
            row(String(localized: "Sort history by"), order),
            checkbox(String(localized: "Confirm before clearing history"), key: Constants.UserDefaults.showAlertBeforeClearHistory)
        ])
    }

    func shortcutsSection() -> NSView {
        for recorder in [historyShortcut, favoritesShortcut, clearShortcut] {
            recorder.delegate = self
            recorder.clearButtonMode = .whenRecorded
            recorder.cornerRadius = 5
            recorder.borderWidth = 1
            recorder.borderColor = .separatorColor
            recorder.heightAnchor.constraint(equalToConstant: 24).isActive = true
        }
        loadShortcuts()
        return section(String(localized: "Shortcuts"), rows: [
            row(String(localized: "Open history"), historyShortcut),
            row(String(localized: "Open favorites"), favoritesShortcut),
            row(String(localized: "Clear History"), clearShortcut),
            checkbox(String(localized: "Paste with ⌘ + number in the menu"), key: Constants.UserDefaults.addNumericKeyEquivalents)
        ])
    }
}

#if !APP_STORE
// MARK: - Updates
extension CPYPreferencesWindowController: SPUUpdaterDelegate {
    private func updatesSection() -> NSView {
        updateButton.bind(.enabled, to: updater, withKeyPath: #keyPath(SPUUpdater.canCheckForUpdates))
        updateButton.isHidden = true
        updateStatus.lineBreakMode = .byTruncatingTail
        let row = NSStackView(views: [updateStatus])
        row.detachesHiddenViews = false
        row.addView(updateButton, in: .trailing)
        return section(String(localized: "Updates"), detail: Bundle.main.appVersion.map { "v\($0)" }, rows: [row])
    }

    private func checkForUpdatesOnOpen() {
        guard !updater.sessionInProgress else { return }
        showUpdateStatus(String(localized: "Checking for updates…"))
        do {
            if !updater.canCheckForUpdates {
                updater.clearFeedURLFromUserDefaults()
                // A saved Sparkle preference takes precedence over Info.plist.
                if updater.automaticallyChecksForUpdates {
                    updater.automaticallyChecksForUpdates = false
                }
                try updater.start()
            }
            updater.checkForUpdateInformation()
        } catch {
            showUpdateStatus(String(localized: "Unable to check for updates"))
        }
    }

    private func showUpdateStatus(_ message: String, canUpdate: Bool = false) {
        updateStatus.stringValue = message
        updateButton.isHidden = !canUpdate
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        showUpdateStatus(String(localized: "Version \(item.displayVersionString) is available"), canUpdate: true)
    }

    func updater(_ updater: SPUUpdater, userDidMake choice: SPUUserUpdateChoice, forUpdate item: SUAppcastItem, state: SPUUserUpdateState) {
        if choice == .skip {
            showUpdateStatus(String(localized: "No updates available"))
        }
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        guard let error = error as NSError? else { return }
        if error.domain == SUSparkleErrorDomain && error.code == SUError.noUpdateError.rawValue {
            showUpdateStatus(String(localized: "No updates available"))
        } else if updateCheck == .updateInformation {
            showUpdateStatus(String(localized: "Unable to check for updates"))
        }
    }
}
#endif

// MARK: - Layout
private extension CPYPreferencesWindowController {
    func column(_ views: [NSView], spacing: CGFloat, horizontalInset: CGFloat = 0) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        stack.edgeInsets = NSEdgeInsets(top: 0, left: horizontalInset, bottom: 0, right: horizontalInset)
        for view in views {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -2 * horizontalInset).isActive = true
        }
        return stack
    }

    func section(_ title: String, detail: String? = nil, rows: [NSView]) -> NSView {
        let heading = label(title)
        heading.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        let header = NSStackView(views: [heading])
        if let detail {
            header.addArrangedSubview(label(detail))
        }

        let section = column([header] + rows, spacing: 5)
        section.setCustomSpacing(8, after: header)
        return section
    }

    func checkbox(_ title: String, key: String) -> NSButton {
        let control = NSButton(checkboxWithTitle: title, target: nil, action: nil)
        control.bind(.value, to: defaultsController, withKeyPath: "values.\(key)")
        return control
    }

    func label(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: NSFont.systemFontSize)
        field.textColor = .secondaryLabelColor
        return field
    }

    func row(_ title: String, _ control: NSView) -> NSStackView {
        let row = NSStackView(views: [label(title)])
        control.widthAnchor.constraint(equalToConstant: 162).isActive = true
        control.setAccessibilityLabel(title)
        row.addView(control, in: .trailing)
        return row
    }
}

// MARK: - RecordViewDelegate
extension CPYPreferencesWindowController: RecordViewDelegate {
    private func loadShortcuts() {
        let service = AppEnvironment.current.hotKeyService
        historyShortcut.keyCombo = service.historyKeyCombo
        favoritesShortcut.keyCombo = service.snippetKeyCombo
        clearShortcut.keyCombo = service.clearHistoryKeyCombo
    }

    func recordViewShouldBeginRecording(_ recordView: RecordView) -> Bool { true }

    func recordView(_ recordView: RecordView, canRecordKeyCombo keyCombo: KeyCombo) -> Bool {
        guard AppEnvironment.current.hotKeyService.canRecord(keyCombo, replacing: recordView.keyCombo) else {
            NSSound.beep()
            return false
        }
        return true
    }

    func recordView(_ recordView: RecordView, didChangeKeyCombo keyCombo: KeyCombo?) {
        let service = AppEnvironment.current.hotKeyService
        let changed: Bool
        switch recordView {
        case historyShortcut:
            changed = service.change(with: .history, keyCombo: keyCombo)
        case favoritesShortcut:
            changed = service.change(with: .snippet, keyCombo: keyCombo)
        case clearShortcut:
            changed = service.changeClearHistoryKeyCombo(keyCombo)
        default: return
        }
        if !changed {
            loadShortcuts()
            NSSound.beep()
        }
    }

    func recordViewDidEndRecording(_ recordView: RecordView) {}
}
