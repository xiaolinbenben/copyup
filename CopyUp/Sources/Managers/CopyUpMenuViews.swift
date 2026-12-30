//
//  CopyUpMenuViews.swift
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

enum CopyUpMenuTab: Int {
    case history
    case favorites
}

struct CopyUpMenuEntry {
    enum Kind {
        case history(PasteboardHistory.ID)
        case favorite(Snippet.ID)
    }

    let kind: Kind
    let title: String
    let image: NSImage?
    var colorPreview: NSImage?
    let listNumber: Int
    let showsNumber: Bool
    let favorite: MenuFavorite?
    var isFavorited: Bool

    var colorPreviewInset: CGFloat { colorPreview.map { $0.size.width + 8 } ?? 0 }
}

struct CopyUpMenuList {
    let count: Int
    let kind: (Int) -> CopyUpMenuEntry.Kind
    let load: ([Int]) -> [Int: CopyUpMenuEntry]

    var indices: Range<Int> { 0..<count }
}

struct CopyUpMenuCallbacks {
    let selectTab: (CopyUpMenuTab) -> Void
    let selectEntry: (CopyUpMenuEntry.Kind, NSEvent.ModifierFlags) -> Void
    let deleteEntry: (CopyUpMenuEntry.Kind) -> Void
    let favoriteEntry: (MenuFavorite) -> Bool
    let clearHistory: () -> Void
    let editFavorites: () -> Void
    let showPreferences: () -> Void
    let quit: () -> Void
}

final class CopyUpMenuTabControl: NSView {
    var selectedTab: CopyUpMenuTab = .history {
        didSet { needsDisplay = true }
    }
    var onSelect: ((CopyUpMenuTab) -> Void)?

    private let historyTitle = String(localized: "History")
    private let favoritesTitle = String(localized: "Snippet")
    private let titleFont = NSFont.systemFont(ofSize: 14, weight: .medium)
    private(set) lazy var preferredWidth: CGFloat = {
        let history = historyTitle.size(withAttributes: [.font: titleFont]).width
        let favorites = favoritesTitle.size(withAttributes: [.font: titleFont]).width
        return 2 * max(54, ceil(max(history, favorites)) + 12)
    }()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return }
        select(point.x < bounds.midX ? .history : .favorites)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        let segmentWidth = bounds.width / 2
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let attributes: [NSAttributedString.Key: Any] = [
            .font: titleFont,
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph
        ]

        let labelHeight = bounds.height - 4
        historyTitle.draw(in: NSRect(x: 0, y: 4, width: segmentWidth, height: labelHeight), withAttributes: attributes)
        favoritesTitle.draw(
            in: NSRect(x: segmentWidth, y: 4, width: segmentWidth, height: labelHeight),
            withAttributes: attributes
        )

        let selectedMidX = selectedTab == .history ? segmentWidth / 2 : segmentWidth + segmentWidth / 2
        let underlineRect = NSRect(x: selectedMidX - 10, y: 0, width: 20, height: 2)
        NSColor.labelColor.setFill()
        NSBezierPath(roundedRect: underlineRect, xRadius: 1, yRadius: 1).fill()
    }
}

private extension CopyUpMenuTabControl {
    func select(_ tab: CopyUpMenuTab) {
        guard selectedTab != tab else { return }
        onSelect?(tab)
    }
}

final class CopyUpMenuRowView: NSView {
    private enum Metrics {
        static let textFont = NSFont.systemFont(ofSize: 30)
        static let textInset = NSSize(width: 18, height: 14)
        static let maxTextHeight: CGFloat = 178
        static let maxImageHeightRatio: CGFloat = 0.75
        static let buttonSize = NSSize(width: 34, height: 30)
        static let buttonInset: CGFloat = 14
        static let buttonSpacing: CGFloat = 8
        static let shortcutWidth: CGFloat = 40
    }

    static let minimumHeight: CGFloat = 72
    let preferredHeight: CGFloat

    private let entry: CopyUpMenuEntry
    private let callbacks: CopyUpMenuCallbacks
    private let shortcutLabel: NSTextField?
    private let textField = NSTextField(labelWithString: "")
    private let imageView = CopyUpAspectFillImageView()
    private let pasteButton = NSButton()
    private let favoriteButton = NSButton()
    private let deleteButton = NSButton()
    private var isHovering: Bool?
    private var favorited: Bool

