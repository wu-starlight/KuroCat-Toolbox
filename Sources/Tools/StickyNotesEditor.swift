import SwiftUI
import AppKit
import Combine
import UniformTypeIdentifiers

// Portions adapted from Noty (https://github.com/aimen08/noty),
// Copyright (c) 2026 Aymen Hamza, MIT License. See THIRD_PARTY_NOTICES.md.
// KuroCat keeps the paper editor, task text view and live Markdown styling and
// removes Noty's drag-to-detach gesture and deck controller.

// MARK: - Save status

enum StickySaveStatus {
    static func text(isSaving: Bool, modified: TimeInterval, now: TimeInterval) -> String {
        if isSaving {
            return L("正在保存…", "Saving…", "Сохранение…")
        }
        let elapsed = max(0, now - modified)
        if elapsed < 60 {
            return L("刚刚保存", "Saved just now", "Сохранено")
        }
        let minutes = Int(elapsed / 60)
        if minutes < 60 {
            return L("\(minutes) 分钟前", "\(minutes) min ago", "\(minutes) мин назад")
        }
        let hours = minutes / 60
        return L("\(hours) 小时前", "\(hours) h ago", "\(hours) ч назад")
    }
}

// MARK: - Title box width

enum StickyNoteTitleBox {
    static let minWidth: CGFloat = 72
    static let maxWidth: CGFloat = 180
    static let horizontalPadding: CGFloat = 22

    static func width(for text: String, fontName: String) -> CGFloat {
        let base = StickyNotesInk.body(12.5, fontName: fontName)
        let font = NSFontManager.shared.convert(base, toHaveTrait: .boldFontMask)
        let measured = (text as NSString).size(withAttributes: [.font: font]).width
        return min(max(measured + horizontalPadding, minWidth), maxWidth)
    }
}

// MARK: - Shortcut resolution

enum StickyNoteShortcutAction: Equatable {
    case bold, italic, code, link, toggleTask, deleteNote
    case find, cycleColor, togglePin, newNote, archiveNote, openLibrary, close
    case biggerText, smallerText

    /// Editor-scoped chords only fire when the text view itself is first
    /// responder, so `⌘⌫` in a title or search field never deletes a note.
    var isEditorOnly: Bool {
        switch self {
        case .bold, .italic, .code, .link, .toggleTask, .deleteNote:
            return true
        default:
            return false
        }
    }

    static func resolve(
        key: String,
        keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags
    ) -> StickyNoteShortcutAction? {
        let flags = modifiers.intersection([.command, .shift, .option, .control])
        let key = key.lowercased()

        if flags == [.control] {
            if keyCode == 24 || key == "=" || key == "+" { return .biggerText }
            if keyCode == 27 || key == "-" { return .smallerText }
            return nil
        }

        guard flags.contains(.command) else { return nil }

        if flags == [.command] {
            if keyCode == 51 { return .deleteNote }
            switch key {
            case "b": return .bold
            case "i": return .italic
            case "e": return .code
            case "l": return .link
            case "t": return .toggleTask
            case "f": return .find
            case ".": return .cycleColor
            case "p": return .togglePin
            case "n": return .newNote
            case "w": return .close
            default: return nil
            }
        }

        if flags == [.command, .shift] {
            return key == "a" ? .archiveNote : nil
        }

        if flags == [.command, .option] {
            return key == "a" ? .openLibrary : nil
        }

        return nil
    }
}

/// Keeps read-only archive previews and unfocused editors from mutating the
/// store through keyboard shortcuts.
enum StickyNoteEditPolicy {
    static func canHandleEditorAction(isEditable: Bool, isFirstResponder: Bool) -> Bool {
        isEditable && isFirstResponder
    }

    static func allowsCardMutation(isReadOnly: Bool) -> Bool {
        !isReadOnly
    }
}

@available(macOS 15.0, *)
struct StickyNoteCardActions {
    var onPinToggle: () -> Void = {}
    var onArchive: () -> Void = {}
    var onNewNote: () -> Void = {}
    var onDeleteNote: () -> Void = {}
    var onOpenLibrary: () -> Void = {}
    var onClose: () -> Void = {}
    var onModalPanelVisibilityChanged: (Bool) -> Void = { _ in }
    /// Accordion decks pass a collapse closure; pinned and standalone cards
    /// leave it nil so no collapse button is shown.
    var onCollapse: (() -> Void)? = nil
}

// MARK: - Pure task input rules

/// Small, testable rules shared by `TaskTextView`. Keeping them pure means the
/// keyboard edge cases can be exercised without an AppKit window.
enum StickyTaskInputLogic {
    private static let markdownPrefix = try! NSRegularExpression(
        pattern: "^([ \\t]*)[-*][ \\t]+\\[([ xX]?)\\]$"
    )

    /// `- [ ]` → `☐ `, `- [x]` / `- [X]` → `☑ `, preserving indentation.
    /// Returns nil when the text is not a complete Markdown task prefix.
    static func convertedMarkdownPrefix(_ prefix: String) -> String? {
        let ns = prefix as NSString
        guard let match = markdownPrefix.firstMatch(
            in: prefix,
            range: NSRange(location: 0, length: ns.length)
        ) else { return nil }
        let indent = ns.substring(with: match.range(at: 1))
        let mark = ns.substring(with: match.range(at: 2))
        return indent + (mark.isEmpty || mark == " " ? StickyTasks.openPrefix : StickyTasks.donePrefix)
    }

    /// Clicking a checkbox flips ☐ ↔ ☑ (and Markdown task markers likewise).
    static func toggledTaskLine(_ line: String) -> String {
        StickyTasks.toggleMarkdownOrTaskPrefix(line)
    }

    /// Return continues a non-empty task list with a fresh open item; an empty
    /// task line yields "" so the caller can clear the marker and exit the list.
    static func newlineContinuation(for line: String) -> String? {
        let indent = String(line.prefix(while: { $0 == " " || $0 == "\t" }))
        let trimmed = String(line.dropFirst(indent.count))
        guard StickyTasks.marker(of: trimmed) != nil else { return nil }
        let body = StickyTasks.stripped(trimmed)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if body.isEmpty { return indent }
        return "\n" + indent + StickyTasks.openPrefix
    }
}

// MARK: - Bridge to the underlying NSTextView (⌘F, checkbox toggle)

@available(macOS 15.0, *)
final class StickyEditorBridge: ObservableObject {
    weak var textView: NSTextView?
    @Published var matchCount = 0

