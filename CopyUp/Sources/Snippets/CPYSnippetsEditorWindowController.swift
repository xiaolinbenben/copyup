//
//  CPYSnippetsEditorWindowController.swift
//
//  CopyUp
//  GitHub: https://github.com/xiaolinbenben/copyup
//  HP: https://copyup.beisi.tech
//
//  Created by Econa77 on 2016/05/18.
//
//  Copyright © 2015-2018 Clipy Project.
//

import Cocoa
import Combine
import Dependencies
import KeyHolder
import Magnet
import UniformTypeIdentifiers

final class CPYSnippetsEditorWindowController: NSWindowController {

    // MARK: - Properties
    static let sharedController = CPYSnippetsEditorWindowController(windowNibName: "CPYSnippetsEditorWindowController")
    @IBOutlet private weak var splitView: CPYSplitView!
    @IBOutlet private weak var folderSettingView: NSView!
    @IBOutlet private weak var folderTitleTextField: NSTextField!
    @IBOutlet private weak var folderShortcutRecordView: RecordView! {
        didSet {
            folderShortcutRecordView.delegate = self
        }
    }
    @IBOutlet private var textView: CPYPlaceHolderTextView! {
        didSet {
            textView.font = NSFont.systemFont(ofSize: 14)
            textView.isAutomaticQuoteSubstitutionEnabled = false
            textView.enabledTextCheckingTypes = 0
            textView.isRichText = false
            textView.placeHolderText = String(localized: "Please fill in the contents of the snippet")
        }
    }
    @IBOutlet private weak var outlineView: NSOutlineView! {
        didSet {
            // Enable Drag and Drop
            outlineView.registerForDraggedTypes([NSPasteboard.PasteboardType(rawValue: Constants.Common.draggedDataType)])
        }
    }

    @Dependency(\.snippetRepository)
    private var snippetRepository
    private var folders = [EditorSnippetFolder]()
    private var folderObservation: AnyCancellable?
    private var isSynchronizing = false
    private var refreshAfterEditing = false
    private let imagePreview = NSImageView()
    private var selectedFolder: EditorSnippetFolder? {
        guard let item = outlineView.item(atRow: outlineView.selectedRow) else { return nil }
        return item as? EditorSnippetFolder ?? outlineView.parent(forItem: item) as? EditorSnippetFolder
    }

