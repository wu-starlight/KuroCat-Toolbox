import AppKit
import Carbon

// Portions adapted from SuperMenu (https://github.com/wu-starlight/SuperMenu)
// Copyright (c) 2026 wu-starlight, MIT License. See THIRD_PARTY_NOTICES.md.

final class ShortcutRecorderView: NSView {
    var combo: KeyCombo? {
        didSet { needsDisplay = true }
    }
    var onChange: ((KeyCombo?) -> Void)?
    var onRecordingChanged: ((Bool) -> Void)?
    var isEditable = true {
        didSet {
            if !isEditable { window?.makeFirstResponder(nil) }
            needsDisplay = true
        }
    }

    private var isRecording = false
    private var validationIssue: KeyComboIssue?

    override var acceptsFirstResponder: Bool { isEditable }

    override var intrinsicContentSize: NSSize {
        NSSize(width: 160, height: 26)
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 1, dy: 1),
            xRadius: 6,
            yRadius: 6
        )
        (isEditable ? NSColor.controlBackgroundColor : NSColor.windowBackgroundColor).setFill()
        path.fill()

        let stroke: NSColor
        if isRecording {
            stroke = .controlAccentColor
        } else if validationIssue != nil {
            stroke = .systemRed
        } else {
            stroke = .separatorColor
        }
        stroke.setStroke()
        path.lineWidth = 1
        path.stroke()

        let text: String
        if isRecording {
            text = Self.message(for: validationIssue)
        } else if let combo {
            text = combo.display
        } else {
            text = L("未设置", "Not Set", "Не задано")
        }

        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12.5),
            .foregroundColor: isEditable ? NSColor.labelColor : NSColor.secondaryLabelColor
        ]
        let nsText = text as NSString
        let size = nsText.size(withAttributes: attributes)
        let rect = NSRect(
            x: (bounds.width - size.width) / 2,
            y: (bounds.height - size.height) / 2,
            width: size.width,
            height: size.height
        )
        nsText.draw(in: rect, withAttributes: attributes)
    }

    override func mouseDown(with event: NSEvent) {
        guard isEditable else { return }
        window?.makeFirstResponder(self)
    }

    override func becomeFirstResponder() -> Bool {
        guard isEditable else { return false }
        isRecording = true
        validationIssue = nil
        onRecordingChanged?(true)
        needsDisplay = true
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        endRecording()
        needsDisplay = true
        return super.resignFirstResponder()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            endRecording()
        }
        super.viewWillMove(toWindow: newWindow)
    }

    private func endRecording() {
        guard isRecording else { return }
        isRecording = false
        onRecordingChanged?(false)
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 || event.keyCode == 51 { // Esc / Delete
            validationIssue = nil
            combo = nil
            endRecording()
            window?.makeFirstResponder(nil)
            onChange?(nil)
            return
        }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let carbonModifiers = Self.carbonModifiers(from: flags)
        if let issue = KeyComboValidator.validate(
            keyCode: UInt32(event.keyCode),
            modifiers: carbonModifiers
        ) {
            validationIssue = issue
            NSSound.beep()
            needsDisplay = true
            return
        }

        validationIssue = nil
        let newCombo = KeyCombo(keyCode: UInt32(event.keyCode), carbonModifiers: carbonModifiers)
        combo = newCombo
        endRecording()
        window?.makeFirstResponder(nil)
        onChange?(newCombo)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isRecording else { return false }
        if event.type == .keyDown {
            keyDown(with: event)
        }
        return true
    }

    private static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var modifiers: UInt32 = 0
        if flags.contains(.control) { modifiers |= UInt32(controlKey) }
        if flags.contains(.option) { modifiers |= UInt32(optionKey) }
        if flags.contains(.shift) { modifiers |= UInt32(shiftKey) }
        if flags.contains(.command) { modifiers |= UInt32(cmdKey) }
        return modifiers
    }

    private static func message(for issue: KeyComboIssue?) -> String {
        switch issue {
        case .needsTwoModifiers:
            return L("需要两个修饰键", "Need two modifiers", "Нужны два модификатора")
        case .needsNonShiftModifier:
            return L("不能只有 ⇧", "Shift alone is not enough", "Только ⇧ недостаточно")
        case .reserved:
            return L("系统保留组合", "Reserved by macOS", "Зарезервировано macOS")
        case nil:
            return L("请按下快捷键…", "Press a shortcut…", "Нажмите сочетание…")
        }
    }
}

final class ModifierRecorderView: NSView {
    var carbonModifiers: UInt32 = 0 {
        didSet { needsDisplay = true }
    }
    var onChange: ((UInt32) -> Void)?

    private var isRecording = false
    private var changedDuringFocus = false

    override var acceptsFirstResponder: Bool { true }

    override var intrinsicContentSize: NSSize {
        NSSize(width: 160, height: 26)
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 1, dy: 1),
            xRadius: 6,
            yRadius: 6
        )
        NSColor.controlBackgroundColor.setFill()
        path.fill()
        (isRecording ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        path.lineWidth = 1
        path.stroke()

        let text: String
        if isRecording && !changedDuringFocus {
            text = L("按下修饰键…", "Press modifiers…", "Нажмите модификаторы…")
        } else {
            let modifiers = KeyComboValidator.displayModifiers(carbonModifiers)
            text = "\(modifiers) + \(L("鼠标左键", "Left Click", "Левый клик"))"
        }

        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12.5),
            .foregroundColor: NSColor.labelColor
        ]
        let nsText = text as NSString
        let size = nsText.size(withAttributes: attributes)
        nsText.draw(
            in: NSRect(
                x: (bounds.width - size.width) / 2,
                y: (bounds.height - size.height) / 2,
                width: size.width,
                height: size.height
            ),
            withAttributes: attributes
        )
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
    }

    override func becomeFirstResponder() -> Bool {
        isRecording = true
        changedDuringFocus = false
        needsDisplay = true
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        isRecording = false
        needsDisplay = true
        return super.resignFirstResponder()
    }

    override func flagsChanged(with event: NSEvent) {
        let modifiers = Self.carbonModifiers(from: event.modifierFlags)
        guard modifiers != 0 else { return }
        changedDuringFocus = true
        carbonModifiers = modifiers
        onChange?(modifiers)
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Esc
            window?.makeFirstResponder(nil)
        }
    }

    private static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var modifiers: UInt32 = 0
        if flags.contains(.control) { modifiers |= UInt32(controlKey) }
        if flags.contains(.option) { modifiers |= UInt32(optionKey) }
        if flags.contains(.shift) { modifiers |= UInt32(shiftKey) }
        if flags.contains(.command) { modifiers |= UInt32(cmdKey) }
        return modifiers
    }
}
