//
//  HotKeyService.swift
//
//  CopyUp
//  GitHub: https://github.com/xiaolinbenben/copyup
//  HP: https://copyup.beisi.tech
//
//  Created by Econa77 on 2016/11/19.
//
//  Copyright © 2015-2018 Clipy Project.
//

import Cocoa
import Dependencies
import Foundation
import KeyHolder
import Magnet

final class HotKeyService: NSObject {
    // MARK: - Properties
    static var defaultKeyCombos: [String: Any] = {
        // HistoryMenu: Control + V
        // SnippetMenu: Control + B
        return [Constants.Menu.history: ["keyCode": 9, "modifiers": 4096],
                Constants.Menu.snippet: ["keyCode": 11, "modifiers": 4096]]
    }()

    private let defaults: UserDefaults
    private let register: (HotKey) -> Bool
    private let unregister: (String) -> Void
    private var active = [String: HotKey]()
    private let clearIdentifier = "ClearHistory"

    var historyKeyCombo: KeyCombo? { active[MenuType.history.rawValue]?.keyCombo }
    var snippetKeyCombo: KeyCombo? { active[MenuType.snippet.rawValue]?.keyCombo }
    var clearHistoryKeyCombo: KeyCombo? { active[clearIdentifier]?.keyCombo }

    init(defaults: UserDefaults = .standard,
         register: @escaping (HotKey) -> Bool = { $0.register() },
         unregister: @escaping (String) -> Void = { HotKeyCenter.shared.unregisterHotKey(with: $0) }) {
        self.defaults = defaults
        self.register = register
        self.unregister = unregister
        super.init()
    }

    @Dependency(\.snippetRepository)
    private var snippetRepository
}

// MARK: - Actions
extension HotKeyService {
    @objc func popupHistoryMenu() {
        AppEnvironment.current.menuManager.popUpMenu(.history)
    }

    @objc func popUpSnippetMenu() {
        AppEnvironment.current.menuManager.popUpMenu(.snippet)
    }

    @objc func popUpClearHistoryAlert() {
        guard let appDelegate = NSApp.delegate as? AppDelegate else { return }
        appDelegate.clearAllHistory()
    }
}