    func recount(_ query: String) {
        guard let textView, !query.isEmpty else {
            matchCount = 0
            return
        }
        let ns = textView.string as NSString
        var count = 0
        var location = 0
        while location < ns.length {
            let range = ns.range(
                of: query,
                options: [.caseInsensitive],
                range: NSRange(location: location, length: ns.length - location)
            )
            if range.location == NSNotFound { break }
            count += 1
            location = range.location + max(1, range.length)
        }
        matchCount = count
    }

    func findNext(_ query: String, forward: Bool = true) {
        guard let textView, !query.isEmpty else { return }
        let ns = textView.string as NSString
        let selection = textView.selectedRange()
        var found: NSRange

        if forward {
            let start = min(ns.length, NSMaxRange(selection))
            found = ns.range(
                of: query,
                options: [.caseInsensitive],
                range: NSRange(location: start, length: ns.length - start)
            )
            if found.location == NSNotFound {
                found = ns.range(of: query, options: [.caseInsensitive])
            }
        } else {
            found = ns.range(
                of: query,
                options: [.caseInsensitive, .backwards],
                range: NSRange(location: 0, length: selection.location)
            )
            if found.location == NSNotFound {
                found = ns.range(of: query, options: [.caseInsensitive, .backwards])
            }
        }
        guard found.location != NSNotFound else { return }
        textView.setSelectedRange(found)
        textView.scrollRangeToVisible(found)
        textView.showFindIndicator(for: found)
    }

    /// Turn the caret's line into a task, flip it, or strip the checkbox off.
    func toggleTaskLine() {
        guard let textView, let storage = textView.textStorage else { return }
        let ns = textView.string as NSString
        let caret = min(textView.selectedRange().location, ns.length)
        let line = ns.lineRange(for: NSRange(location: caret, length: 0))
        let text = ns.substring(with: line)

        let indentRange = (text as NSString).range(of: "^[ \\t]*", options: .regularExpression)
        let indent = indentRange.location != NSNotFound
            ? (text as NSString).substring(with: indentRange)
            : ""
        let trimmed = String(text.dropFirst(indent.count))

        if StickyTasks.isTask(trimmed) {
            let marker = StickyTasks.marker(of: trimmed)!
            if marker == StickyTasks.open {
                let markerRange = NSRange(location: line.location + indent.count, length: 1)
                guard textView.shouldChangeText(
                    in: markerRange,
                    replacementString: String(StickyTasks.done)
                ) else { return }
                storage.replaceCharacters(in: markerRange, with: String(StickyTasks.done))
            } else {
                var length = 1
                if trimmed.count > 1, trimmed[trimmed.index(after: trimmed.startIndex)] == " " {
                    length = 2
                }
                let removeRange = NSRange(location: line.location + indent.count, length: length)
                guard textView.shouldChangeText(in: removeRange, replacementString: "") else { return }
                storage.replaceCharacters(in: removeRange, with: "")
            }
        } else {
            let insertRange = NSRange(location: line.location + indent.count, length: 0)
            guard textView.shouldChangeText(
                in: insertRange,
                replacementString: StickyTasks.openPrefix
            ) else { return }
            storage.replaceCharacters(in: insertRange, with: StickyTasks.openPrefix)
        }
        textView.didChangeText()
    }

    func focusText() {
        guard let textView else { return }
        textView.window?.makeFirstResponder(textView)
    }

    var isComposing: Bool {
        textView?.hasMarkedText() ?? false
    }
}

/// Collapses glyphs carrying `.notyHidden` to nothing. This is the only way to
/// hide characters without deleting them: colouring them clear still leaves
/// their width behind, and the caret still walks through them.
@available(macOS 15.0, *)
final class HidingLayoutManager: NSLayoutManager {
    override func setGlyphs(_ glyphs: UnsafePointer<CGGlyph>,
                            properties props: UnsafePointer<NSLayoutManager.GlyphProperty>,
                            characterIndexes charIndexes: UnsafePointer<Int>,
                            font aFont: NSFont,
                            forGlyphRange glyphRange: NSRange) {
        guard let storage = textStorage else {
            super.setGlyphs(glyphs, properties: props, characterIndexes: charIndexes,
                            font: aFont, forGlyphRange: glyphRange)
            return
        }
        var edited = Array(UnsafeBufferPointer(start: props, count: glyphRange.length))
        var changed = false
        for index in 0..<glyphRange.length {
            let characterIndex = charIndexes[index]
            guard characterIndex < storage.length else { continue }
            if storage.attribute(.notyHidden, at: characterIndex, effectiveRange: nil) != nil {
                edited[index] = .null
                changed = true
            }
        }
        guard changed else {
            super.setGlyphs(glyphs, properties: props, characterIndexes: charIndexes,
                            font: aFont, forGlyphRange: glyphRange)
            return
        }
        edited.withUnsafeBufferPointer { buffer in
            super.setGlyphs(glyphs, properties: buffer.baseAddress!, characterIndexes: charIndexes,
                            font: aFont, forGlyphRange: glyphRange)
        }
    }
}

// MARK: - NSTextView wrapper

/// A leading ☐ / ☑ is a real checkbox: clicking it toggles, Return carries the
/// list on, and finished lines get struck through by the style engine.
@available(macOS 15.0, *)
final class TaskTextView: NSTextView {
    var onFindRequest: (() -> Void)?
    var imageStore: StickyImageStore?
    var imageManager: NoteImageOverlayManager?
    var onToggleTask: (() -> Void)?
    var onShortcut: ((StickyNoteShortcutAction) -> Bool)?
    var onEscape: (() -> Bool)?
    var onModalPanelVisibilityChanged: ((Bool) -> Void)?

