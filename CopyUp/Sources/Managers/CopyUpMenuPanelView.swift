//
//  CopyUpMenuPanelView.swift
//
//  CopyUp
//  GitHub: https://github.com/xiaolinbenben/copyup
//  HP: https://copyup.beisi.tech
//
//  Created by Codex on 2026/06/19.
//
//  Copyright © 2015-2026 Clipy Project.
//

import Cocoa

final class CopyUpMenuPanelView: NSView {
    private enum Metrics {
        static var width: CGFloat {
            let screenWidth = screen?.visibleFrame.width ?? 640
            return max(360, min(screenWidth - 80, 520))
        }

        static let headerHeight: CGFloat = 52
        static let inset: CGFloat = 18
        static let rowGap: CGFloat = 10
        static let contentBottomInset: CGFloat = 18

        static var maxListHeight: CGFloat {
            guard let visibleFrame = screen?.visibleFrame else { return 628 }
            return max(220, min(760, visibleFrame.height - headerHeight - 72))
        }

        private static var screen: NSScreen? {
            NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        }
    }

    static var preferredSize: NSSize {
        NSSize(width: Metrics.width, height: Metrics.headerHeight + Metrics.maxListHeight)
    }

    private final class DocumentView: NSView {
        override var isFlipped: Bool { true }
    }

    private let tabControl = CopyUpMenuTabControl()
    private let footer = FreeEditionFooter(historyLimit: Edition.historyLimit, favoriteLimit: Edition.favoriteLimit)
    private let scrollView = NSScrollView()
    private let contentView = DocumentView()
    private let emptyLabel = NSTextField(labelWithString: "")
    private var headerButtons = [NSButton]()
    private var rows = [Int: CopyUpMenuRowView]()
    private var heightDeltas = [Int: CGFloat]()
    private var updatingRows = false
    private var hoverTrackingArea: NSTrackingArea?
    private weak var hoveredRow: CopyUpMenuRowView?

    private var list: CopyUpMenuList?
    private lazy var clearHistoryButton = button("trash", String(localized: "Clear History"), #selector(clearHistory))
    private var usesNumericShortcuts = false
    private var numericShortcutsStartAtZero = false
    private let callbacks: CopyUpMenuCallbacks

    init(callbacks: CopyUpMenuCallbacks) {
        self.callbacks = callbacks
        super.init(frame: NSRect(origin: .zero, size: Self.preferredSize))
        setup()
    }

    func configure(showsClearHistoryButton: Bool, usesNumericShortcuts: Bool, numericShortcutsStartAtZero: Bool) {
        clearHistoryButton.isHidden = !showsClearHistoryButton
        self.usesNumericShortcuts = usesNumericShortcuts
        self.numericShortcutsStartAtZero = numericShortcutsStartAtZero
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            setHoveredRow(nil)
        } else {
            window?.makeFirstResponder(self)
        }
    }

    override func keyDown(with event: NSEvent) {
        guard !handleNumericShortcut(event) else { return }
        super.keyDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        handleNumericShortcut(event) || super.performKeyEquivalent(with: event)
    }

    override func layout() {
        super.layout()
        let headerY = bounds.height - Metrics.headerHeight
        tabControl.frame = NSRect(x: Metrics.inset, y: headerY + 14, width: tabControl.preferredWidth, height: 24)

        let buttonSize = NSSize(width: 28, height: 28)
        var buttonX = bounds.width - Metrics.inset - buttonSize.width
        headerButtons.reversed().forEach { button in
            button.frame = NSRect(x: buttonX, y: headerY + 12, width: buttonSize.width, height: buttonSize.height)
            buttonX -= 40
        }

        scrollView.frame = NSRect(x: 0, y: 0, width: bounds.width, height: headerY)
        layoutRows()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
        }
        let next = NSTrackingArea(
            rect: .zero,
            options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited, .mouseMoved],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(next)
        hoverTrackingArea = next
    }

    override func mouseMoved(with event: NSEvent) {
        updateHoveredRow(at: event.locationInWindow)
    }

    override func mouseExited(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard !bounds.contains(point) else {
            updateHoveredRow(at: event.locationInWindow)
            return
        }
        setHoveredRow(nil)
    }

    func update(tab: CopyUpMenuTab, list: CopyUpMenuList) {
        let clip = scrollView.contentView
        let sameTab = tab == tabControl.selectedTab && self.list != nil
        let wasAtBottom = sameTab && isAtBottom
        let first = sameTab ? rowIndex(at: clip.bounds.minY) : 0
        let inset = sameTab ? clip.bounds.minY - rowOffset(first) : 0
        clear()
        tabControl.selectedTab = tab
        layoutSubtreeIfNeeded()
        self.list = list
        if list.indices.isEmpty {
            emptyLabel.stringValue = tab == .history ? String(localized: "History") : String(localized: "Snippet")
            contentView.addSubview(emptyLabel)
            emptyLabel.frame = NSRect(x: Metrics.inset, y: 50, width: bounds.width - Metrics.inset * 2, height: 36)
        }
        updatingRows = true
        resizeDocument()
        let start = wasAtBottom ? contentView.frame.height - clip.bounds.height
            : min(rowOffset(first) + inset, contentView.frame.height - clip.bounds.height)
        clip.scroll(to: NSPoint(x: 0, y: max(0, start)))
        updatingRows = false
        layoutRows(restoring: ScrollPosition(index: min(first, list.count), inset: inset, atBottom: wasAtBottom))
        if let footer {
            footer.update(tab: tab)
            contentView.addSubview(footer)
        }
    }

    func clear() {
        list = nil
        setHoveredRow(nil)
        rows.values.forEach { $0.removeFromSuperview() }
        rows.removeAll()
        heightDeltas.removeAll()
        emptyLabel.removeFromSuperview()
        footer?.removeFromSuperview()
    }

}