// MARK: - Setup
extension HotKeyService {
    func setupDefaultHotKeys() {
        // Migration new framework
        if !defaults.bool(forKey: Constants.HotKey.migrateNewKeyCombo) {
            migrationKeyCombos()
            defaults.set(true, forKey: Constants.HotKey.migrateNewKeyCombo)
        }
        unregister(Constants.Menu.clip)
        defaults.removeObject(forKey: Constants.HotKey.mainKeyCombo)
        let menus = savedMenuBindings
        for menu in menus {
            bind(menu.combo, to: menu.identifier, action: menu.action)
        }

        // Check saved shortcuts even if registration failed. A conflicting clear must never reactivate on restart.
        let clear = savedKeyCombo(forKey: Constants.HotKey.clearHistoryKeyCombo)
        if let clear, menus.contains(where: { $0.combo == clear }) {
            changeClearHistoryKeyCombo(nil)
        } else {
            bind(clear, to: clearIdentifier, action: #selector(popUpClearHistoryAlert))
        }
    }

    @discardableResult
    func change(with type: MenuType, keyCombo: KeyCombo?) -> Bool {
        guard bind(keyCombo, to: type.rawValue, action: type.hotKeySelector) else { return false }
        saveShortcut(keyCombo, forKey: type.userDefaultsKey)
        removeInactiveClearShortcut(matching: keyCombo)
        return true
    }

    @discardableResult
    func changeClearHistoryKeyCombo(_ keyCombo: KeyCombo?) -> Bool {
        if let keyCombo, savedMenuBindings.contains(where: { $0.combo == keyCombo }) { return false }
        guard bind(keyCombo, to: clearIdentifier, action: #selector(popUpClearHistoryAlert)) else { return false }
        saveShortcut(keyCombo, forKey: Constants.HotKey.clearHistoryKeyCombo)
        return true
    }

    func canRecord(_ keyCombo: KeyCombo, replacing current: KeyCombo?) -> Bool {
        keyCombo == current || !active.values.contains { $0.keyCombo == keyCombo }
    }

    private struct MenuBinding {
        let identifier: String
        let combo: KeyCombo?
        let action: Selector
    }

    private var savedMenuBindings: [MenuBinding] {
        var bindings = [MenuType.history, .snippet].map {
            MenuBinding(identifier: $0.rawValue, combo: savedKeyCombo(forKey: $0.userDefaultsKey), action: $0.hotKeySelector)
        }
        for (identifier, combo) in folderKeyCombos ?? [:] {
            bindings.append(MenuBinding(identifier: identifier, combo: combo, action: #selector(popupSnippetFolder(_:))))
        }
        return bindings
    }

    private func removeInactiveClearShortcut(matching combo: KeyCombo?) {
        guard let combo, clearHistoryKeyCombo == nil,
              savedKeyCombo(forKey: Constants.HotKey.clearHistoryKeyCombo) == combo else { return }
        defaults.removeObject(forKey: Constants.HotKey.clearHistoryKeyCombo)
    }

    private func savedKeyCombo(forKey key: String) -> KeyCombo? {
        loadShortcut(forKey: key) as? KeyCombo
    }

    // Magnet's KeyCombo supports NSCoding but not NSSecureCoding.
    private func loadShortcut(forKey key: String) -> Any? {
        guard let data = defaults.data(forKey: key),
              let decoder = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        decoder.requiresSecureCoding = false
        defer { decoder.finishDecoding() }
        return decoder.decodeObject(forKey: NSKeyedArchiveRootObjectKey)
    }

    private func saveShortcut(_ value: Any?, forKey key: String) {
        guard let value else {
            defaults.removeObject(forKey: key)
            return
        }
        let encoder = NSKeyedArchiver(requiringSecureCoding: false)
        encoder.encode(value, forKey: NSKeyedArchiveRootObjectKey)
        encoder.finishEncoding()
        defaults.set(encoder.encodedData, forKey: key)
    }
}

// MARK: - Register
private extension HotKeyService {
    @discardableResult
    func bind(_ keyCombo: KeyCombo?, to identifier: String, action: Selector) -> Bool {
        let previous = active[identifier]
        guard previous?.keyCombo != keyCombo else { return true }

        var replacement: HotKey?
        if let keyCombo {
            guard canRecord(keyCombo, replacing: previous?.keyCombo) else { return false }
            // A distinct Magnet ID lets us keep the previous shortcut until registration succeeds.
            let hotKey = HotKey(identifier: UUID().uuidString, keyCombo: keyCombo, actionQueue: .session) { [weak self] key in
                // Magnet also receives modifier taps while KeyHolder is recording them.
                guard !(NSApp.keyWindow?.firstResponder is RecordView) else { return }
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.active[identifier] === key else { return }
                    self.perform(action, with: identifier)
                }
            }
            guard register(hotKey) else { return false }
            replacement = hotKey
        }
        if let previous { unregister(previous.identifier) }
        active[identifier] = replacement
        return true
    }
}

// MARK: - Migration
private extension HotKeyService {
    /**
     *  Migration for changing the storage with v1.1.0
     *  Changed framework, PTHotKey to Magnet
     */
    func migrationKeyCombos() {
        guard let keyCombos = defaults.object(forKey: Constants.UserDefaults.hotKeys) as? [String: Any] else { return }

        // History menu
        if let (keyCode, modifiers) = parse(with: keyCombos, forKey: Constants.Menu.history) {
            if let keyCombo = KeyCombo(QWERTYKeyCode: keyCode, carbonModifiers: modifiers) {
                saveShortcut(keyCombo, forKey: Constants.HotKey.historyKeyCombo)
            }
        }
        // Snippet menu
        if let (keyCode, modifiers) = parse(with: keyCombos, forKey: Constants.Menu.snippet) {
            if let keyCombo = KeyCombo(QWERTYKeyCode: keyCode, carbonModifiers: modifiers) {
                saveShortcut(keyCombo, forKey: Constants.HotKey.snippetKeyCombo)
            }
        }
    }

    func parse(with keyCombos: [String: Any], forKey key: String) -> (Int, Int)? {
        guard let combos = keyCombos[key] as? [String: Any] else { return nil }
        guard let keyCode = combos["keyCode"] as? Int, let modifiers = combos["modifiers"] as? Int else { return nil }
        return (keyCode, modifiers)
    }
}

// MARK: - Snippet HotKey
extension HotKeyService {
    private var folderKeyCombos: [String: KeyCombo]? {
        get { loadShortcut(forKey: Constants.HotKey.folderKeyCombos) as? [String: KeyCombo] }
        set { saveShortcut(newValue, forKey: Constants.HotKey.folderKeyCombos) }
    }

    func snippetKeyCombo(forIdentifier identifier: String) -> KeyCombo? {
        active[identifier]?.keyCombo
    }

    @discardableResult
    func registerSnippetHotKey(with identifier: String, keyCombo: KeyCombo) -> Bool {
        guard bind(keyCombo, to: identifier, action: #selector(popupSnippetFolder(_:))) else { return false }
        var keyCombos = folderKeyCombos ?? [:]
        keyCombos[identifier] = keyCombo
        folderKeyCombos = keyCombos
        removeInactiveClearShortcut(matching: keyCombo)
        return true
    }

    func unregisterSnippetHotKey(with identifier: String) {
        bind(nil, to: identifier, action: #selector(popupSnippetFolder(_:)))
        var keyCombos = folderKeyCombos ?? [:]
        keyCombos.removeValue(forKey: identifier)
        folderKeyCombos = keyCombos
    }

    @objc func popupSnippetFolder(_ identifier: String) {
        guard let folderID = UUID(uuidString: identifier) else { return }
        guard let folderDetail = snippetRepository.fetchFolderDetail(id: SnippetFolder.ID(rawValue: folderID)) else {
            unregisterSnippetHotKey(with: identifier)
            return
        }
        guard folderDetail.folder.isEnabled else { return }
        AppEnvironment.current.menuManager.popUpSnippetFolder(folderDetail)
    }
}
