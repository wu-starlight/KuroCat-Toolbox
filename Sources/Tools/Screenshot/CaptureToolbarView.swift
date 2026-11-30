import AppKit

enum CaptureToolbarAction {
    case selectTool(AnnotationTool?)
    case undo
    case redo
    case save
    case pin
    case confirm
    case cancel
}

private final class ToolbarButton: NSButton {
    enum NumericKind {
        case lineWidth
        case fontSize
    }

    var onPress: (() -> Void)?
    var onHover: ((Bool) -> Void)?
    var tipText: String?
    var swatchColor: RGBAColor?
    var numericValue: CGFloat?
    var numericKind: NumericKind?
    /// Color swatches paint their own background; skip the state chrome.
    var managesBackground = true
    var isActive = false {
        didSet { refreshAppearance() }
    }

    private var isHovered = false
    private var hoverArea: NSTrackingArea?

    init(symbol: String?, title: String?, tooltip: String) {
        super.init(frame: .zero)
        self.title = title ?? ""
        if let symbol {
            let configuration = NSImage.SymbolConfiguration(pointSize: 16, weight: .regular)
            image = NSImage(
                systemSymbolName: symbol,
                accessibilityDescription: tooltip
            )?.withSymbolConfiguration(configuration)
            imagePosition = .imageOnly
            // Never upscale the symbol: otherwise every pointSize below the
            // button size renders identically, and the size setting has no effect.
            imageScaling = .scaleProportionallyDown
        }
        isBordered = false
        bezelStyle = .regularSquare
        font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        // Native tooltips sit below the screen-saver-level overlay, so the
        // toolbar draws its own tips (see CaptureToolbarView.showTip).
        tipText = tooltip
        setAccessibilityLabel(tooltip)
        wantsLayer = true
        layer?.cornerRadius = 5
        layer?.backgroundColor = NSColor.clear.cgColor
        target = self
        action = #selector(press)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverArea = area
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        refreshAppearance()
        onHover?(true)
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        refreshAppearance()
        onHover?(false)
    }

    override func highlight(_ flag: Bool) {
        super.highlight(flag)
        refreshAppearance()
    }

    func refreshAppearance() {
        guard managesBackground else { return }
        let background: NSColor
        if isActive {
            background = NSColor.systemBlue.withAlphaComponent(0.88)
        } else if isHighlighted {
            background = NSColor.controlAccentColor.withAlphaComponent(0.30)
        } else if isHovered {
            background = NSColor.controlAccentColor.withAlphaComponent(0.14)
        } else {
            background = .clear
        }
        layer?.backgroundColor = background.cgColor
        contentTintColor = isActive ? .white : .labelColor
    }

    @objc private func press() {
        onPress?()
    }
}

private final class TipLabel: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? {
        // The tip must never steal hover/mouse events from the buttons.
        nil
    }
}

private final class ToolbarBarView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.98).cgColor
        layer?.borderColor = NSColor.separatorColor.cgColor
        layer?.borderWidth = 1
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.22
        layer?.shadowRadius = 8
        layer?.shadowOffset = CGSize(width: 0, height: -2)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .arrow)
    }

    override func mouseDown(with event: NSEvent) {
        // Swallow background clicks so they never reach the canvas.
    }
}

final class CaptureToolbarView: NSView {
    var onAction: ((CaptureToolbarAction) -> Void)?
    var onStyleChanged: ((AnnotationStyle) -> Void)?

    private let mainBar = ToolbarBarView()
    private let mainStack = NSStackView()
    private let secondaryBar = ToolbarBarView()
    private let secondaryStack = NSStackView()

    private var toolButtons: [AnnotationTool: ToolbarButton] = [:]
    private var undoButton: ToolbarButton?
    private var redoButton: ToolbarButton?
    private var filledControl: NSSegmentedControl?
    private var regionControl: NSSegmentedControl?
    private var modeControl: NSSegmentedControl?
    private var intensitySlider: NSSlider?
    private var swatchButtons: [ToolbarButton] = []
    private var valueButtons: [ToolbarButton] = []
    private var tipLabel: TipLabel?

    private var currentStyle = AnnotationStyle.defaults(for: .rectangle)
    private var currentTool: AnnotationTool?
    private var currentDisplayTool: AnnotationTool?

    private static let palette: [RGBAColor] = [
        .red, .orange, .yellow, .green, .cyan, .purple, .black, .white
    ]