    init(width: CGFloat, entry: CopyUpMenuEntry, numericShortcut: String?, callbacks: CopyUpMenuCallbacks) {
        self.entry = entry
        self.callbacks = callbacks
        self.shortcutLabel = numericShortcut.map(NSTextField.init(labelWithString:))
        self.favorited = entry.isFavorited
        self.preferredHeight = Self.height(for: entry, width: width, showsShortcut: numericShortcut != nil)
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: preferredHeight))
        setup()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        let topInset: CGFloat = shortcutLabel != nil && entry.image == nil ? 17 : 12
        let buttonY = bounds.height - Metrics.buttonSize.height - topInset
        var buttonRight = bounds.width - Metrics.buttonInset

        if let shortcutLabel {
            let height = ceil(shortcutLabel.intrinsicContentSize.height)
            shortcutLabel.frame = NSRect(
                x: buttonRight - Metrics.shortcutWidth,
                y: buttonY + floor((Metrics.buttonSize.height - height) / 2),
                width: Metrics.shortcutWidth,
                height: height
            )
            buttonRight = shortcutLabel.frame.minX - Metrics.buttonSpacing
        }

        deleteButton.frame = NSRect(
            x: buttonRight - Metrics.buttonSize.width,
            y: buttonY,
            width: Metrics.buttonSize.width,
            height: Metrics.buttonSize.height
        )
        buttonRight = deleteButton.frame.minX - Metrics.buttonSpacing

        if entry.favorite != nil {
            favoriteButton.frame = NSRect(
                x: buttonRight - Metrics.buttonSize.width,
                y: buttonY,
                width: Metrics.buttonSize.width,
                height: Metrics.buttonSize.height
            )
            buttonRight = favoriteButton.frame.minX - Metrics.buttonSpacing
        }

        if shortcutLabel != nil {
            let pasteWidth = ceil(pasteButton.intrinsicContentSize.width) + 12
            pasteButton.frame = NSRect(
                x: buttonRight - pasteWidth,
                y: buttonY,
                width: pasteWidth,
                height: Metrics.buttonSize.height
            )
        }

        guard entry.image == nil else {
            imageView.frame = bounds
            return
        }
        let textBounds = bounds.insetBy(dx: Metrics.textInset.width, dy: Metrics.textInset.height)
        var textFrame = textBounds.divided(atDistance: entry.colorPreviewInset, from: .minXEdge).remainder
        if let shortcutLabel {
            let right = pasteButton.isHidden ? shortcutLabel.frame.minX : pasteButton.frame.minX
            textFrame.size.width = right - Metrics.buttonSpacing - textFrame.minX
        }
        textField.frame = textFrame
        if let preview = entry.colorPreview {
            imageView.frame = NSRect(
                origin: NSPoint(x: textBounds.minX, y: textBounds.midY - preview.size.height / 2),
                size: preview.size
            )
        }
    }

    func setHover(_ hovering: Bool) {
        guard isHovering != hovering else { return }
        isHovering = hovering
        layer?.backgroundColor = entry.image == nil && hovering
            ? NSColor.controlAccentColor.withAlphaComponent(0.14).cgColor
            : NSColor.clear.cgColor
        pasteButton.isHidden = !hovering
        deleteButton.isHidden = !hovering
        favoriteButton.isHidden = !hovering || entry.favorite == nil
        if shortcutLabel != nil { needsLayout = true }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { setHover(false) }
    }

    override func mouseDown(with event: NSEvent) {
        callbacks.selectEntry(entry.kind, event.modifierFlags)
    }
}