private extension CopyUpMenuPanelView {
    func setup() {
        tabControl.onSelect = { [weak self] tab in
            self?.callbacks.selectTab(tab)
        }
        addSubview(tabControl)

        headerButtons = [
            clearHistoryButton,
            button("square.and.pencil", String(localized: "Edit Snippets"), #selector(editFavorites)),
            button("gearshape", String(localized: "Preferences"), #selector(showPreferences)),
            button("power", String(localized: "Quit CopyUp"), #selector(quit))
        ]
        headerButtons.forEach(addSubview)

        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.documentView = contentView
        addSubview(scrollView)
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(clipBoundsChanged(_:)), name: NSView.boundsDidChangeNotification, object: scrollView.contentView
        )

        emptyLabel.font = .systemFont(ofSize: 24)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
    }

    func button(_ symbolName: String, _ tooltip: String, _ action: Selector) -> NSButton {
        let button = NSButton()
        button.isBordered = false
        button.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: tooltip)
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyDown
        button.contentTintColor = .labelColor
        button.toolTip = tooltip
        button.target = self
        button.action = action
        return button
    }

    @objc func clipBoundsChanged(_ notification: Notification) {
        layoutRows()
    }

    var isAtBottom: Bool {
        let visible = scrollView.contentView.bounds
        return visible.minY > 0 && visible.maxY >= contentView.frame.height - 1
    }

    func resizeDocument() {
        let count = list?.count ?? 0
        let lastY = count == 0 ? emptyLabel.frame.maxY : rowOffset(count) - Metrics.rowGap
        var height = lastY + Metrics.contentBottomInset
        if let footer {
            footer.frame = NSRect(x: Metrics.inset, y: height, width: bounds.width - 2 * Metrics.inset, height: 44)
            height = footer.frame.maxY
        }
        contentView.frame.size = NSSize(width: bounds.width, height: max(height, scrollView.bounds.height))
    }

    // Start with minimum-height rows. A sparse Fenwick tree sums extra height above
    // an index without moving every later offset when an image is first measured.
    func rowOffset(_ index: Int) -> CGFloat {
        var offset = CGFloat(index) * (CopyUpMenuRowView.minimumHeight + Metrics.rowGap)
        var i = index
        while i > 0 {
            offset += heightDeltas[i, default: 0]
            i -= i & -i
        }
        return offset
    }

    func measureRow(_ index: Int, height: CGFloat) {
        let delta = height + Metrics.rowGap - (rowOffset(index + 1) - rowOffset(index))
        guard delta != 0, let list else { return }
        var i = index + 1
        while i <= list.count {
            heightDeltas[i, default: 0] += delta
            i += i & -i
        }
    }

    func rowIndex(at offsetY: CGFloat) -> Int {
        var low = 0
        var high = list?.count ?? 0
        while low < high {
            let mid = (low + high) / 2
            if rowOffset(mid + 1) <= offsetY {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low
    }

    func visibleRange() -> Range<Int> {
        let visible = scrollView.contentView.bounds
        return rowIndex(at: visible.minY)..<min(list?.count ?? 0, rowIndex(at: visible.maxY) + 1)
    }

    struct ScrollPosition {
        let index: Int
        let inset: CGFloat
        let atBottom: Bool
    }

    func layoutRows(restoring position: ScrollPosition? = nil) {
        guard !updatingRows, let list, !list.indices.isEmpty else { return }
        updatingRows = true
        defer { updatingRows = false }

        let clip = scrollView.contentView
        let width = bounds.width - Metrics.inset * 2
        let range = visibleRange()
        // Anchor to a row already on screen when measuring taller rows above it.
        let anchor = position?.index ?? range.first { rows[$0] != nil } ?? range.lowerBound
        let inset = position?.inset ?? (clip.bounds.minY - rowOffset(anchor))
        let pinBottom = position?.atBottom ?? isAtBottom
        var attempted = Set<Int>()
        while true {
            let missing = visibleRange().filter { rows[$0] == nil && !attempted.contains($0) }
            guard !missing.isEmpty else { break }
            // Three tall previews fill a panel. Recheck the viewport before reading more originals.
            let batch = Array(pinBottom ? missing.suffix(3) : missing.prefix(3))
            attempted.formUnion(batch)
            let entries = list.load(batch)
            for index in batch {
                guard let entry = entries[index] else { continue }
                let row = CopyUpMenuRowView(
                    width: width, entry: entry, numericShortcut: numericShortcutLabel(for: index), callbacks: callbacks
                )
                rows[index] = row
                contentView.addSubview(row)
                measureRow(index, height: row.preferredHeight)
            }
            resizeDocument()
            let bottom = contentView.frame.height - clip.bounds.height
            let scrollY = pinBottom ? bottom : max(0, min(rowOffset(anchor) + inset, bottom))
            if clip.bounds.minY != scrollY { clip.scroll(to: NSPoint(x: 0, y: scrollY)) }
        }

        let visible = visibleRange()
        for (index, row) in rows {
            if visible.contains(index) {
                row.frame = NSRect(x: Metrics.inset, y: rowOffset(index), width: width, height: row.preferredHeight)
            } else {
                row.removeFromSuperview()
                rows.removeValue(forKey: index)
            }
        }
        if let window { updateHoveredRow(at: window.mouseLocationOutsideOfEventStream) }
    }

    func handleNumericShortcut(_ event: NSEvent) -> Bool {
        guard usesNumericShortcuts,
              let index = numericShortcutIndex(for: event),
              let list, list.indices.contains(index) else {
            return false
        }
        // Command is part of the shortcut, not a modifier for the paste action.
        callbacks.selectEntry(list.kind(index), [])
        return true
    }

    func numericShortcutLabel(for index: Int) -> String? {
        guard let key = numericShortcutKey(for: index) else { return nil }
        return "⌘\(key)"
    }

    func numericShortcutKey(for index: Int) -> String? {
        guard usesNumericShortcuts && index >= 0 && index < 10 else { return nil }
        let key = numericShortcutsStartAtZero ? index : index + 1
        return "\(key == 10 ? 0 : key)"
    }

    func numericShortcutIndex(for event: NSEvent) -> Int? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.contains(.command),
              !flags.contains(.shift),
              !flags.contains(.control),
              !flags.contains(.option),
              let character = event.charactersIgnoringModifiers?.first,
              let number = Int(String(character)),
              number >= 0 && number <= 9 else {
            return nil
        }
        return numericShortcutsStartAtZero ? number : (number == 0 ? 9 : number - 1)
    }

    func updateHoveredRow(at windowLocation: NSPoint) {
        let point = contentView.convert(windowLocation, from: nil)
        setHoveredRow(rows.values.first { $0.frame.contains(point) && contentView.visibleRect.contains(point) })
    }

    func setHoveredRow(_ row: CopyUpMenuRowView?) {
        guard hoveredRow !== row else { return }
        hoveredRow?.setHover(false)
        hoveredRow = row
        hoveredRow?.setHover(true)
    }

    @objc func clearHistory() { callbacks.clearHistory() }
    @objc func editFavorites() { callbacks.editFavorites() }
    @objc func showPreferences() { callbacks.showPreferences() }
    @objc func quit() { callbacks.quit() }
}

private final class FreeEditionFooter: NSView {
    private let separator = NSBox()
    private let label = NSTextField(labelWithString: "")
    private let storeButton = NSButton()
    private let historyText: String
    private let favoritesText: String

    init?(historyLimit: Int?, favoriteLimit: Int?) {
        guard let historyLimit, let favoriteLimit else { return nil }
        historyText = String(localized: "Free edition · Last \(historyLimit) history items")
        favoritesText = String(localized: "Free edition · Up to \(favoriteLimit) favorites")
        super.init(frame: .zero)

        separator.boxType = .separator
        addSubview(separator)
        label.font = .systemFont(ofSize: 12)
        label.textColor = .secondaryLabelColor
        addSubview(label)

        storeButton.title = String(localized: "Go to App Store")
        storeButton.font = .systemFont(ofSize: 12, weight: .medium)
        storeButton.isBordered = false
        storeButton.contentTintColor = .linkColor
        storeButton.image = NSImage(systemSymbolName: "arrow.up.right", accessibilityDescription: nil)
        storeButton.imagePosition = .imageTrailing
        storeButton.toolTip = String(localized: "App Store edition · Unlimited history and favorites")
        storeButton.target = self
        storeButton.action = #selector(openAppStore)
        addSubview(storeButton)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(tab: CopyUpMenuTab) {
        label.stringValue = tab == .history ? historyText : favoritesText
    }

    override func layout() {
        super.layout()
        separator.frame = NSRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1)
        let width = ceil(storeButton.intrinsicContentSize.width) + 8
        storeButton.frame = NSRect(x: bounds.maxX - width, y: bounds.midY - 14, width: width, height: 28)
        let height = label.intrinsicContentSize.height
        label.frame = NSRect(x: 0, y: floor(bounds.midY - height / 2), width: storeButton.frame.minX - 8, height: height)
    }

    @objc private func openAppStore() {
        let searchURL = URL(string: "macappstore://itunes.apple.com/WebObjects/MZStore.woa/wa/search?mt=12&term=CopyUp")!
        enclosingMenuItem?.menu?.cancelTracking()
        NSWorkspace.shared.open(searchURL)
    }
}
