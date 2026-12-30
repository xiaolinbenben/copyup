import AppKit
import Dependencies
import DependenciesTestSupport
import Testing
#if APP_STORE
@testable import CopyUpStore
#else
@testable import CopyUp
#endif

@MainActor
@Suite(
    .dependencies { try $0.bootstrapDatabase() },
    .dependencies { $0.pasteboardHistoryRepository = PasteboardHistoryRepository() }
)
final class ClipServiceTests {
    @Dependency(\.pasteboardHistoryRepository) private var repository
    private let pasteboard = NSPasteboard.withUniqueName()
    private let defaultsName = UUID().uuidString
    private let environment: Environment
    private var historyIDs: [PasteboardHistory.ID] { repository.menuHistoryIDs(byLastUsed: true) }
    private var service: ClipService { environment.clipService }

    init() throws {
        let defaults = try #require(UserDefaults(suiteName: defaultsName))
        CPYUtilities.registerUserDefaultKeys(in: defaults)
        let excludedApp = try #require(CPYAppInfo(info: [
            "CFBundleIdentifier": "com.agilebits.onepassword7" as NSString,
            "CFBundleName": "1Password" as NSString
        ]))
        environment = Environment(
            clipService: ClipService(pasteboard: pasteboard),
            pasteService: PasteService { _ in true },
            excludeAppService: ExcludeAppService(applications: [excludedApp]),
            defaults: defaults
        )
    }

    deinit {
        pasteboard.releaseGlobally()
        environment.defaults.removePersistentDomain(forName: defaultsName)
    }

    @Test
    func clearSkipsPendingCopyAndRestartDoesNotRestoreIt() throws {
        try copy("saved")
        service.pollPasteboard(in: environment)
        #expect(!historyIDs.isEmpty)

        try copy("pending")
        service.clearAll()
        service.pollPasteboard(in: environment)
        #expect(historyIDs.isEmpty)
        #expect(pasteboard.string(forType: .string) == "pending")

        let restarted = ClipService(pasteboard: pasteboard)
        restarted.startMonitoring(on: .never())
        restarted.pollPasteboard(in: environment)
        #expect(historyIDs.isEmpty)

        try copy("pending")
        restarted.pollPasteboard(in: environment)
        #expect(!historyIDs.isEmpty)
    }

    @Test(arguments: [false, true])
    func deleteOnlyWinsConflictingModifiers(pasteAndDelete: Bool) async throws {
        let (id, content) = try savedHistory()
        environment.defaults.set(true, forKey: Constants.Beta.deleteHistory)
        environment.defaults.set(pasteAndDelete, forKey: Constants.Beta.pasteAndDeleteHistory)
        try copy("untouched")
        let count = pasteboard.changeCount
        let paste = PasteService { _ in
            Issue.record("Delete-only must never post a paste command")
            return false
        }

        paste.paste(id: id, content: content, modifiers: .command, in: environment)
        await waitForPasteCommand()
        #expect(historyIDs.isEmpty)
        #expect(pasteboard.changeCount == count)
        #expect(pasteboard.string(forType: .string) == "untouched")
    }

    @Test(arguments: [false, true])
    func pasteAndDeleteRequiresPostedCommand(posted: Bool) async throws {
        let (id, content) = try savedHistory()
        environment.defaults.set(true, forKey: Constants.Beta.pasteAndDeleteHistory)
        var attempted = false
        let paste = PasteService { _ in
            attempted = true
            return posted
        }
        try copy("pending")
        paste.paste(id: id, content: content, modifiers: .command, in: environment)
        #expect(!historyIDs.isEmpty)
        await waitForPasteCommand()
        #expect(attempted)
        service.pollPasteboard(in: environment)
        #expect(historyIDs.isEmpty == posted)
        #expect(pasteboard.string(forType: .string) == "saved")

        try copy("next")
        service.pollPasteboard(in: environment)
        #expect(!historyIDs.isEmpty)
    }

    @Test
    func selectingHistoryPastesEvenIfPreviouslyDisabled() async throws {
        let (id, content) = try savedHistory()
        environment.defaults.set(false, forKey: "kCPYPrefInputPasteCommandKey")
        var commands = 0
        let paste = PasteService { _ in
            commands += 1
            return true
        }
        paste.paste(id: id, content: content, modifiers: [], in: environment)
        await waitForPasteCommand()
        #expect(commands == 1)
        #expect(pasteboard.string(forType: .string) == "saved")
    }

    @Test
    func replacedClipboardKeepsHistory() async throws {
        let (id, content) = try savedHistory()
        environment.defaults.set(true, forKey: Constants.Beta.pasteAndDeleteHistory)
        let paste = PasteService { _ in
            Issue.record("Must not paste after the clipboard is replaced")
            return false
        }
        paste.paste(id: id, content: content, modifiers: .command, in: environment)
        try copy("replacement")
        await waitForPasteCommand()
        #expect(repository.fetchContent(id: id) == content)
        #expect(pasteboard.string(forType: .string) == "replacement")
    }

    @Test
    func failedWriteDoesNotSchedulePasteOrRecordPartialContent() throws {
        let (id, content) = try savedHistory()
        let changeCount = service.writeWithoutRecording { pasteboard in
            pasteboard.clearContents()
            pasteboard.setString("partial", forType: .string)
            return false
        }
        #expect(changeCount == nil)
        service.pollPasteboard(in: environment)
        #expect(historyIDs == [id])
        #expect(repository.fetchContent(id: id) == content)
    }

    @Test
    func plainTextSelectionMovesTheOriginalRowWithoutRecordingAnotherCopy() throws {
        environment.defaults.set(false, forKey: Constants.UserDefaults.overwriteSameHistory)
        let content = try #require(PasteboardContent(assets: [
            .init(type: .string, data: Data("First".utf8)),
            .init(type: .rtf, data: Data("formatting".utf8))
        ]))
        let id = PasteboardHistory.ID(rawValue: UUID().uuidString)
        repository.save(id: id, content: content, updateAt: 1)
        try copy("Second")
        service.pollPasteboard(in: environment)
        let created = repository.menuHistoryIDs(byLastUsed: false)
        #expect(created.count == 2)
        #expect(created.last == id)

        environment.pasteService.paste(id: id, content: content, modifiers: .command, in: environment)
        #expect(historyIDs.first == id)
        #expect(pasteboard.string(forType: .string) == "First")
        #expect(pasteboard.data(forType: .rtf) == nil)
        service.pollPasteboard(in: environment)
        #expect(repository.menuHistoryIDs(byLastUsed: false) == created)
        #expect(repository.fetchContent(id: id) == content)
    }

    @Test
    func ignoringRepeatedCopiesWorksWithOverwriteDisabled() throws {
        environment.defaults.set(false, forKey: Constants.UserDefaults.overwriteSameHistory)
        environment.defaults.set(false, forKey: Constants.UserDefaults.copySameHistory)
        for item in ["A", "B", "A"] {
            try copy(item)
            service.pollPasteboard(in: environment)
        }
        let ids = historyIDs
        #expect(ids.compactMap { repository.fetchHistory(id: $0)?.title } == ["B", "A"])
    }

    @Test
    func mixedImagesAndTextSurviveHistoryAndPasteAsSeparateItems() throws {
        let image = NSImage.create(with: .red, size: NSSize(width: 4, height: 4))
        let bitmap = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        let jpeg = try #require(bitmap.representation(using: .jpeg, properties: [:]))
        let first = NSPasteboardItem()
        first.setData(jpeg, forType: .jpeg)
        first.setData(png, forType: .png)
        let second = NSPasteboardItem()
        second.setString("caption", forType: .string)
        let third = NSPasteboardItem()
        third.setData(jpeg, forType: .jpeg)
        pasteboard.clearContents()
        try #require(pasteboard.writeObjects([first, second, third]))

        service.pollPasteboard(in: environment)
        let id = try #require(historyIDs.first)
        let saved = try #require(repository.fetchContent(id: id))
        #expect(saved.assets.filter { $0.type == .jpeg }.map(\.itemIndex) == [2])
        #expect(saved.assets.filter { $0.type == .png }.map(\.itemIndex) == [0])
        environment.pasteService.paste(id: id, content: saved, modifiers: [], in: environment)
        let items = try #require(pasteboard.pasteboardItems)
        try #require(items.count == 3)
        #expect(items[0].data(forType: .png) == png)
        #expect(items[0].data(forType: .jpeg) == nil)
        #expect(items[1].string(forType: .string) == "caption")
        #expect(items[2].data(forType: .jpeg) == jpeg)
    }

    @Test
    func filteredItemsDoNotShiftFormatsOntoAnotherItem() throws {
        environment.defaults.set(["String": true, "PDF": true], forKey: Constants.UserDefaults.storeTypes)
        let skipped = NSPasteboardItem()
        skipped.setData(Data("disabled".utf8), forType: .rtf)
        let second = NSPasteboardItem()
        second.setString("first retained", forType: .string)
        let third = NSPasteboardItem()
        third.setData(Data("document".utf8), forType: .pdf)
        pasteboard.clearContents()
        try #require(pasteboard.writeObjects([skipped, second, third]))

        service.pollPasteboard(in: environment)
        let id = try #require(historyIDs.first)
        let saved = try #require(repository.fetchContent(id: id))
        #expect(saved.pasteboardItems.map(\.types) == [[.string], [.pdf]])
    }

    @Test
    func concealedCopiesAreIgnoredUnlessExplicitlyEnabled() throws {
        try copy("private", marker: .concealed)
        service.pollPasteboard(in: environment)
        #expect(historyIDs.isEmpty)

        environment.defaults.set(false, forKey: Constants.UserDefaults.ignoreConcealedPasteboardType)
        CPYUtilities.registerUserDefaultKeys(in: environment.defaults)
        try copy("allowed", marker: .concealed)
        service.pollPasteboard(in: environment)
        #expect(!historyIDs.isEmpty)
    }

    @Test(arguments: [NSPasteboard.PasteboardType.concealed, .transient, .init("com.agilebits.onepassword")])
    func markerOnLaterItemProtectsTheWholeCopy(_ marker: NSPasteboard.PasteboardType) throws {
        let first = NSPasteboardItem()
        let second = NSPasteboardItem()
        first.setString("ordinary", forType: .string)
        second.setString("private", forType: .string)
        second.setData(Data(), forType: marker)
        pasteboard.clearContents()
        try #require(pasteboard.writeObjects([first, second]))

        service.pollPasteboard(in: environment)
        #expect(historyIDs.isEmpty)
    }

    @Test
    func restoresExcludedApplicationsFromSavedArchive() throws {
        let excluded = try #require(CPYAppInfo(info: [
            "CFBundleIdentifier": "test.private" as NSString,
            "CFBundleName": "Private" as NSString
        ]))
        let data = try NSKeyedArchiver.archivedData(withRootObject: [excluded], requiringSecureCoding: false)
        environment.defaults.set(data, forKey: Constants.UserDefaults.excludeApplications)

        let restored = AppEnvironment.fromStorage(defaults: environment.defaults).excludeAppService
        restored.activateApplication(identifier: excluded.identifier, pasteboard: pasteboard)
        #expect(restored.frontProcessIsExcludedApplication())
        restored.activateApplication(identifier: "test.editor", pasteboard: pasteboard)
        #expect(!restored.frontProcessIsExcludedApplication())
    }

    @Test
    func switchingAwayFromExcludedAppBeforePollSkipsOnlyItsCopy() throws {
        let exclusions = environment.excludeAppService
        exclusions.activateApplication(identifier: "com.agilebits.onepassword7", pasteboard: pasteboard)
        try copy("private")
        exclusions.activateApplication(identifier: "test.editor", pasteboard: pasteboard)
        exclusions.activateApplication(identifier: "test.browser", pasteboard: pasteboard)
        service.pollPasteboard(in: environment)
        #expect(historyIDs.isEmpty)

        try copy("ordinary")
        service.pollPasteboard(in: environment)
        #expect(!historyIDs.isEmpty)
    }

    @Test
    func newCopyAfterSwitchingAppsIsSavedEvenBeforeTheFirstPoll() throws {
        let exclusions = environment.excludeAppService
        exclusions.activateApplication(identifier: "com.agilebits.onepassword7", pasteboard: pasteboard)
        try copy("private")
        exclusions.activateApplication(identifier: "test.editor", pasteboard: pasteboard)
        try copy("ordinary")

        service.pollPasteboard(in: environment)
        let titles = historyIDs.map { repository.fetchHistory(id: $0)?.title }
        #expect(titles == ["ordinary"])
    }

    @Test
    func excludedAppBlocksScreenshotsAndMarkedBackgroundCopies() throws {
        let exclusions = environment.excludeAppService
        exclusions.activateApplication(identifier: "com.agilebits.onepassword7", pasteboard: pasteboard)
        service.create(with: NSImage.create(with: .blue, size: NSSize(width: 4, height: 4)), in: environment)
        try copy("private")
        service.pollPasteboard(in: environment)
        #expect(historyIDs.isEmpty)

        exclusions.activateApplication(identifier: "test.editor", pasteboard: pasteboard)
        try copy("background", marker: .init("com.agilebits.onepassword"))
        service.pollPasteboard(in: environment)
        #expect(historyIDs.isEmpty)
    }

    private func savedHistory() throws -> (PasteboardHistory.ID, PasteboardContent) {
        try copy("saved")
        service.pollPasteboard(in: environment)
        let id = try #require(historyIDs.first)
        return (id, try #require(repository.fetchContent(id: id)))
    }

    private func waitForPasteCommand() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
    }

    private func copy(_ text: String, marker: NSPasteboard.PasteboardType? = nil) throws {
        pasteboard.clearContents()
        try #require(pasteboard.setString(text, forType: .string))
        if let marker {
            try #require(pasteboard.setData(Data(), forType: marker))
        }
    }
}