    override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
        registerForDraggedTypes([.fileURL, .tiff, .png])
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes([.fileURL, .tiff, .png])
    }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if flags == [.control],
           let action = StickyNoteShortcutAction.resolve(
               key: event.charactersIgnoringModifiers?.lowercased() ?? "",
               keyCode: event.keyCode,
               modifiers: event.modifierFlags
           ),
           action == .biggerText || action == .smallerText {
            StickyNotesDisplayPrefs.shared.stepFontSize(by: action == .biggerText ? 1.5 : -1.5)
            return
        }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        if onEscape?() == true { return }
        super.cancelOperation(sender)
    }

    // MARK: Images

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(NSText.paste(_:))
            || item.action == #selector(NSTextView.pasteAsPlainText(_:)) {
            if StickyImagePasteboard.canProvideImage(.general) { return true }
        }
        return super.validateUserInterfaceItem(item)
    }

    override func paste(_ sender: Any?) {
        if let store = imageStore {
            let ids = StickyImagePasteboard.imageIDs(from: .general, into: store)
            if !ids.isEmpty {
                insertImageIDs(ids)
                return
            }
        }
        super.paste(sender)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if StickyImagePasteboard.canProvideImage(sender.draggingPasteboard) {
            return .copy
        }
        return super.draggingEntered(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if let store = imageStore {
            let ids = StickyImagePasteboard.imageIDs(from: sender.draggingPasteboard, into: store)
            if !ids.isEmpty {
                insertImageIDs(ids)
                return true
            }
        }
        return super.performDragOperation(sender)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu()
        let item = NSMenuItem(
            title: L("插入图片…", "Insert Image…", "Вставить изображение…"),
            action: #selector(insertImageFromPanel(_:)),
            keyEquivalent: ""
        )
        item.target = self
        menu.insertItem(item, at: 0)
        if menu.numberOfItems > 1 {
            menu.insertItem(NSMenuItem.separator(), at: 1)
        }
        return menu
    }

    @objc private func insertImageFromPanel(_ sender: Any?) {
        guard let store = imageStore else { return }
        onModalPanelVisibilityChanged?(true)
        defer { onModalPanelVisibilityChanged?(false) }
        let panel = NSOpenPanel()
        panel.title = L("插入图片", "Insert Image", "Вставить изображение")
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK else { return }
        let ids = panel.urls.compactMap { StickyImagePasteboard.saveFile(at: $0, into: store) }
        insertImageIDs(ids)
    }

    private func insertImageIDs(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        let tokens = ids.map { StickyImageTokenParser.token(id: $0, width: nil) }
            .joined(separator: "\n")
        let range = selectedRange()
        let insertion = StickyImageEditing.paddedInsertion(
            tokens: tokens,
            in: string as NSString,
            replacing: range
        )
        guard shouldChangeText(in: range, replacementString: insertion) else { return }
        insertText(insertion, replacementRange: range)
    }

    override func deleteBackward(_ sender: Any?) {
        if let imageManager, imageManager.deleteTokenBeforeCaret() { return }
        super.deleteBackward(sender)
    }

    override func deleteForward(_ sender: Any?) {
        if let imageManager, imageManager.deleteTokenAfterCaret() { return }
        super.deleteForward(sender)
    }

    override func moveLeft(_ sender: Any?) {
        if imageManager?.selectedImageID != nil,
           imageManager?.selectAdjacentImage(forward: false) == true { return }
        super.moveLeft(sender)
    }

    override func moveRight(_ sender: Any?) {
        if imageManager?.selectedImageID != nil,
           imageManager?.selectAdjacentImage(forward: true) == true { return }
        super.moveRight(sender)
    }

    override func insertNewline(_ sender: Any?) {
        if handleListAutoContinuationOnNewline() { return }
        super.insertNewline(sender)
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        super.insertText(string, replacementRange: replacementRange)
        let inserted = (string as? String)
            ?? (string as? NSAttributedString)?.string
            ?? ""
        if inserted == " " { convertMarkdownTaskPrefixIfNeeded() }
    }

    override func insertTab(_ sender: Any?) {
        if handleTabIndentation(shift: false) { return }
        super.insertTab(sender)
    }

    override func insertBacktab(_ sender: Any?) {
        if handleTabIndentation(shift: true) { return }
        super.insertBacktab(sender)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if isEditable, toggleBox(at: point) { return }
        if event.modifierFlags.contains(.command), openLink(at: point) { return }
        super.mouseDown(with: event)
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        guard let layoutManager, let textContainer, let storage = textStorage else { return }
        let ns = storage.mutableString
        guard ns.length > 0, !visibleRect.isEmpty else { return }

        let origin = textContainerOrigin
        var containerVisible = visibleRect
        containerVisible.origin.x -= origin.x
        containerVisible.origin.y -= origin.y
        let visibleGlyphs = layoutManager.glyphRange(forBoundingRect: containerVisible, in: textContainer)
        let visibleCharacters = layoutManager.characterRange(
            forGlyphRange: visibleGlyphs,
            actualGlyphRange: nil
        )
        let safeLocation = min(visibleCharacters.location, ns.length)
        let safeLength = min(visibleCharacters.length, ns.length - safeLocation)
        let visibleRange = NSRange(location: safeLocation, length: safeLength)

        ns.enumerateSubstrings(in: visibleRange, options: .byLines) { line, lineRange, _, _ in
            guard let line, StickyTasks.isTask(line) else { return }
            let lineText = line as NSString
            let indentRange = lineText.range(of: "^[ \\t]*", options: .regularExpression)
            let indentCount = indentRange.location != NSNotFound ? indentRange.length : 0
            let glyphs = layoutManager.glyphRange(
                forCharacterRange: NSRange(location: lineRange.location + indentCount, length: 1),
                actualCharacterRange: nil
            )
            var box = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
            box.origin.x += origin.x
            box.origin.y += origin.y
            self.addCursorRect(box.insetBy(dx: -4, dy: -3), cursor: .pointingHand)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard let action = StickyNoteShortcutAction.resolve(
            key: event.charactersIgnoringModifiers?.lowercased() ?? "",
            keyCode: event.keyCode,
            modifiers: event.modifierFlags
        ) else {
            return super.performKeyEquivalent(with: event)
        }
        // Editor chords must not fire while a title/find/search field owns the
        // keyboard, and never on a read-only archive preview.
        if action.isEditorOnly,
           !StickyNoteEditPolicy.canHandleEditorAction(
               isEditable: isEditable,
               isFirstResponder: window?.firstResponder === self
           ) {
            return super.performKeyEquivalent(with: event)
        }
        switch action {
        case .bold:
            wrapSelection(prefix: "**", suffix: "**", placeholder: L("粗体", "bold", "жирный"))
        case .italic:
            wrapSelection(prefix: "*", suffix: "*", placeholder: L("斜体", "italic", "курсив"))
        case .code:
            wrapSelection(prefix: "`", suffix: "`", placeholder: L("代码", "code", "код"))
        case .link:
            wrapSelection(
                prefix: "[",
                suffix: "](https://)",
                placeholder: L("链接文字", "link text", "текст ссылки")
            )
        case .toggleTask:
            onToggleTask?()
        default:
            if onShortcut?(action) == true { return true }
            return super.performKeyEquivalent(with: event)
        }
        return true
    }

    // MARK: Private helpers

    private func wrapSelection(prefix: String, suffix: String, placeholder: String) {
        guard let storage = textStorage else { return }
        let range = selectedRange()
        let selected = (string as NSString).substring(with: range)
        let inner = selected.isEmpty ? placeholder : selected
        let replacement = prefix + inner + suffix
        guard shouldChangeText(in: range, replacementString: replacement) else { return }
        storage.replaceCharacters(in: range, with: replacement)
        didChangeText()
        if selected.isEmpty {
            setSelectedRange(NSRange(
                location: range.location + (prefix as NSString).length,
                length: (placeholder as NSString).length
            ))
        } else {
            setSelectedRange(NSRange(location: range.location, length: (replacement as NSString).length))
        }
    }

    private func convertMarkdownTaskPrefixIfNeeded() {
        guard let storage = textStorage else { return }
        let caret = selectedRange()
        guard caret.length == 0 else { return }
        let ns = string as NSString
        let safe = min(caret.location, ns.length)
        let line = ns.lineRange(for: NSRange(location: safe, length: 0))
        guard safe > line.location else { return }
        let prefix = ns.substring(with: NSRange(location: line.location, length: safe - line.location))
        let withoutSpace = prefix.hasSuffix(" ") ? String(prefix.dropLast()) : prefix
        guard let converted = StickyTaskInputLogic.convertedMarkdownPrefix(withoutSpace) else { return }

        let replaceRange = NSRange(location: line.location, length: (prefix as NSString).length)
        guard shouldChangeText(in: replaceRange, replacementString: converted) else { return }
        storage.replaceCharacters(in: replaceRange, with: converted)
        didChangeText()
        setSelectedRange(NSRange(
            location: line.location + (converted as NSString).length,
            length: 0
        ))
    }

    /// Returns true when the click landed on a checkbox and was consumed.
    private func toggleBox(at point: NSPoint) -> Bool {
        guard let layoutManager, let textContainer, let storage = textStorage else { return false }
        let ns = string as NSString
        guard ns.length > 0 else { return false }

        let index = min(characterIndexForInsertion(at: point), max(0, ns.length - 1))
        let line = ns.lineRange(for: NSRange(location: index, length: 0))
        guard line.length > 0 else { return false }

        let lineText = ns.substring(with: line)
        let indentRange = (lineText as NSString).range(of: "^[ \\t]*", options: .regularExpression)
        let indentCount = indentRange.location != NSNotFound ? indentRange.length : 0
        guard line.length > indentCount else { return false }

        let first = ns.character(at: line.location + indentCount)
        guard first == StickyTasks.open.unicodeScalars.first!.value ||
              first == StickyTasks.done.unicodeScalars.first!.value else { return false }

        let glyphs = layoutManager.glyphRange(
            forCharacterRange: NSRange(location: line.location + indentCount, length: 1),
            actualCharacterRange: nil
        )
        var box = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
        box.origin.x += textContainerOrigin.x
        box.origin.y += textContainerOrigin.y
        guard box.insetBy(dx: -4, dy: -3).contains(point) else { return false }

        let target = NSRange(location: line.location + indentCount, length: 1)
        let flipped = String(
            first == StickyTasks.open.unicodeScalars.first!.value
                ? StickyTasks.done
                : StickyTasks.open
        )
        guard shouldChangeText(in: target, replacementString: flipped) else { return true }
        storage.replaceCharacters(in: target, with: flipped)
        didChangeText()
        return true
    }

    private func openLink(at point: NSPoint) -> Bool {
        guard let storage = textStorage, storage.length > 0 else { return false }
        let index = min(characterIndexForInsertion(at: point), storage.length - 1)
        guard let value = storage.attribute(.link, at: index, effectiveRange: nil) else { return false }
        let raw = (value as? URL)?.absoluteString ?? value as? String
        guard let raw, let url = EditorStyleEngine.openableURL(raw) else { return false }
        NSWorkspace.shared.open(url)
        return true
    }

    private func handleListAutoContinuationOnNewline() -> Bool {
        guard let storage = textStorage else { return false }
        let ns = string as NSString
        let selection = selectedRange()
        guard selection.length == 0 else { return false }
        let lineRange = ns.lineRange(for: NSRange(location: min(selection.location, ns.length), length: 0))
        let contentsRange = ns.range(of: "\n", options: [], range: lineRange)
        let contentEnd = contentsRange.location == NSNotFound ? NSMaxRange(lineRange) : contentsRange.location
        let contentRange = NSRange(
            location: lineRange.location,
            length: max(0, contentEnd - lineRange.location)
        )
        let lineText = ns.substring(with: contentRange)

        // 1. Task checklist. The pure helper owns the continuation rules.
        if let continuation = StickyTaskInputLogic.newlineContinuation(for: lineText) {
            if continuation.isEmpty {
                let replacement = ""
                if shouldChangeText(in: contentRange, replacementString: replacement) {
                    storage.replaceCharacters(in: contentRange, with: replacement)
                    didChangeText()
                    setSelectedRange(NSRange(location: contentRange.location, length: 0))
                    return true
                }
            } else if shouldChangeText(in: selection, replacementString: continuation) {
                storage.replaceCharacters(in: selection, with: continuation)
                didChangeText()
                setSelectedRange(NSRange(
                    location: selection.location + (continuation as NSString).length,
                    length: 0
                ))
                return true
            }
        }

        // 2. Unordered bullet list.
        let bulletPattern = try! NSRegularExpression(pattern: "^([ \\t]*)([-*+])[ \\t]+(.*)$")
        if let match = bulletPattern.firstMatch(
            in: lineText,
            range: NSRange(location: 0, length: (lineText as NSString).length)
        ) {
            let indent = (lineText as NSString).substring(with: match.range(at: 1))
            let bullet = (lineText as NSString).substring(with: match.range(at: 2))
            let body = (lineText as NSString).substring(with: match.range(at: 3))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let replacement = body.isEmpty ? indent : "\n\(indent)\(bullet) "
            if shouldChangeText(in: selection, replacementString: replacement) {
                storage.replaceCharacters(in: selection, with: replacement)
                didChangeText()
                setSelectedRange(NSRange(
                    location: selection.location + (replacement as NSString).length,
                    length: 0
                ))
                return true
            }
        }

        return false
    }

    private func handleTabIndentation(shift: Bool) -> Bool {
        guard let storage = textStorage else { return false }
        let ns = string as NSString
        let selection = selectedRange()
        let lineRange = ns.lineRange(for: NSRange(location: min(selection.location, ns.length), length: 0))
        let contentsRange = ns.range(of: "\n", options: [], range: lineRange)
        let contentEnd = contentsRange.location == NSNotFound ? NSMaxRange(lineRange) : contentsRange.location
        let contentRange = NSRange(
            location: lineRange.location,
            length: max(0, contentEnd - lineRange.location)
        )
        let lineText = ns.substring(with: contentRange)

        let bulletOrTaskPattern = try! NSRegularExpression(
            pattern: "^([ \\t]*)([-*+]|[\u{2610}\u{2611}])[ \\t]+(.*)$"
        )
        guard let match = bulletOrTaskPattern.firstMatch(
            in: lineText,
            range: NSRange(location: 0, length: (lineText as NSString).length)
        ) else { return false }

        let indent = (lineText as NSString).substring(with: match.range(at: 1))
        let marker = (lineText as NSString).substring(with: match.range(at: 2))
        let rest = (lineText as NSString).substring(with: match.range(at: 3))
        let newIndent: String
        if !shift {
            newIndent = indent + "  "
        } else if indent.hasPrefix("\t") {
            newIndent = String(indent.dropFirst())
        } else if indent.hasPrefix("  ") {
            newIndent = String(indent.dropFirst(2))
        } else if !indent.isEmpty {
            newIndent = String(indent.dropFirst())
        } else {
            return true
        }

        let newLine = "\(newIndent)\(marker) \(rest)"
        guard shouldChangeText(in: contentRange, replacementString: newLine) else { return true }
        let delta = (newLine as NSString).length - contentRange.length
        storage.replaceCharacters(in: contentRange, with: newLine)
        didChangeText()
        setSelectedRange(NSRange(location: max(0, selection.location + delta), length: 0))
        return true
    }
}

@available(macOS 15.0, *)
struct StickyNoteTextView: NSViewRepresentable {
    @Binding var text: String
    let ink: NSColor
    let bridge: StickyEditorBridge
    var autofocus: Bool = false
    var fontSize: CGFloat = 13.5
    var markdownEnabled: Bool = true
    var textDirection: StickyNoteTextDirection = .automatic
    var styleToken: String = ""
    var imageStore: StickyImageStore?
    var fontName: String = ""
    var isReadOnly: Bool = false
    var onFindRequest: () -> Void = {}
    var onToggleTask: (() -> Void)?
    var onShortcut: ((StickyNoteShortcutAction) -> Bool)?
    var onEscape: (() -> Bool)?
    var onModalPanelVisibilityChanged: ((Bool) -> Void)?

    static func bodyFont(_ size: CGFloat) -> NSFont {
        StickyNotesInk.body(size)
    }

    static func bodyFont(_ size: CGFloat, fontName: String) -> NSFont {
        StickyNotesInk.body(size, fontName: fontName)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder

        // Explicit TextKit 1 stack: NSLayoutManager must be consulted for the
        // hidden-syntax glyph collapsing to work.
        let storage = NSTextStorage()
        let layout = HidingLayoutManager()
        let container = NSTextContainer(
            size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        )
        container.widthTracksTextView = true
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)

        let textView = TaskTextView(frame: .zero, textContainer: container)
        textView.autoresizingMask = [.width]
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.textContainer?.widthTracksTextView = true
        textView.minSize = .zero
        textView.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isEditable = !isReadOnly
        textView.drawsBackground = false
        textView.font = Self.bodyFont(fontSize, fontName: fontName)
        textView.textColor = ink
        textView.insertionPointColor = ink
        textView.textContainerInset = NSSize(width: 12, height: 6)
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isContinuousSpellCheckingEnabled = true
        textView.linkTextAttributes = [
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .cursor: NSCursor.pointingHand
        ]
        textView.onFindRequest = onFindRequest
        textView.onToggleTask = onToggleTask
        textView.onShortcut = onShortcut
        textView.onEscape = onEscape
        textView.onModalPanelVisibilityChanged = onModalPanelVisibilityChanged
        textView.imageStore = imageStore
        textView.string = text
        scroll.documentView = textView
        bridge.textView = textView

        let manager = imageStore.map { NoteImageOverlayManager(imageStore: $0) }
        textView.imageManager = manager
        context.coordinator.imageManager = manager

        let activeLine = EditorStyleEngine.lineRange(
            containing: textView.selectedRange().location,
            in: storage.mutableString
        )
        Self.applyStyles(
            to: textView,
            ranges: [NSRange(location: 0, length: storage.length)],
            revealing: activeLine,
            ink: ink,
            size: fontSize,
            markdownEnabled: markdownEnabled,
            textDirection: textDirection,
            fontName: fontName
        )
        Self.applyTextDirection(textDirection, to: textView)
        context.coordinator.attach(to: textView)
        manager?.attach(to: textView, scrollView: scroll)
        manager?.refresh()
        if autofocus {
            DispatchQueue.main.async { textView.window?.makeFirstResponder(textView) }
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let textView = scroll.documentView as? NSTextView else { return }
        context.coordinator.parent = self
        if let taskView = textView as? TaskTextView {
            taskView.onFindRequest = onFindRequest
            taskView.onToggleTask = onToggleTask
            taskView.onShortcut = onShortcut
            taskView.onEscape = onEscape
            taskView.onModalPanelVisibilityChanged = onModalPanelVisibilityChanged
            taskView.imageStore = imageStore
            taskView.isEditable = !isReadOnly
        }
        context.coordinator.synchronize(textView)
        Self.applyTextDirection(textDirection, to: textView)
        if bridge.textView !== textView { bridge.textView = textView }
    }

    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
        guard let textView = scroll.documentView as? NSTextView else { return }
        textView.delegate = nil
        textView.textStorage?.delegate = nil
        textView.undoManager?.removeAllActions()
    }

    static func applyTextDirection(_ direction: StickyNoteTextDirection, to textView: NSTextView) {
        guard direction != .automatic else { return }
        textView.baseWritingDirection = direction.writingDirection
        textView.alignment = direction.alignment
    }

    static func applyStyles(to textView: NSTextView,
                            ranges: [NSRange],
                            revealing activeLine: NSRange?,
                            ink: NSColor,
                            size: CGFloat,
                            markdownEnabled: Bool,
                            textDirection: StickyNoteTextDirection,
                            fontName: String = "") {
        EditorStyleEngine.apply(
            to: textView,
            ranges: ranges,
            revealing: activeLine,
            ink: ink,
            size: size,
            markdownEnabled: markdownEnabled,
            textDirection: textDirection,
            bodyFont: { StickyNotesInk.body($0, fontName: fontName) },
            isCompletedTask: { StickyTasks.marker(of: $0) == StickyTasks.done }
        )
    }

    final class Coordinator: NSObject, NSTextViewDelegate, NSTextStorageDelegate {
        var parent: StickyNoteTextView

        private var edits = EditorEditAccumulator()
        private var lastLine = NSRange(location: NSNotFound, length: 0)
        private var isApplyingStyles = false
        private var needsFullPass = false
        private var appliedStyle: String?
        var imageManager: NoteImageOverlayManager?

        init(_ parent: StickyNoteTextView) {
            self.parent = parent
        }

        func attach(to textView: NSTextView) {
            textView.textStorage?.delegate = self
            lastLine = activeLine(in: textView)
            rememberConfiguration()
        }

        func synchronize(_ textView: NSTextView) {
            if textView.string != parent.text {
                // SwiftUI can update around every IME composition event. Never
                // replace the native string while the input method owns it.
                guard !textView.hasMarkedText() else {
                    needsFullPass = true
                    return
                }
                let selection = textView.selectedRange()
                isApplyingStyles = true
                textView.string = parent.text
                edits.clear()
                textView.setSelectedRange(clamped(selection, to: textView.string.utf16.count))
                isApplyingStyles = false
                needsFullPass = true
            }
            if configurationChanged() { needsFullPass = true }
            if needsFullPass { applyFullPassIfSafe(to: textView) }
        }

        func textStorage(_ textStorage: NSTextStorage,
                         didProcessEditing editedMask: NSTextStorageEditActions,
                         range editedRange: NSRange,
                         changeInLength delta: Int) {
            guard !isApplyingStyles, editedMask.contains(.editedCharacters) else { return }
            edits.record(editedRange)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard !isApplyingStyles,
                  let textView = notification.object as? NSTextView,
                  !textView.hasMarkedText() else { return }
            // Wait for textDidChange to do the single incremental pass after
            // the edit notification completes.
            guard !edits.hasPendingEdits else { return }
            let line = activeLine(in: textView)
            guard parent.markdownEnabled else {
                lastLine = line
                return
            }
            guard line.location != lastLine.location else { return }
            let previous = lastLine
            lastLine = line
            applyIncremental([previous, line], to: textView, invalidateCursors: false)
        }

        func textDidChange(_ notification: Notification) {
            guard !isApplyingStyles,
                  let textView = notification.object as? NSTextView else { return }
            parent.text = textView.string

            // Binding updates are safe during composition; attributes, layout,
            // cursor rectangles and selection writes are deferred.
            guard !textView.hasMarkedText() else { return }

            if needsFullPass {
                applyFullPassIfSafe(to: textView)
                return
            }
            let dirty = consumeEdits(in: textView)
            if !dirty.isEmpty {
                applyIncremental(dirty, to: textView, invalidateCursors: true)
            } else {
                lastLine = activeLine(in: textView)
            }
        }

        private func consumeEdits(in textView: NSTextView) -> [NSRange] {
            guard let storage = textView.textStorage else { return [] }
            return edits.consume(
                in: storage.mutableString,
                hasMarkedText: textView.hasMarkedText()
            )
        }

        private func applyIncremental(_ ranges: [NSRange], to textView: NSTextView,
                                      invalidateCursors: Bool) {
            guard !textView.hasMarkedText(), !ranges.isEmpty else { return }
            let line = activeLine(in: textView)
            isApplyingStyles = true
            StickyNoteTextView.applyStyles(
                to: textView,
                ranges: ranges,
                revealing: line,
                ink: parent.ink,
                size: parent.fontSize,
                markdownEnabled: parent.markdownEnabled,
                textDirection: parent.textDirection,
                fontName: parent.fontName
            )
            isApplyingStyles = false
            lastLine = line
            imageManager?.refresh()
            if invalidateCursors { textView.window?.invalidateCursorRects(for: textView) }
        }

        private func applyFullPassIfSafe(to textView: NSTextView) {
            guard !textView.hasMarkedText(), let storage = textView.textStorage else {
                needsFullPass = true
                return
            }
            let font = StickyNoteTextView.bodyFont(parent.fontSize, fontName: parent.fontName)
            let line = activeLine(in: textView)
            isApplyingStyles = true
            textView.textColor = parent.ink
            textView.insertionPointColor = parent.ink
            textView.font = font
            StickyNoteTextView.applyStyles(
                to: textView,
                ranges: [NSRange(location: 0, length: storage.length)],
                revealing: line,
                ink: parent.ink,
                size: parent.fontSize,
                markdownEnabled: parent.markdownEnabled,
                textDirection: parent.textDirection,
                fontName: parent.fontName
            )
            isApplyingStyles = false
            edits.clear()
            lastLine = line
            needsFullPass = false
            rememberConfiguration()
            imageManager?.refresh()
            textView.window?.invalidateCursorRects(for: textView)
        }

        private func activeLine(in textView: NSTextView) -> NSRange {
            guard let storage = textView.textStorage else {
                return NSRange(location: 0, length: 0)
            }
            return EditorStyleEngine.lineRange(
                containing: textView.selectedRange().location,
                in: storage.mutableString
            )
        }

        private func configurationChanged() -> Bool {
            appliedStyle != configurationToken
        }

        private func rememberConfiguration() {
            appliedStyle = configurationToken
        }

        private var configurationToken: String {
            "\(parent.styleToken)|\(parent.textDirection.rawValue)|\(parent.fontName)"
        }

        private func clamped(_ selection: NSRange, to length: Int) -> NSRange {
            let location = min(selection.location == NSNotFound ? length : selection.location, length)
            return NSRange(
                location: location,
                length: min(selection.length, length - location)
            )
        }
    }
}