    private static let toolSymbols: [(AnnotationTool, String)] = [
        (.rectangle, "rectangle"),
        (.ellipse, "circle"),
        (.polyline, "line.diagonal"),
        (.arrow, "arrow.up.right"),
        (.pen, "pencil.tip"),
        (.highlighter, "highlighter"),
        (.mosaic, "checkerboard.rectangle"),
        (.text, "character"),
        (.eraser, "eraser")
    ]

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: Setup

    private func setup() {
        wantsLayer = true
        layer?.masksToBounds = false

        // The container is a transparent union of the two bars, so every
        // control (and the secondary row) lives inside the container's bounds.
        // That keeps default hit-testing, tracking areas and cursor rects
        // working without special cases.
        addSubview(mainBar)

        mainStack.orientation = .horizontal
        mainStack.alignment = .centerY
        mainStack.distribution = .fill
        mainStack.spacing = 3
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        mainBar.addSubview(mainStack)
        NSLayoutConstraint.activate([
            mainStack.leadingAnchor.constraint(equalTo: mainBar.leadingAnchor, constant: 6),
            mainStack.trailingAnchor.constraint(lessThanOrEqualTo: mainBar.trailingAnchor, constant: -6),
            mainStack.centerYAnchor.constraint(equalTo: mainBar.centerYAnchor),
            mainStack.heightAnchor.constraint(equalToConstant: 30)
        ])

        secondaryBar.isHidden = true
        secondaryBar.frame = .zero
        addSubview(secondaryBar)

        secondaryStack.orientation = .horizontal
        secondaryStack.alignment = .centerY
        secondaryStack.distribution = .fill
        secondaryStack.spacing = 4
        secondaryStack.translatesAutoresizingMaskIntoConstraints = false
        secondaryBar.addSubview(secondaryStack)
        NSLayoutConstraint.activate([
            secondaryStack.leadingAnchor.constraint(equalTo: secondaryBar.leadingAnchor, constant: 6),
            secondaryStack.trailingAnchor.constraint(lessThanOrEqualTo: secondaryBar.trailingAnchor, constant: -6),
            secondaryStack.centerYAnchor.constraint(equalTo: secondaryBar.centerYAnchor),
            secondaryStack.heightAnchor.constraint(equalToConstant: 26)
        ])

        buildMainBar()
    }

    private func buildMainBar() {
        for (tool, symbol) in Self.toolSymbols {
            let button = makeButton(symbol: symbol, title: nil, tooltip: toolTitle(tool)) { [weak self] in
                guard let self else { return }
                self.onAction?(.selectTool(self.currentToolForSelection(tool)))
            }
            toolButtons[tool] = button
            addToMain(button)
        }

        addSeparator()
        undoButton = makeButton(symbol: "arrow.uturn.backward", title: nil, tooltip: L("撤销", "Undo", "Отменить")) { [weak self] in
            self?.onAction?(.undo)
        }
        redoButton = makeButton(symbol: "arrow.uturn.forward", title: nil, tooltip: L("重做", "Redo", "Повторить")) { [weak self] in
            self?.onAction?(.redo)
        }
        addToMain(undoButton!)
        addToMain(redoButton!)

        addSeparator()
        addToMain(makeButton(symbol: "xmark", title: nil, tooltip: L("关闭截图", "Close Screenshot", "Закрыть снимок")) { [weak self] in
            self?.onAction?(.cancel)
        })
        addToMain(makeButton(symbol: "square.and.arrow.down", title: nil, tooltip: L("另存为", "Save As", "Сохранить как")) { [weak self] in
            self?.onAction?(.save)
        })
        addToMain(makeButton(symbol: "pin", title: nil, tooltip: L("贴图", "Pin", "Закрепить")) { [weak self] in
            self?.onAction?(.pin)
        })
        addToMain(makeButton(symbol: "checkmark", title: nil, tooltip: L("复制并完成", "Copy & Done", "Копировать")) { [weak self] in
            self?.onAction?(.confirm)
        })
    }

    private func currentToolForSelection(_ tool: AnnotationTool) -> AnnotationTool? {
        currentTool == tool ? nil : tool
    }

