import AppKit
import KeyHolder
import Testing
#if APP_STORE
@testable import CopyUpStore
#else
@testable import CopyUp
#endif

@MainActor
struct PreferencesWindowTests {
    @Test
    func languagePickerStoresOnlyAnAppOverride() throws {
        let domain = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: domain))
        AppEnvironment.push(defaults: defaults)
        defer {
            AppEnvironment.popLast()
            defaults.removePersistentDomain(forName: domain)
        }

        let controller = CPYPreferencesWindowController()
        let content = try #require(controller.window?.contentView)
        let popups = descendants(of: content).compactMap { $0 as? NSPopUpButton }
        let picker = try #require(popups.first { $0.action == NSSelectorFromString("changeLanguage:") })
        let codes = picker.itemArray.compactMap { $0.representedObject as? String }
        #expect(Set(codes) == ["de", "en", "it", "ja", "pt-BR", "zh-Hans"])
        #expect(picker.item(at: 0)?.title == String(localized: "System Default"))
        for (index, code) in codes.enumerated() {
            picker.selectItem(at: index + 1)
            picker.sendAction(picker.action, to: picker.target)
            #expect(defaults.persistentDomain(forName: domain)?["AppleLanguages"] as? [String] == [code])
        }
        picker.selectItem(at: 0)
        picker.sendAction(picker.action, to: picker.target)
        #expect(defaults.persistentDomain(forName: domain)?["AppleLanguages"] == nil)
    }

    @Test
    func opensWithShortcutsAndMenuSettingsOnOnePage() throws {
        let domain = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: domain))
        CPYUtilities.registerUserDefaultKeys(in: defaults)
        let service = HotKeyService(defaults: defaults, register: { _ in true }, unregister: { _ in })
        service.setupDefaultHotKeys()
        AppEnvironment.push(hotKeyService: service, defaults: defaults)
        defer {
            AppEnvironment.popLast()
            defaults.removePersistentDomain(forName: domain)
        }

        let controller = CPYPreferencesWindowController()
        let window = try #require(controller.window)
        let content = try #require(window.contentView)
        content.layoutSubtreeIfNeeded()
        let views = descendants(of: content)
        let shortcuts = views.compactMap { $0 as? RecordView }
        #expect(shortcuts.count == 3)
        #expect(shortcuts.contains { $0.keyCombo == service.historyKeyCombo })
        #expect(shortcuts.contains { $0.keyCombo == service.snippetKeyCombo })
        for recorder in shortcuts {
            #expect(content.bounds.contains(recorder.convert(recorder.bounds, to: content)))
        }

        let checkboxes = views.compactMap { $0 as? NSButton }.filter { $0.infoForBinding(.value) != nil }
        let keys = [Constants.UserDefaults.loginItem, Constants.UserDefaults.showAlertBeforeClearHistory,
                    Constants.UserDefaults.addNumericKeyEquivalents]
        #expect(checkboxes.count == keys.count)
        for key in keys {
            let control = try #require(checkboxes.first {
                $0.infoForBinding(.value)?[.observedKeyPath] as? String == "values.\(key)"
            })
            let initial = defaults.bool(forKey: key)
            #expect((control.state == .on) == initial)
            control.performClick(nil)
            #expect(defaults.bool(forKey: key) != initial)
        }
    }

    private func descendants(of view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants(of: $0) }
    }
}