// MARK: - Text direction menu

@available(macOS 15.0, *)
struct StickyNoteTextDirectionMenu: View {
    let direction: StickyNoteTextDirection
    var foreground: Color = .primary
    let onSelect: (StickyNoteTextDirection) -> Void

    var body: some View {
        Menu {
            ForEach(StickyNoteTextDirection.allCases) { option in
                Button {
                    onSelect(option)
                } label: {
                    Label(option.title, systemImage: option.symbol ?? "textformat")
                }
            }
        } label: {
            Image(systemName: direction.symbol ?? "textformat")
                .font(StickyNotesInk.bodyFont(10.5).weight(.semibold))
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .foregroundStyle(foreground.opacity(0.55))
        .fixedSize()
        .help(L("文本方向", "Text Direction", "Направление текста"))
    }
}

// MARK: - Card

@available(macOS 15.0, *)
struct StickyNoteCardView: View {
    let noteID: String
    @ObservedObject var store: StickyNotesStore
    @Binding var isFinding: Bool
    var autofocus: Bool = false
    var showsSpine: Bool = true
    var showsHeader: Bool = true
    var showsShadow: Bool = true
    var isDraggableHeader: Bool = false
    var showsCloseButton: Bool = true
    var isReadOnlyArchive: Bool = false
    var actions: StickyNoteCardActions?