    // MARK: - Window Life Cycle
    override func windowDidLoad() {
        super.windowDidLoad()
        // Temporarily disable Dark Mode until this window is migrated to SwiftUI.
        self.window?.appearance = NSAppearance(named: .aqua)
        self.window?.backgroundColor = NSColor(white: 0.99, alpha: 1)
        self.window?.titlebarAppearsTransparent = true
        if let scrollView = textView.enclosingScrollView, let container = scrollView.superview {
            imagePreview.translatesAutoresizingMaskIntoConstraints = false
            imagePreview.imageScaling = .scaleProportionallyDown
            container.addSubview(imagePreview)
            NSLayoutConstraint.activate([
                imagePreview.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
                imagePreview.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
                imagePreview.topAnchor.constraint(equalTo: scrollView.topAnchor),
                imagePreview.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor)
            ])
        }
    }

    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        window?.orderFrontRegardless()
        observeFolders()
    }

    func observeFolders() {
        guard folderObservation == nil else { return }
        synchronizeFolders()
        folderObservation = snippetRepository.observeFolderDetails()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] details in
                guard let self, !self.matchesStructure(details) else { return }
                self.synchronizeFolders()
            }
    }

    private func matchesStructure(_ details: [SnippetFolderDetail]) -> Bool {
        folders.elementsEqual(details) { folder, detail in
            folder.id == detail.folder.id && folder.snippets.elementsEqual(detail.snippets) { $0.id == $1.id }
        }
    }

    private func synchronizeFolders() {
        guard outlineView.editedRow < 0 else {
            refreshAfterEditing = true
            return
        }
        // Folder and snippet notifications can arrive separately. Read one consistent snapshot.
        let details: [SnippetFolderDetail]
        do {
            details = try snippetRepository.fetchFolderDetails()
        } catch {
            NSAlert(error: error).runModal()
            return
        }
        guard folderObservation == nil || !matchesStructure(details) else { return }
        let selected = outlineView.item(atRow: outlineView.selectedRow) as? NSObject
        let previous = Dictionary(uniqueKeysWithValues: folders.map { ($0.id, $0) })
        var addedTo = [EditorSnippetFolder]()
        folders = details.map { detail in
            let folder = previous[detail.folder.id] ?? EditorSnippetFolder(folder: detail.folder)
            let existing = Dictionary(uniqueKeysWithValues: folder.snippets.map { ($0.id, $0) })
            folder.snippets = detail.snippets.map { existing[$0.id] ?? EditorSnippet(snippet: $0) }
            if folderObservation != nil && folder.snippets.count > existing.count { addedTo.append(folder) }
            return folder
        }

        isSynchronizing = true
        outlineView.reloadData()
        addedTo.forEach { outlineView.expandItem($0) }
        let row = selected.map { outlineView.row(forItem: $0) } ?? -1
        if row >= 0 {
            outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        } else if !folders.isEmpty {
            outlineView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        } else {
            outlineView.deselectAll(nil)
        }
        isSynchronizing = false
        // Replacing the text view's string would discard the caret, marked text and undo history.
        if row < 0 { changeItemFocus() }
    }
}

extension CPYSnippetsEditorWindowController: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        folderObservation = nil
        refreshAfterEditing = false
    }
}