private extension CopyUpMenuRowView {
    func setup() {
        wantsLayer = true
        layer?.cornerRadius = 8

        if let image = entry.image ?? entry.colorPreview {
            imageView.image = image
            imageView.wantsLayer = true
            imageView.layer?.cornerRadius = entry.colorPreview == nil ? 8 : 4
            imageView.layer?.masksToBounds = true
            if entry.colorPreview != nil {
                imageView.layer?.borderWidth = 1
                imageView.layer?.borderColor = NSColor.separatorColor.cgColor
            }
            addSubview(imageView)
        }
        if entry.image == nil {
            textField.stringValue = displayTitle
            textField.font = Metrics.textFont
            textField.lineBreakMode = .byWordWrapping
            textField.maximumNumberOfLines = 4
            textField.cell?.wraps = true
            textField.cell?.usesSingleLineMode = false
            textField.cell?.truncatesLastVisibleLine = shortcutLabel != nil
            addSubview(textField)
        }

        configure(deleteButton, symbol: "trash", action: #selector(deleteEntry))
        configure(favoriteButton, symbol: favorited ? "star.fill" : "star", action: #selector(favoriteEntry))
        if let shortcutLabel {
            shortcutLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .medium)
            shortcutLabel.alignment = .center
            shortcutLabel.textColor = entry.image == nil ? .secondaryLabelColor : .white
            if entry.image != nil {
                shortcutLabel.wantsLayer = true
                shortcutLabel.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.65).cgColor
                shortcutLabel.layer?.cornerRadius = 5
            }
            addSubview(shortcutLabel)
            configurePasteButton(shortcut: shortcutLabel.stringValue)
            addSubview(pasteButton)
        }
        addSubview(favoriteButton)
        addSubview(deleteButton)
        setHover(false)
    }

    var displayTitle: String {
        let title = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = title.isEmpty ? "File" : title
        return entry.showsNumber ? "\(entry.listNumber). \(value)" : value
    }

    func configure(_ button: NSButton, symbol: String, action: Selector) {
        button.isBordered = false
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyDown
        button.contentTintColor = symbol == "star.fill" ? .systemYellow : .labelColor
        button.target = self
        button.action = action
        button.wantsLayer = true
        button.layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.96).cgColor
        button.layer?.cornerRadius = 8
    }

    func configurePasteButton(shortcut: String) {
        pasteButton.title = String(localized: "Paste")
        pasteButton.isBordered = false
        pasteButton.font = .systemFont(ofSize: 13, weight: .semibold)
        pasteButton.alignment = .center
        pasteButton.target = self
        pasteButton.action = #selector(pasteEntry)
        pasteButton.wantsLayer = true
        pasteButton.layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.96).cgColor
        pasteButton.layer?.cornerRadius = 8
        pasteButton.toolTip = "\(pasteButton.title) \(shortcut)"
    }

    @objc func pasteEntry() {
        callbacks.selectEntry(entry.kind, NSEvent.modifierFlags)
    }

    @objc func deleteEntry() {
        callbacks.deleteEntry(entry.kind)
    }

    @objc func favoriteEntry() {
        guard !favorited, let favorite = entry.favorite, callbacks.favoriteEntry(favorite) else { return }
        favorited = true
        configure(favoriteButton, symbol: "star.fill", action: #selector(favoriteEntry))
    }

    static func height(for entry: CopyUpMenuEntry, width: CGFloat, showsShortcut: Bool) -> CGFloat {
        if let image = entry.image {
            let aspectHeight = image.size.width > 0 ? width * image.size.height / image.size.width : width * 0.56
            return max(80, min(width * Metrics.maxImageHeightRatio, aspectHeight))
        }

        let rightInset = showsShortcut ? Metrics.buttonInset + Metrics.shortcutWidth + Metrics.buttonSpacing : Metrics.textInset.width
        let textWidth = width - Metrics.textInset.width - rightInset - entry.colorPreviewInset
        let rect = ((entry.title.isEmpty ? "File" : entry.title) as NSString).boundingRect(
            with: NSSize(width: textWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: Metrics.textFont]
        )
        return max(minimumHeight, min(Metrics.maxTextHeight, ceil(rect.height) + Metrics.textInset.height * 2))
    }
}

final class CopyUpAspectFillImageView: NSView {
    var image: NSImage? {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let image, image.size.width > 0, image.size.height > 0 else { return }

        let imageHeight = bounds.width * image.size.height / image.size.width
        let drawRect = NSRect(
            x: 0,
            y: (bounds.height - imageHeight) / 2,
            width: bounds.width,
            height: imageHeight
        )
        image.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1)
    }
}
