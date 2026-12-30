import Carbon
import Foundation
import Magnet
import Testing
@testable import CopyUp

@Suite(.serialized)
final class HotKeyServiceTests {
    private let domain: String
    private let defaults: UserDefaults
    private let service: HotKeyService

    init() throws {
        let domain = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: domain))
        self.domain = domain
        self.defaults = defaults
        service = HotKeyService(defaults: defaults, register: { _ in true }, unregister: { _ in })
    }

    deinit {
        defaults.removePersistentDomain(forName: domain)
    }

    @Test
    func migrateDefaultSettings() throws {
        #expect(service.historyKeyCombo == nil)
        #expect(service.snippetKeyCombo == nil)

        defaults.set(HotKeyService.defaultKeyCombos, forKey: Constants.UserDefaults.hotKeys)
        #expect(defaults.bool(forKey: Constants.HotKey.migrateNewKeyCombo) == false)
        service.setupDefaultHotKeys()
        #expect(defaults.bool(forKey: Constants.HotKey.migrateNewKeyCombo) == true)

        #expect(defaults.object(forKey: Constants.HotKey.mainKeyCombo) == nil)

        let historyKeyCombo = try #require(service.historyKeyCombo)
        #expect(historyKeyCombo.QWERTYKeyCode == 9)
        #expect(historyKeyCombo.modifiers == controlKey)
        #expect(historyKeyCombo.doubledModifiers == false)
        #expect(historyKeyCombo.keyEquivalent.uppercased() == "V")

        let snippetKeyCombo = try #require(service.snippetKeyCombo)
        #expect(snippetKeyCombo.QWERTYKeyCode == 11)
        #expect(snippetKeyCombo.modifiers == controlKey)
        #expect(snippetKeyCombo.doubledModifiers == false)
        #expect(snippetKeyCombo.keyEquivalent.uppercased() == "B")
    }

    @Test
    func migrateCustomizeSettings() throws {
        #expect(service.historyKeyCombo == nil)
        #expect(service.snippetKeyCombo == nil)

        let defaultKeyCombos: [String: Any] = [Constants.Menu.clip: ["keyCode": 0, "modifiers": 4352],
                                               Constants.Menu.history: ["keyCode": 9, "modifiers": 768],
                                               Constants.Menu.snippet: ["keyCode": 11, "modifiers": 4352]]
        defaults.set(defaultKeyCombos, forKey: Constants.UserDefaults.hotKeys)

        #expect(defaults.bool(forKey: Constants.HotKey.migrateNewKeyCombo) == false)
        service.setupDefaultHotKeys()
        #expect(defaults.bool(forKey: Constants.HotKey.migrateNewKeyCombo) == true)

        #expect(defaults.object(forKey: Constants.HotKey.mainKeyCombo) == nil)

        let historyKeyCombo = try #require(service.historyKeyCombo)
        #expect(historyKeyCombo.QWERTYKeyCode == 9)
        #expect(historyKeyCombo.modifiers == 768)
        #expect(historyKeyCombo.doubledModifiers == false)
        #expect(historyKeyCombo.keyEquivalent.uppercased() == "V")

        let snippetKeyCombo = try #require(service.snippetKeyCombo)
        #expect(snippetKeyCombo.QWERTYKeyCode == 11)
        #expect(snippetKeyCombo.modifiers == 4352)
        #expect(snippetKeyCombo.doubledModifiers == false)
        #expect(snippetKeyCombo.keyEquivalent.uppercased() == "B")
    }

    @Test
    func saveKeyCombos() throws {
        defaults.set(true, forKey: Constants.HotKey.migrateNewKeyCombo)

        #expect(service.historyKeyCombo == nil)
        #expect(service.snippetKeyCombo == nil)

        #expect(defaults.savedCombo(forKey: Constants.HotKey.historyKeyCombo) == nil)
        #expect(defaults.savedCombo(forKey: Constants.HotKey.snippetKeyCombo) == nil)

        service.setupDefaultHotKeys()
        #expect(service.historyKeyCombo == nil)
        #expect(service.snippetKeyCombo == nil)

        let historyKeyCombo = try #require(KeyCombo(doubledCocoaModifiers: .command))
        let snippetKeyCombo = try #require(KeyCombo(QWERTYKeyCode: 0, cocoaModifiers: .shift))

        service.change(with: .history, keyCombo: historyKeyCombo)
        service.change(with: .snippet, keyCombo: snippetKeyCombo)

        let savedHistoryKeyCombo = try #require(defaults.savedCombo(forKey: Constants.HotKey.historyKeyCombo))
        let savedSnippetKeyCombo = try #require(defaults.savedCombo(forKey: Constants.HotKey.snippetKeyCombo))

        #expect(savedHistoryKeyCombo.QWERTYKeyCode == 0)
        #expect(savedHistoryKeyCombo.modifiers == cmdKey)
        #expect(savedHistoryKeyCombo.doubledModifiers == true)
        #expect(savedHistoryKeyCombo.keyEquivalent.uppercased() == "")

        #expect(savedSnippetKeyCombo.QWERTYKeyCode == 0)
        #expect(savedSnippetKeyCombo.modifiers == shiftKey)
        #expect(savedSnippetKeyCombo.doubledModifiers == false)
        #expect(savedSnippetKeyCombo.keyEquivalent.uppercased() == "A")

        service.change(with: .history, keyCombo: nil)
        #expect(service.historyKeyCombo == nil)
        #expect(defaults.object(forKey: Constants.HotKey.historyKeyCombo) == nil)
    }

    @Test
    func unarchiveSavedKeyCombos() throws {
        defaults.set(true, forKey: Constants.HotKey.migrateNewKeyCombo)

        let mainKeyCombo = try #require(KeyCombo(QWERTYKeyCode: 9, carbonModifiers: 768))
        let historyKeyCombo = try #require(KeyCombo(doubledCocoaModifiers: .command))
        let snippetKeyCombo = try #require(KeyCombo(QWERTYKeyCode: 0, cocoaModifiers: .shift))
        let folderID = UUID().uuidString
        let folderCombo = try #require(KeyCombo(QWERTYKeyCode: 11, cocoaModifiers: .control))
        let folderData = try NSKeyedArchiver.archivedData(withRootObject: [folderID: folderCombo], requiringSecureCoding: false)

        defaults.set(folderData, forKey: Constants.HotKey.folderKeyCombos)
        try defaults.setArchiveData(mainKeyCombo, forKey: Constants.HotKey.mainKeyCombo)
        try defaults.setArchiveData(historyKeyCombo, forKey: Constants.HotKey.historyKeyCombo)
        try defaults.setArchiveData(snippetKeyCombo, forKey: Constants.HotKey.snippetKeyCombo)

        #expect(service.historyKeyCombo == nil)
        #expect(service.snippetKeyCombo == nil)

        service.setupDefaultHotKeys()

        #expect(defaults.object(forKey: Constants.HotKey.mainKeyCombo) == nil)
        #expect(service.canRecord(mainKeyCombo, replacing: nil))
        #expect(service.snippetKeyCombo(forIdentifier: folderID) == folderCombo)

        let savedHistoryKeyCombo = try #require(service.historyKeyCombo)
        #expect(savedHistoryKeyCombo.QWERTYKeyCode == 0)
        #expect(savedHistoryKeyCombo.modifiers == cmdKey)
        #expect(savedHistoryKeyCombo.doubledModifiers == true)
        #expect(savedHistoryKeyCombo.keyEquivalent.uppercased() == "")

        let savedSnippetKeyCombo = try #require(service.snippetKeyCombo)
        #expect(savedSnippetKeyCombo.QWERTYKeyCode == 0)
        #expect(savedSnippetKeyCombo.modifiers == shiftKey)
        #expect(savedSnippetKeyCombo.doubledModifiers == false)
        #expect(savedSnippetKeyCombo.keyEquivalent.uppercased() == "A")
    }

    @Test
    func defaultKeyCombos() {
        let keyCombos = HotKeyService.defaultKeyCombos
        let historyCombos = keyCombos[Constants.Menu.history] as? [String: Int]
        let snippetCombos = keyCombos[Constants.Menu.snippet] as? [String: Int]

        #expect(keyCombos[Constants.Menu.clip] == nil)

        #expect(historyCombos?["keyCode"] == 9)
        #expect(historyCombos?["modifiers"] == controlKey)

        #expect(snippetCombos?["keyCode"] == 11)
        #expect(snippetCombos?["modifiers"] == controlKey)
    }

    @Test
    func addAndRemoveClearHistoryHotkey() throws {
        #expect(service.clearHistoryKeyCombo == nil)

        let keyCombo = try #require(KeyCombo(QWERTYKeyCode: 10, carbonModifiers: cmdKey))
        service.changeClearHistoryKeyCombo(keyCombo)

        #expect(service.clearHistoryKeyCombo != nil)
        #expect(service.clearHistoryKeyCombo == keyCombo)

        #expect(defaults.savedCombo(forKey: Constants.HotKey.clearHistoryKeyCombo) == keyCombo)

        service.changeClearHistoryKeyCombo(nil)
        #expect(service.clearHistoryKeyCombo == nil)
        #expect(defaults.object(forKey: Constants.HotKey.clearHistoryKeyCombo) == nil)
    }

    @Test(arguments: [true, false])
    func rejectsDuplicateShortcutAcrossActions(doubleTap: Bool) throws {
        let combo = try #require(doubleTap ? KeyCombo(doubledCocoaModifiers: .command) : KeyCombo(QWERTYKeyCode: 9, carbonModifiers: controlKey))
        let folder = UUID().uuidString
        #expect(service.change(with: .history, keyCombo: combo))
        #expect(service.canRecord(combo, replacing: combo))
        #expect(!service.canRecord(combo, replacing: nil))
        #expect(!service.changeClearHistoryKeyCombo(combo))
        #expect(!service.change(with: .snippet, keyCombo: combo))
        #expect(!service.registerSnippetHotKey(with: folder, keyCombo: combo))
        #expect(defaults.object(forKey: Constants.HotKey.clearHistoryKeyCombo) == nil)
        #expect(service.clearHistoryKeyCombo == nil)

        service.change(with: .history, keyCombo: nil)
        #expect(service.registerSnippetHotKey(with: folder, keyCombo: combo))
        #expect(!service.changeClearHistoryKeyCombo(combo))
        service.unregisterSnippetHotKey(with: folder)
        #expect(service.changeClearHistoryKeyCombo(combo))
        #expect(!service.change(with: .history, keyCombo: combo))
    }

    @Test
    func conflictingClearDoesNotReturnAfterHistoryShortcutChangesAndAppRestarts() throws {
        let combo = try #require(KeyCombo(doubledCocoaModifiers: .option))
        defaults.set(true, forKey: Constants.HotKey.migrateNewKeyCombo)
        try defaults.setArchiveData(combo, forKey: Constants.HotKey.historyKeyCombo)
        try defaults.setArchiveData(combo, forKey: Constants.HotKey.clearHistoryKeyCombo)

        service.setupDefaultHotKeys()

        #expect(service.historyKeyCombo == combo)
        #expect(service.clearHistoryKeyCombo == nil)
        #expect(defaults.savedCombo(forKey: Constants.HotKey.historyKeyCombo) == combo)
        #expect(defaults.object(forKey: Constants.HotKey.clearHistoryKeyCombo) == nil)

        let replacement = try #require(KeyCombo(doubledCocoaModifiers: .command))
        #expect(service.change(with: .history, keyCombo: replacement))
        let restarted = HotKeyService(defaults: defaults, register: { _ in true }, unregister: { _ in })
        restarted.setupDefaultHotKeys()
        #expect(restarted.historyKeyCombo == replacement)
        #expect(restarted.clearHistoryKeyCombo == nil)
    }

    @Test
    func savedFolderShortcutTakesPriorityEvenWhenRegistrationFails() throws {
        let combo = try #require(KeyCombo(QWERTYKeyCode: 9, carbonModifiers: controlKey))
        let folder = UUID().uuidString
        defaults.set(true, forKey: Constants.HotKey.migrateNewKeyCombo)
        #expect(service.registerSnippetHotKey(with: folder, keyCombo: combo))
        try defaults.setArchiveData(combo, forKey: Constants.HotKey.clearHistoryKeyCombo)

        let blocked = HotKeyService(defaults: defaults, register: { _ in false }, unregister: { _ in })
        blocked.setupDefaultHotKeys()
        #expect(blocked.snippetKeyCombo(forIdentifier: folder) == nil)
        #expect(defaults.object(forKey: Constants.HotKey.clearHistoryKeyCombo) == nil)

        let restarted = HotKeyService(defaults: defaults, register: { _ in true }, unregister: { _ in })
        restarted.setupDefaultHotKeys()
        #expect(restarted.snippetKeyCombo(forIdentifier: folder) == combo)
        #expect(restarted.clearHistoryKeyCombo == nil)
    }

    @Test
    func temporaryRegistrationFailurePreservesNonconflictingClearShortcut() throws {
        let combo = try #require(KeyCombo(QWERTYKeyCode: 11, carbonModifiers: controlKey))
        defaults.set(true, forKey: Constants.HotKey.migrateNewKeyCombo)
        try defaults.setArchiveData(combo, forKey: Constants.HotKey.clearHistoryKeyCombo)

        let blocked = HotKeyService(defaults: defaults, register: { _ in false }, unregister: { _ in })
        blocked.setupDefaultHotKeys()
        #expect(blocked.clearHistoryKeyCombo == nil)
        #expect(defaults.savedCombo(forKey: Constants.HotKey.clearHistoryKeyCombo) == combo)

        service.setupDefaultHotKeys()
        #expect(service.clearHistoryKeyCombo == combo)
    }

    @Test
    func clearCannotTakeOverSavedMenuShortcutsAfterTheyBecomeAvailable() throws {
        let history = try #require(KeyCombo(QWERTYKeyCode: 9, carbonModifiers: controlKey))
        let snippets = try #require(KeyCombo(QWERTYKeyCode: 11, carbonModifiers: controlKey))
        let folder = try #require(KeyCombo(QWERTYKeyCode: 0, carbonModifiers: controlKey))
        let clear = try #require(KeyCombo(doubledCocoaModifiers: .option))
        defaults.set(true, forKey: Constants.HotKey.migrateNewKeyCombo)
        #expect(service.change(with: .history, keyCombo: history))
        #expect(service.change(with: .snippet, keyCombo: snippets))
        #expect(service.registerSnippetHotKey(with: UUID().uuidString, keyCombo: folder))
        #expect(service.changeClearHistoryKeyCombo(clear))

        var available = false
        let restarted = HotKeyService(defaults: defaults, register: { available || $0.keyCombo == clear }, unregister: { _ in })
        restarted.setupDefaultHotKeys()
        available = true
        for combo in [history, snippets, folder] {
            #expect(!restarted.changeClearHistoryKeyCombo(combo))
            #expect(restarted.clearHistoryKeyCombo == clear)
            #expect(defaults.savedCombo(forKey: Constants.HotKey.clearHistoryKeyCombo) == clear)
        }
    }

    @Test(arguments: [true, false])
    func onlySuccessfulReassignmentRemovesInactiveClearShortcut(toFolder: Bool) throws {
        let combo = try #require(KeyCombo(QWERTYKeyCode: 9, carbonModifiers: controlKey))
        defaults.set(true, forKey: Constants.HotKey.migrateNewKeyCombo)
        try defaults.setArchiveData(combo, forKey: Constants.HotKey.clearHistoryKeyCombo)
        var available = false
        let current = HotKeyService(defaults: defaults, register: { _ in available }, unregister: { _ in })
        current.setupDefaultHotKeys()
        let folder = UUID().uuidString
        func reassign() -> Bool {
            toFolder ? current.registerSnippetHotKey(with: folder, keyCombo: combo) : current.change(with: .history, keyCombo: combo)
        }
        #expect(!reassign())
        #expect(defaults.savedCombo(forKey: Constants.HotKey.clearHistoryKeyCombo) == combo)
        available = true
        #expect(reassign())
        #expect(defaults.object(forKey: Constants.HotKey.clearHistoryKeyCombo) == nil)

        if toFolder {
            current.unregisterSnippetHotKey(with: folder)
        } else {
            #expect(current.change(with: .history, keyCombo: nil))
        }
        service.setupDefaultHotKeys()
        #expect(service.clearHistoryKeyCombo == nil)
    }

    @Test
    func registrationFailurePreservesActiveAndSavedShortcut() throws {
        let original = try #require(KeyCombo(QWERTYKeyCode: 9, carbonModifiers: controlKey))
        let unavailable = try #require(KeyCombo(QWERTYKeyCode: 11, carbonModifiers: controlKey))
        var registered: [String: KeyCombo] = [:]
        let service = HotKeyService(defaults: defaults, register: { key in
            guard key.keyCombo != unavailable else { return false }
            registered[key.identifier] = key.keyCombo
            return true
        }, unregister: { registered[$0] = nil })

        #expect(service.change(with: .history, keyCombo: original))
        #expect(!service.change(with: .history, keyCombo: unavailable))
        #expect(service.historyKeyCombo == original)
        #expect(Array(registered.values) == [original])
        #expect(defaults.savedCombo(forKey: Constants.HotKey.historyKeyCombo) == original)
    }
}

private extension UserDefaults {
    func setArchiveData(_ combo: KeyCombo, forKey key: String) throws {
        let data = try NSKeyedArchiver.archivedData(withRootObject: combo, requiringSecureCoding: false)
        set(data, forKey: key)
    }

    func savedCombo(forKey key: String) -> KeyCombo? {
        guard let data = data(forKey: key),
              let decoder = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        decoder.requiresSecureCoding = false
        defer { decoder.finishDecoding() }
        return decoder.decodeObject(forKey: NSKeyedArchiveRootObjectKey) as? KeyCombo
    }
}
