import AppKit
import Sparkle
import Testing
@testable import CopyUp

@MainActor
struct UpdatePreferencesTests {
    @Test
    func showsVersionWithoutScheduledChecks() throws {
        let controller = CPYPreferencesWindowController()
        let content = try #require(controller.window?.contentView)
        let views = descendants(of: content)
        let version = try #require(Bundle.main.appVersion)
        #expect(views.contains { ($0 as? NSTextField)?.stringValue == "v\(version)" })
        #expect(!views.contains { $0.infoForBinding(.selectedTag)?[.observedKeyPath] as? String == "updateCheckInterval" })
        #expect(Bundle.main.object(forInfoDictionaryKey: "SUEnableAutomaticChecks") as? Bool == false)
        let button = try #require(views.compactMap { $0 as? NSButton }.first { $0.action == #selector(SPUUpdater.checkForUpdates) })
        #expect(button.isHidden)
        #expect(button.target is SPUUpdater)
    }

    @Test
    func distinguishesNoUpdateFromNetworkFailure() throws {
        let controller = CPYPreferencesWindowController()
        let content = try #require(controller.window?.contentView)
        let views = descendants(of: content)
        let labels = views.compactMap { $0 as? NSTextField }
        let button = try #require(views.compactMap { $0 as? NSButton }.first { $0.action == #selector(SPUUpdater.checkForUpdates) })
        let updater = try #require(button.target as? SPUUpdater)

        let noUpdate = NSError(domain: SUSparkleErrorDomain, code: Int(SUError.noUpdateError.rawValue))
        controller.updater(updater, didFinishUpdateCycleFor: .updateInformation, error: noUpdate)
        #expect(labels.contains { $0.stringValue == String(localized: "No updates available") })
        #expect(button.isHidden)

        controller.updater(updater, didFinishUpdateCycleFor: .updateInformation, error: URLError(.notConnectedToInternet))
        #expect(labels.contains { $0.stringValue == String(localized: "Unable to check for updates") })
        #expect(button.isHidden)
    }

    private func descendants(of view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants(of: $0) }
    }
}