    private func makeButton(
        symbol: String?,
        title: String?,
        tooltip: String,
        width: CGFloat = 28,
        onPress: @escaping () -> Void
    ) -> ToolbarButton {
        let button = ToolbarButton(symbol: symbol, title: title, tooltip: tooltip)
        button.onPress = onPress
        button.onHover = { [weak self, weak button] hovering in
            guard let self else { return }
            if hovering, let button {
                self.showTip(for: button)
            } else {
                self.hideTip()
            }
        }
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: width).isActive = true
        button.heightAnchor.constraint(equalToConstant: 26).isActive = true
        return button
    }

    private func addToMain(_ view: NSView) {
        mainStack.addArrangedSubview(view)
    }

    private func addSeparator() {
        let separator = NSView()
        separator.wantsLayer = true
        separator.layer?.backgroundColor = NSColor.separatorColor.cgColor
        separator.translatesAutoresizingMaskIntoConstraints = false
        separator.widthAnchor.constraint(equalToConstant: 1).isActive = true
        separator.heightAnchor.constraint(equalToConstant: 20).isActive = true
        mainStack.addArrangedSubview(separator)
    }

    private func toolTitle(_ tool: AnnotationTool) -> String {
        switch tool {
        case .rectangle: return L("矩形", "Rectangle", "Прямоугольник")
        case .ellipse: return L("椭圆", "Ellipse", "Эллипс")
        case .polyline: return L("折线", "Polyline", "Ломаная")
        case .arrow: return L("箭头", "Arrow", "Стрелка")
        case .pen: return L("画笔", "Pen", "Карандаш")
        case .highlighter: return L("荧光笔", "Highlighter", "Маркер")
        case .mosaic: return L("马赛克", "Mosaic", "Мозаика")
        case .text: return L("文字", "Text", "Текст")
        case .eraser: return L("橡皮擦", "Eraser", "Ластик")
        }
    }

    // MARK: Public

    var mainContentWidth: CGFloat {
        mainStack.layoutSubtreeIfNeeded()
        return max(120, mainStack.fittingSize.width + 12)
    }

    var secondaryContentWidth: CGFloat {
        secondaryStack.layoutSubtreeIfNeeded()
        return max(120, secondaryStack.fittingSize.width + 12)
    }

    /// Lays the container out as the union of the two bars. `main` and
    /// `secondary` are in the canvas' coordinate system.
    func layout(main: CGRect, secondary: CGRect?) {
        hideTip()
        let union = secondary.map { main.union($0) } ?? main
        frame = union
        mainBar.frame = main.offsetBy(dx: -union.minX, dy: -union.minY)
        if let secondary {
            secondaryBar.isHidden = false
            secondaryBar.frame = secondary.offsetBy(dx: -union.minX, dy: -union.minY)
        } else {
            secondaryBar.isHidden = true
        }
        window?.invalidateCursorRects(for: self)
        window?.invalidateCursorRects(for: secondaryBar)
    }

    func update(
        activeTool: AnnotationTool?,
        displayToolForSecondary: AnnotationTool?,
        style: AnnotationStyle,
        canUndo: Bool,
        canRedo: Bool,
        secondaryVisible: Bool
    ) {
        currentStyle = style
        currentTool = activeTool
        for (tool, button) in toolButtons {
            button.isActive = tool == activeTool
        }
        undoButton?.isEnabled = canUndo
        redoButton?.isEnabled = canRedo
        if displayToolForSecondary != currentDisplayTool {
            currentDisplayTool = displayToolForSecondary
            rebuildSecondary(tool: displayToolForSecondary, style: style)
        }
        refreshSecondarySelection(style: style)
        secondaryBar.isHidden = !secondaryVisible
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .arrow)
    }

    override func mouseDown(with event: NSEvent) {
        // Swallow clicks on the toolbar background so they never reach the canvas.
        hideTip()
    }

    // MARK: In-panel tooltip

    private func showTip(for button: ToolbarButton) {
        guard let text = button.tipText, !text.isEmpty else {
            hideTip()
            return
        }
        let label: TipLabel
        if let existing = tipLabel {
            label = existing
        } else {
            let created = TipLabel(labelWithString: "")
            created.font = NSFont.systemFont(ofSize: 11, weight: .medium)
            created.textColor = .white
            created.alignment = .center
            created.isBordered = false
            created.isEditable = false
            created.drawsBackground = true
            created.backgroundColor = NSColor.black.withAlphaComponent(0.82)
            created.wantsLayer = true
            created.layer?.cornerRadius = 5
            created.layer?.masksToBounds = true
            addSubview(created)
            tipLabel = created
            label = created
        }

        label.stringValue = text
        label.sizeToFit()
        let size = CGSize(
            width: max(30, label.frame.width + 16),
            height: max(20, label.frame.height + 6)
        )
        let buttonRect = button.convert(button.bounds, to: self)
        var x = buttonRect.midX - size.width / 2
        x = max(2, min(x, bounds.maxX - size.width - 2))
        var y = buttonRect.maxY + 5
        if let parent = superview, y + size.height > parent.bounds.maxY {
            y = buttonRect.minY - size.height - 5
        }
        label.frame = CGRect(x: x, y: y, width: size.width, height: size.height)
        label.isHidden = false
    }

    private func hideTip() {
        tipLabel?.isHidden = true
    }

    // MARK: Secondary bar

    private func rebuildSecondary(tool: AnnotationTool?, style: AnnotationStyle) {
        swatchButtons.removeAll()
        valueButtons.removeAll()
        filledControl = nil
        regionControl = nil
        modeControl = nil
        intensitySlider = nil
        for view in secondaryStack.arrangedSubviews {
            secondaryStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        guard let tool else { return }

        switch tool {
        case .rectangle, .ellipse:
            addWidthButtons([2, 4, 7])
            addColorSwatches(selected: style.color)
            addFilledControl(style.filled)
        case .polyline, .arrow, .pen:
            addWidthButtons([2, 4, 7])
            addColorSwatches(selected: style.color)
        case .highlighter:
            addWidthButtons([10, 18, 28])
            addColorSwatches(selected: style.color)
        case .mosaic:
            addWidthButtons([10, 18, 28])
            addRegionControl(style.mosaicRegion)
            addModeControl(style.mosaicMode)
            addIntensitySlider(style)
        case .text:
            addFontSizeButtons([14, 20, 28])
            addColorSwatches(selected: style.color)
        case .eraser:
            addWidthButtons([12, 24, 40])
        }
    }

    private func addWidthButtons(_ widths: [CGFloat]) {
        for width in widths {
            let button = makeButton(
                symbol: nil,
                title: "\(Int(width))",
                tooltip: "\(Int(width)) pt",
                width: 28
            ) { [weak self] in
                guard let self else { return }
                self.currentStyle.lineWidth = width
                self.emitStyle()
            }
            button.numericValue = width
            button.numericKind = .lineWidth
            valueButtons.append(button)
            secondaryStack.addArrangedSubview(button)
        }
    }

    private func addFontSizeButtons(_ sizes: [CGFloat]) {
        for size in sizes {
            let button = makeButton(
                symbol: nil,
                title: "\(Int(size))",
                tooltip: "\(Int(size)) pt",
                width: 28
            ) { [weak self] in
                guard let self else { return }
                self.currentStyle.fontSize = size
                self.emitStyle()
            }
            button.numericValue = size
            button.numericKind = .fontSize
            valueButtons.append(button)
            secondaryStack.addArrangedSubview(button)
        }
    }

    private func addColorSwatches(selected: RGBAColor) {
        let separator = NSView()
        separator.wantsLayer = true
        separator.layer?.backgroundColor = NSColor.separatorColor.cgColor
        separator.translatesAutoresizingMaskIntoConstraints = false
        separator.widthAnchor.constraint(equalToConstant: 1).isActive = true
        separator.heightAnchor.constraint(equalToConstant: 18).isActive = true
        secondaryStack.addArrangedSubview(separator)

        for color in Self.palette {
            let button = ToolbarButton(symbol: nil, title: nil, tooltip: "")
            button.managesBackground = false
            button.wantsLayer = true
            button.layer?.cornerRadius = 9
            button.layer?.backgroundColor = NSColor(
                srgbRed: color.red,
                green: color.green,
                blue: color.blue,
                alpha: color.alpha
            ).cgColor
            button.layer?.borderWidth = colorsEqual(color, selected) ? 2 : 1
            button.layer?.borderColor = colorsEqual(color, selected)
                ? NSColor.systemBlue.cgColor
                : NSColor.separatorColor.cgColor
            button.swatchColor = color
            button.onPress = { [weak self] in
                guard let self else { return }
                self.currentStyle.color = color
                self.emitStyle()
            }
            button.translatesAutoresizingMaskIntoConstraints = false
            button.widthAnchor.constraint(equalToConstant: 18).isActive = true
            button.heightAnchor.constraint(equalToConstant: 18).isActive = true
            swatchButtons.append(button)
            secondaryStack.addArrangedSubview(button)
        }
    }

    private func addFilledControl(_ filled: Bool) {
        let control = NSSegmentedControl(
            labels: [L("空心", "Hollow", "Полый"), L("实心", "Filled", "Заливка")],
            trackingMode: .selectOne,
            target: self,
            action: #selector(filledChanged(_:))
        )
        control.selectedSegment = filled ? 1 : 0
        filledControl = control
        secondaryStack.addArrangedSubview(control)
    }

    private func addRegionControl(_ region: MosaicRegionMode) {
        let control = NSSegmentedControl(
            labels: [L("涂抹", "Brush", "Кисть"), L("区域", "Area", "Область")],
            trackingMode: .selectOne,
            target: self,
            action: #selector(regionChanged(_:))
        )
        control.selectedSegment = region == .brush ? 0 : 1
        regionControl = control
        secondaryStack.addArrangedSubview(control)
    }

    private func addModeControl(_ mode: MosaicMode) {
        let control = NSSegmentedControl(
            labels: [L("像素", "Pixel", "Пиксель"), L("模糊", "Blur", "Размытие")],
            trackingMode: .selectOne,
            target: self,
            action: #selector(modeChanged(_:))
        )
        control.selectedSegment = mode == .pixelate ? 0 : 1
        modeControl = control
        secondaryStack.addArrangedSubview(control)
    }

    private func addIntensitySlider(_ style: AnnotationStyle) {
        let range = AnnotationRenderer.intensityRange(for: style.mosaicMode)
        let slider = NSSlider(
            value: Double(min(max(style.mosaicIntensity, range.lowerBound), range.upperBound)),
            minValue: Double(range.lowerBound),
            maxValue: Double(range.upperBound),
            target: self,
            action: #selector(intensityChanged(_:))
        )
        slider.translatesAutoresizingMaskIntoConstraints = false
        slider.widthAnchor.constraint(equalToConstant: 96).isActive = true
        slider.controlSize = .small
        intensitySlider = slider
        secondaryStack.addArrangedSubview(slider)
    }

    // MARK: Actions

    @objc private func filledChanged(_ sender: NSSegmentedControl) {
        currentStyle.filled = sender.selectedSegment == 1
        emitStyle()
    }

    @objc private func regionChanged(_ sender: NSSegmentedControl) {
        currentStyle.mosaicRegion = sender.selectedSegment == 0 ? .brush : .rectangle
        emitStyle()
    }

    @objc private func modeChanged(_ sender: NSSegmentedControl) {
        let mode: MosaicMode = sender.selectedSegment == 0 ? .pixelate : .blur
        currentStyle.mosaicMode = mode
        let range = AnnotationRenderer.intensityRange(for: mode)
        currentStyle.mosaicIntensity = min(max(currentStyle.mosaicIntensity, range.lowerBound), range.upperBound)
        intensitySlider?.minValue = Double(range.lowerBound)
        intensitySlider?.maxValue = Double(range.upperBound)
        intensitySlider?.doubleValue = Double(currentStyle.mosaicIntensity)
        emitStyle()
    }

    @objc private func intensityChanged(_ sender: NSSlider) {
        currentStyle.mosaicIntensity = CGFloat(sender.doubleValue)
        emitStyle()
    }

    private func emitStyle() {
        onStyleChanged?(currentStyle)
    }

    /// Updates selection indicators without tearing down controls (which would
    /// interrupt an in-progress slider drag).
    private func refreshSecondarySelection(style: AnnotationStyle) {
        for button in valueButtons {
            guard let value = button.numericValue, let kind = button.numericKind else { continue }
            switch kind {
            case .lineWidth:
                button.isActive = abs(style.lineWidth - value) < 0.01
            case .fontSize:
                button.isActive = abs(style.fontSize - value) < 0.01
            }
        }
        for button in swatchButtons {
            guard let color = button.swatchColor else { continue }
            let selected = colorsEqual(color, style.color)
            button.layer?.borderWidth = selected ? 2 : 1
            button.layer?.borderColor = selected
                ? NSColor.systemBlue.cgColor
                : NSColor.separatorColor.cgColor
        }
        filledControl?.selectedSegment = style.filled ? 1 : 0
        if let currentDisplayTool {
            regionControl?.selectedSegment = style.mosaicRegion == .brush ? 0 : 1
            modeControl?.selectedSegment = style.mosaicMode == .pixelate ? 0 : 1
            if currentDisplayTool == .mosaic {
                let range = AnnotationRenderer.intensityRange(for: style.mosaicMode)
                intensitySlider?.minValue = Double(range.lowerBound)
                intensitySlider?.maxValue = Double(range.upperBound)
            }
        }
    }

    private func colorsEqual(_ a: RGBAColor, _ b: RGBAColor) -> Bool {
        abs(a.red - b.red) < 0.01
            && abs(a.green - b.green) < 0.01
            && abs(a.blue - b.blue) < 0.01
            && abs(a.alpha - b.alpha) < 0.01
    }
}