// MARK: - IBActions
extension CPYSnippetsEditorWindowController {
    @IBAction private func addSnippetButtonTapped(_ sender: AnyObject) {
        do {
            guard let folder = selectedFolder, let snippet = try snippetRepository.insertSnippet(to: folder.id) else {
                NSSound.beep()
                return
            }
            let editorSnippet = EditorSnippet(snippet: snippet)
            folder.snippets.append(editorSnippet)
            outlineView.reloadData()
            outlineView.expandItem(folder)
            outlineView.selectRowIndexes(IndexSet(integer: outlineView.row(forItem: editorSnippet)), byExtendingSelection: false)
            changeItemFocus()
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    @IBAction private func addFolderButtonTapped(_ sender: AnyObject) {
        guard let folder = snippetRepository.insertFolder() else {
            NSSound.beep()
            return
        }
        let editorFolder = EditorSnippetFolder(folder: folder)
        folders.append(editorFolder)
        outlineView.reloadData()
        outlineView.selectRowIndexes(IndexSet(integer: outlineView.row(forItem: editorFolder)), byExtendingSelection: false)
        changeItemFocus()
    }

    @IBAction private func deleteButtonTapped(_ sender: AnyObject) {
        guard let item = outlineView.item(atRow: outlineView.selectedRow) else {
            NSSound.beep()
            return
        }

        let alert = NSAlert()
        alert.messageText = String(localized: "Delete Item")
        alert.informativeText = String(localized: "Are you sure want to delete this item?")
        alert.addButton(withTitle: String(localized: "Delete Item"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        if let folder = item as? EditorSnippetFolder {
            folders.removeAll(where: { $0.id == folder.id })
            snippetRepository.deleteFolder(folder.id)
            AppEnvironment.current.hotKeyService.unregisterSnippetHotKey(with: folder.id.uuidString)
        } else if let snippet = item as? EditorSnippet, let folder = outlineView.parent(forItem: item) as? EditorSnippetFolder {
            folder.snippets.removeAll(where: { $0.id == snippet.id })
            snippetRepository.deleteSnippet(snippet.id)
        }
        outlineView.reloadData()
        changeItemFocus()
    }

    @IBAction private func changeStatusButtonTapped(_ sender: AnyObject) {
        guard let item = outlineView.item(atRow: outlineView.selectedRow) else {
            NSSound.beep()
            return
        }
        if let folder = item as? EditorSnippetFolder {
            folder.isEnabled.toggle()
            snippetRepository.updateFolderIsEnabled(folder.id, isEnabled: folder.isEnabled)
        } else if let snippet = item as? EditorSnippet {
            snippet.input.isEnabled.toggle()
            snippetRepository.updateSnippetIsEnabled(snippet.id, isEnabled: snippet.input.isEnabled)
        }
        outlineView.reloadData()
        changeItemFocus()
    }

    @IBAction private func importSnippetButtonTapped(_ sender: AnyObject) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: NSHomeDirectory())
        panel.allowedContentTypes = [.xml]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let folderDetails = try snippetRepository.importFavoritesXML(Data(contentsOf: url))
            self.folders.append(contentsOf: folderDetails.map(EditorSnippetFolder.init))
            outlineView.reloadData()
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    @IBAction private func exportSnippetButtonTapped(_ sender: AnyObject) {
        guard window?.makeFirstResponder(nil) == true else { return }
        let panel = NSSavePanel()
        panel.accessoryView = nil
        panel.canSelectHiddenExtension = true
        panel.allowedContentTypes = [.xml]
        panel.allowsOtherFileTypes = false
        panel.directoryURL = URL(fileURLWithPath: NSHomeDirectory())
        panel.nameFieldStringValue = "favorites"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            try snippetRepository.exportFavoritesXML().write(to: url, options: .atomic)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

// MARK: - Item Selected
private extension CPYSnippetsEditorWindowController {
    func changeItemFocus() {
        // Reset TextView Undo/Redo history
        textView.undoManager?.removeAllActions()
        imagePreview.isHidden = true
        imagePreview.image = nil
        guard let item = outlineView.item(atRow: outlineView.selectedRow) else {
            folderSettingView.isHidden = true
            textView.isHidden = true
            folderShortcutRecordView.keyCombo = nil
            folderTitleTextField.stringValue = ""
            return
        }
        if let folder = item as? EditorSnippetFolder {
            textView.string = ""
            folderTitleTextField.stringValue = folder.title
            folderShortcutRecordView.keyCombo = AppEnvironment.current.hotKeyService.snippetKeyCombo(forIdentifier: folder.id.uuidString)
            folderSettingView.isHidden = false
            textView.isHidden = true
        } else if let snippet = item as? EditorSnippet {
            textView.string = snippet.input.content
            folderTitleTextField.stringValue = ""
            folderShortcutRecordView.keyCombo = nil
            folderSettingView.isHidden = true
            textView.isHidden = snippet.input.imageData != nil
            if let data = snippet.input.imageData {
                imagePreview.image = NSImage(data: data)
                imagePreview.isHidden = false
            }
        }
    }
}

// MARK: - NSSplitView Delegate
extension CPYSnippetsEditorWindowController: NSSplitViewDelegate {
    func splitView(_ splitView: NSSplitView, constrainMinCoordinate proposedMinimumPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat {
        proposedMinimumPosition + 150
    }

    func splitView(_ splitView: NSSplitView, constrainMaxCoordinate proposedMaximumPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat {
        proposedMaximumPosition / 2
    }
}

// MARK: - NSOutlineView DataSource
extension CPYSnippetsEditorWindowController: NSOutlineViewDataSource {
    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        guard let item else { return folders.count }
        return (item as? EditorSnippetFolder)?.snippets.count ?? 0
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        (item as? EditorSnippetFolder).map { !$0.snippets.isEmpty } ?? false
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        (item as? EditorSnippetFolder).map { $0.snippets[index] as Any } ?? folders[index] as Any
    }

    func outlineView(_ outlineView: NSOutlineView, objectValueFor tableColumn: NSTableColumn?, byItem item: Any?) -> Any? {
        (item as? EditorSnippetFolder).map { $0.title } ?? (item as? EditorSnippet).map { $0.input.title } ?? ""
    }

    // MARK: - Drag and Drop
    func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting? {
        let draggedData: DraggedData
        if let folder = item as? EditorSnippetFolder, let index = folders.firstIndex(where: { $0.id == folder.id }) {
            draggedData = DraggedData(type: .folder, folderID: folder.id, snippetID: nil, index: index)
        } else if let snippet = item as? EditorSnippet, let folder = outlineView.parent(forItem: snippet) as? EditorSnippetFolder {
            guard let index = folder.snippets.firstIndex(where: { $0.id == snippet.id }) else { return nil }
            draggedData = DraggedData(type: .snippet, folderID: folder.id, snippetID: snippet.id, index: index)
        } else {
            return nil
        }
        guard let data = try? NSKeyedArchiver.archivedData(withRootObject: draggedData, requiringSecureCoding: true) else { return nil }
        let pasteboardItem = NSPasteboardItem()
        pasteboardItem.setData(data, forType: NSPasteboard.PasteboardType(rawValue: Constants.Common.draggedDataType))
        return pasteboardItem
    }

    func outlineView(_ outlineView: NSOutlineView, validateDrop info: NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int) -> NSDragOperation {
        guard let draggedData = DraggedData.read(from: info.draggingPasteboard) else { return NSDragOperation() }

        switch draggedData.type {
        case .folder where item == nil:
            return .move
        case .snippet where item is EditorSnippetFolder:
            return .move
        default:
            return NSDragOperation()
        }
    }

    func outlineView(_ outlineView: NSOutlineView, acceptDrop info: NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool {
        guard let draggedData = DraggedData.read(from: info.draggingPasteboard) else { return false }

        switch draggedData.type {
        case .folder where index != draggedData.index && index >= 0:
            guard let folder = folders.first(where: { $0.id == draggedData.folderID }) else { return false }
            folders.insert(folder, at: index)
            let removedIndex = (index < draggedData.index) ? draggedData.index + 1 : draggedData.index
            folders.remove(at: removedIndex)
            snippetRepository.updateFolderIndexes(folders.map(\.id))
            outlineView.reloadData()
            outlineView.selectRowIndexes(IndexSet(integer: outlineView.row(forItem: folder)), byExtendingSelection: false)
            changeItemFocus()
            return true
        case .snippet:
            guard let fromFolder = folders.first(where: { $0.id == draggedData.folderID }) else { return false }
            guard let toFolder = item as? EditorSnippetFolder else { return false }
            guard let snippet = fromFolder.snippets.first(where: { $0.id == draggedData.snippetID }) else { return false }

            if draggedData.folderID == toFolder.id {
                guard index >= 0, index != draggedData.index else { return false }
                // Move to same folder
                fromFolder.snippets.insert(snippet, at: index)
                let removedIndex = (index < draggedData.index) ? draggedData.index + 1 : draggedData.index
                fromFolder.snippets.remove(at: removedIndex)
                snippetRepository.updateSnippetIndexes(fromFolder.snippets.map(\.id))
                outlineView.reloadData()
                outlineView.selectRowIndexes(NSIndexSet(index: outlineView.row(forItem: snippet)) as IndexSet, byExtendingSelection: false)
                changeItemFocus()
                return true
            } else {
                // Move to other folder
                let index = max(0, index)
                toFolder.snippets.insert(snippet, at: index)
                fromFolder.snippets.removeAll(where: { $0.id == snippet.id })
                snippetRepository.moveSnippet(snippet.id, to: toFolder.id, snippetIDs: toFolder.snippets.map(\.id))
                outlineView.reloadData()
                outlineView.expandItem(toFolder)
                outlineView.selectRowIndexes(NSIndexSet(index: outlineView.row(forItem: snippet)) as IndexSet, byExtendingSelection: false)
                changeItemFocus()
                return true
            }
        default:
            return false
        }
    }
}

// MARK: - NSOutlineView Delegate
extension CPYSnippetsEditorWindowController: NSOutlineViewDelegate {
    func outlineView(_ outlineView: NSOutlineView, willDisplayCell cell: Any, for tableColumn: NSTableColumn?, item: Any) {
        guard let cell = cell as? CPYSnippetsEditorCell else { return }
        if let folder = item as? EditorSnippetFolder {
            cell.iconType = .folder
            cell.isItemEnabled = folder.isEnabled
        } else if let snippet = item as? EditorSnippet {
            cell.iconType = .none
            cell.isItemEnabled = snippet.input.isEnabled
        }
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        guard !isSynchronizing else { return }
        changeItemFocus()
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard refreshAfterEditing else { return }
        refreshAfterEditing = false
        DispatchQueue.main.async { [weak self] in
            guard let self, self.folderObservation != nil else { return }
            self.synchronizeFolders()
        }
    }

    func control(_ control: NSControl, textShouldEndEditing fieldEditor: NSText) -> Bool {
        let text = fieldEditor.string
        guard !text.isEmpty, canSaveText(text) else { return false }
        guard let outlineView = control as? NSOutlineView else { return false }
        guard let item = outlineView.item(atRow: outlineView.editedRow) else { return false }
        if let folder = item as? EditorSnippetFolder {
            folder.title = text
            snippetRepository.updateFolderTitle(folder.id, title: text)
        } else if let snippet = item as? EditorSnippet {
            snippet.input.title = text
            snippetRepository.updateSnippetTitle(snippet.id, title: text)
        }
        changeItemFocus()
        return true
    }
}

// MARK: - NSTextView Delegate
extension CPYSnippetsEditorWindowController: NSTextViewDelegate {
    private func canSaveText(_ text: String) -> Bool {
        do {
            try SnippetInput.validateText(text)
            return true
        } catch {
            NSAlert(error: error).runModal()
            return false
        }
    }

    func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?) -> Bool {
        guard let replacementString, canSaveText(replacementString) else { return false }
        guard let snippet = outlineView.item(atRow: outlineView.selectedRow) as? EditorSnippet, snippet.input.imageData == nil else { return false }

        let string = (textView.string as NSString).replacingCharacters(in: affectedCharRange, with: replacementString)
        snippet.input.content = string
        snippetRepository.updateSnippetContent(snippet.id, content: string)

        return true
    }
}

// MARK: - RecordView Delegate
extension CPYSnippetsEditorWindowController: RecordViewDelegate {
    func recordViewShouldBeginRecording(_ recordView: RecordView) -> Bool {
        selectedFolder != nil
    }

    func recordView(_ recordView: RecordView, canRecordKeyCombo keyCombo: KeyCombo) -> Bool {
        guard selectedFolder != nil else { return false }
        let allowed = AppEnvironment.current.hotKeyService.canRecord(keyCombo, replacing: recordView.keyCombo)
        if !allowed { NSSound.beep() }
        return allowed
    }

    func recordView(_ recordView: RecordView, didChangeKeyCombo keyCombo: KeyCombo?) {
        guard let selectedFolder = selectedFolder else { return }
        guard let keyCombo = keyCombo else {
            AppEnvironment.current.hotKeyService.unregisterSnippetHotKey(with: selectedFolder.id.uuidString)
            return
        }
        let service = AppEnvironment.current.hotKeyService
        if !service.registerSnippetHotKey(with: selectedFolder.id.uuidString, keyCombo: keyCombo) {
            recordView.keyCombo = service.snippetKeyCombo(forIdentifier: selectedFolder.id.uuidString)
            NSSound.beep()
        }
    }

    func recordViewDidEndRecording(_ recordView: RecordView) {}
}