    // Legacy closures retained so existing call sites keep compiling while the
    // deck and pinned cards move to `StickyNoteCardActions`.
    var onPinToggle: () -> Void = {}
    var onNewNote: () -> Void = {}
    var onDeleteNote: () -> Void = {}
    var onClose: () -> Void = {}

    @StateObject private var bridge = StickyEditorBridge()
    @ObservedObject private var prefs = StickyNotesDisplayPrefs.shared
    @State private var findQuery = ""
    @State private var now = Date()
    @FocusState private var titleFocused: Bool
    @FocusState private var findFocused: Bool
    @State private var titleHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let statusTimer = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    private var resolvedActions: StickyNoteCardActions {
        if let actions { return actions }
        return StickyNoteCardActions(
            onPinToggle: onPinToggle,
            onNewNote: onNewNote,
            onDeleteNote: onDeleteNote,
            onClose: onClose
        )
    }

    private var note: StickyNote? { store.note(id: noteID) }

    private var textBinding: Binding<String> {
        Binding(
            get: { store.note(id: noteID)?.body ?? "" },
            set: { store.updateBody(id: noteID, body: $0) }
        )
    }

    private var showsTitleBox: Bool {
        titleHovered || titleFocused
    }

    private func titleBoxWidth(for note: StickyNote) -> CGFloat {
        StickyNoteTitleBox.width(
            for: note.title.isEmpty ? note.displayTitle : note.title,
            fontName: prefs.fontName
        )
    }

    private var titleBinding: Binding<String> {
        Binding(
            get: { store.note(id: noteID)?.title ?? "" },
            set: { store.updateTitle(id: noteID, title: $0) }
        )
    }

    var body: some View {
        if let note {
            HStack(spacing: 0) {
                if showsSpine { spine(note) }
                sheet(note)
            }
            .background(cardBackground(note))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(note.palette.ink.opacity(0.12), lineWidth: 1)
            )
            .onReceive(statusTimer) { now = $0 }
            .onDisappear { store.flushAll() }
        }
    }

    private func cardBackground(_ note: StickyNote) -> some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [note.palette.paper, note.palette.paper.opacity(0.88)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .shadow(
                color: showsShadow ? .black.opacity(0.28) : .clear,
                radius: showsShadow ? 18 : 0,
                y: showsShadow ? 6 : 0
            )
    }

    private func spine(_ note: StickyNote) -> some View {
        Rectangle()
            .fill(note.palette.dash.opacity(0.16))
            .frame(width: 26)
            .overlay {
                Text(note.displayTitle.uppercased())
                    .font(StickyNotesInk.bodyFont(9.5).weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(note.palette.ink.opacity(0.68))
                    .frame(width: 240)
                    .rotationEffect(.degrees(90))
            }
            .clipped()
            .overlay(alignment: .trailing) {
                Rectangle()
                    .fill(.clear)
                    .overlay(
                        Path { path in
                            path.move(to: CGPoint(x: 0, y: 0))
                            path.addLine(to: CGPoint(x: 0, y: 300))
                        }
                        .stroke(
                            note.palette.ink.opacity(0.22),
                            style: StrokeStyle(lineWidth: 1, dash: [3, 4])
                        )
                    )
                    .frame(width: 1)
            }
    }

    private func sheet(_ note: StickyNote) -> some View {
        VStack(spacing: 0) {
            if showsHeader {
                header(note)
                    .background {
                        if isDraggableHeader {
                            Color.clear
                                .contentShape(Rectangle())
                                .gesture(WindowDragGesture())
                        }
                    }
            }
            if isFinding { findBar(note) }
            StickyNoteTextView(
                text: textBinding,
                ink: note.palette.inkNSColor,
                bridge: bridge,
                autofocus: autofocus,
                fontSize: prefs.fontSize,
                markdownEnabled: prefs.markdownEnabled,
                textDirection: note.textDirection,
                styleToken: "\(note.color)|\(prefs.fontSize)|\(prefs.fontName)|\(prefs.markdownEnabled)",
                imageStore: store.imageStore,
                fontName: prefs.fontName,
                isReadOnly: isReadOnlyArchive,
                onFindRequest: {
                    isFinding = true
                    DispatchQueue.main.async { findFocused = true }
                },
                onToggleTask: {
                    guard !isReadOnlyArchive else { return }
                    bridge.toggleTaskLine()
                },
                onShortcut: { handle($0, note) },
                onEscape: {
                    if isFinding {
                        isFinding = false
                        bridge.focusText()
                        return true
                    }
                    if isReadOnlyArchive { return false }
                    resolvedActions.onClose()
                    return true
                },
                onModalPanelVisibilityChanged: { visible in
                    resolvedActions.onModalPanelVisibilityChanged(visible)
                }
            )
            footer(note)
        }
    }

    private func header(_ note: StickyNote) -> some View {
        let titleBox = titleBoxWidth(for: note)
        return HStack(spacing: 6) {
            ZStack(alignment: .leading) {
                if note.title.isEmpty {
                    Text(note.displayTitle)
                        .foregroundStyle(note.palette.ink.opacity(titleFocused ? 0.32 : 0.55))
                        .lineLimit(1)
                        .allowsHitTesting(false)
                }
                TextField("", text: titleBinding)
                    .textFieldStyle(.plain)
                    .foregroundStyle(note.palette.ink.opacity(0.92))
                    .focused($titleFocused)
                    .disabled(isReadOnlyArchive)
            }
            .padding(.horizontal, 7)
            .frame(
                minWidth: StickyNoteTitleBox.minWidth,
                idealWidth: titleBox,
                maxWidth: titleBox,
                alignment: .leading
            )
            .frame(height: 22)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(note.palette.ink.opacity(0.06))
                    .opacity(showsTitleBox ? 1 : 0)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(note.palette.ink.opacity(0.16), lineWidth: 1)
                    .opacity(showsTitleBox ? 1 : 0)
            )
            .onHover { titleHovered = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: showsTitleBox)
            .font(StickyNotesInk.bodyFont(12.5, fontName: prefs.fontName).weight(.semibold))
            .tint(note.palette.ink)
            .onSubmit { bridge.focusText() }

            Spacer(minLength: 4)

            if !isReadOnlyArchive {
                StickyNoteTextDirectionMenu(
                    direction: note.textDirection,
                    foreground: note.palette.ink
                ) { store.setTextDirection(id: noteID, direction: $0) }
            }

            if !note.archived {
                iconButton(
                    note.palette.ink,
                    symbol: store.pinnedIDs.contains(noteID) ? "pin.fill" : "pin",
                    help: store.pinnedIDs.contains(noteID)
                        ? L("取消钉住", "Unpin", "Открепить")
                        : L("钉在屏幕上", "Pin on Screen", "Закрепить на экране"),
                    action: resolvedActions.onPinToggle
                )
            }
            if !isReadOnlyArchive {
                iconButton(
                    note.palette.ink,
                    symbol: "checklist",
                    help: L("切换待办", "Toggle Task", "Переключить задачу"),
                    action: { bridge.toggleTaskLine() }
                )
            }
            iconButton(
                note.palette.ink,
                symbol: "magnifyingglass",
                help: L("查找", "Find", "Найти"),
                action: {
                    isFinding.toggle()
                    if isFinding { DispatchQueue.main.async { findFocused = true } }
                    else { bridge.focusText() }
                }
            )
            if let onCollapse = resolvedActions.onCollapse {
                iconButton(
                    note.palette.ink,
                    symbol: "chevron.up",
                    help: L("收起回列表", "Collapse to List", "Свернуть в список"),
                    action: onCollapse
                )
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 32)
    }

    private func iconButton(
        _ ink: Color,
        symbol: String,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(StickyNotesInk.bodyFont(11).weight(.semibold))
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(StickyNoteHoverButtonStyle(
            shape: .roundedRect(cornerRadius: 6),
            tint: ink,
            tip: help
        ))
        .foregroundStyle(ink.opacity(0.55))
        .accessibilityLabel(help)
    }

    private func findBar(_ note: StickyNote) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(StickyNotesInk.bodyFont(10))
                .foregroundStyle(note.palette.ink.opacity(0.45))
            TextField(L("在便签中查找", "Find in Note", "Найти в заметке"), text: Binding(
                get: { findQuery },
                set: {
                    findQuery = $0
                    bridge.recount($0)
                }
            ))
            .textFieldStyle(.plain)
            .font(StickyNotesInk.bodyFont(11.5))
            .foregroundStyle(note.palette.ink)
            .focused($findFocused)
            .onSubmit { bridge.findNext(findQuery) }

            Text(bridge.matchCount == 0 ? "—" : "\(bridge.matchCount)")
                .font(StickyNotesInk.bodyFont(10).monospacedDigit())
                .foregroundStyle(note.palette.ink.opacity(0.45))
            Button { bridge.findNext(findQuery, forward: false) } label: {
                Image(systemName: "chevron.up").font(StickyNotesInk.bodyFont(9).weight(.bold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(note.palette.ink.opacity(0.55))
            Button { bridge.findNext(findQuery) } label: {
                Image(systemName: "chevron.down").font(StickyNotesInk.bodyFont(9).weight(.bold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(note.palette.ink.opacity(0.55))
        }
        .padding(.horizontal, 12)
        .frame(height: 27)
        .background(note.palette.dash.opacity(0.12))
    }

    private func footer(_ note: StickyNote) -> some View {
        HStack(spacing: 2) {
            ForEach(Array(StickyNoteColor.all.enumerated()), id: \.offset) { index, color in
                Button { store.setColor(id: noteID, color: index) } label: {
                    Circle()
                        .fill(color.dash)
                        .frame(width: 11, height: 11)
                        .overlay(
                            Circle()
                                .strokeBorder(
                                    note.palette.ink.opacity(0.55),
                                    lineWidth: index == note.color ? 1.5 : 0
                                )
                                .padding(-2)
                        )
                        .frame(width: 13, height: 13)
                        .contentShape(Circle())
                }
                .buttonStyle(StickyNoteHoverButtonStyle(shape: .circle, tint: note.palette.ink))
                .disabled(isReadOnlyArchive)
                .help(color.localizedName)
            }
            Spacer(minLength: 4)
            Text(StickySaveStatus.text(
                isSaving: store.isSaving,
                modified: note.modified,
                now: now.timeIntervalSince1970
            ))
            .font(StickyNotesInk.bodyFont(9.5))
            .foregroundStyle(note.palette.ink.opacity(0.4))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            if !note.archived && !isReadOnlyArchive {
                footerButton(
                    note,
                    symbol: "archivebox",
                    help: L("归档便签", "Archive Note", "Архивировать заметку"),
                    action: resolvedActions.onArchive
                )
            }
            footerButton(
                note,
                symbol: "rectangle.stack",
                help: L("全部便签与归档", "All Notes & Archive", "Все заметки и архив"),
                action: resolvedActions.onOpenLibrary
            )
            if !isReadOnlyArchive {
                footerButton(
                    note,
                    symbol: "plus",
                    help: L("新建便签", "New Note", "Новая заметка"),
                    action: resolvedActions.onNewNote
                )
                footerButton(
                    note,
                    symbol: "trash",
                    help: L("删除便签", "Delete Note", "Удалить заметку"),
                    action: resolvedActions.onDeleteNote
                )
            }
            if showsCloseButton {
                footerButton(
                    note,
                    symbol: "xmark",
                    help: L("关闭", "Close", "Закрыть"),
                    action: resolvedActions.onClose
                )
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 30)
    }

    private func footerButton(
        _ note: StickyNote,
        symbol: String,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(StickyNotesInk.bodyFont(10.5).weight(.semibold))
                .foregroundStyle(note.palette.ink.opacity(0.65))
                .frame(width: 20, height: 19)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(note.palette.ink.opacity(0.07))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(StickyNoteHoverButtonStyle(
            shape: .roundedRect(cornerRadius: 6),
            tint: note.palette.ink,
            tip: help
        ))
        .accessibilityLabel(help)
    }

    private func handle(_ action: StickyNoteShortcutAction, _ note: StickyNote) -> Bool {
        let actions = resolvedActions
        if !StickyNoteEditPolicy.allowsCardMutation(isReadOnly: isReadOnlyArchive) {
            switch action {
            case .find:
                isFinding = true
                DispatchQueue.main.async { findFocused = true }
                return true
            case .close:
                actions.onClose()
                return true
            case .openLibrary:
                actions.onOpenLibrary()
                return true
            default:
                return false
            }
        }
        switch action {
        case .deleteNote:
            guard !isReadOnlyArchive else { return false }
            actions.onDeleteNote()
            return true
        case .cycleColor:
            store.setColor(id: noteID, color: (note.color + 1) % StickyNoteColor.all.count)
            return true
        case .togglePin:
            guard !note.archived, !isReadOnlyArchive else { return false }
            actions.onPinToggle()
            return true
        case .newNote:
            guard !isReadOnlyArchive else { return false }
            actions.onNewNote()
            return true
        case .archiveNote:
            guard !note.archived, !isReadOnlyArchive else { return false }
            actions.onArchive()
            return true
        case .openLibrary:
            actions.onOpenLibrary()
            return true
        case .close:
            actions.onClose()
            return true
        case .find:
            isFinding = true
            DispatchQueue.main.async { findFocused = true }
            return true
        default:
            return false
        }
    }
}
