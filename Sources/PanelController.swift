import AppKit
import SwiftUI
import QuartzCore
import Combine

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class FloatingPanelController {
    let model: AppModel
    let panel: FloatingPanel
    private let hosting: NSHostingView<WidgetView>
    private let containerView: NSView
    private var cancellables = Set<AnyCancellable>()
    private var moveObserver: NSObjectProtocol?
    private var screenObserver: NSObjectProtocol?
    private var isApplyingFrame = false
    private var hasPositioned = false
    private var resizeFallback: DispatchWorkItem?
    private var dragClampItem: DispatchWorkItem?

    var onOpenSettings: (() -> Void)?

    init(model: AppModel) {
        self.model = model

        let initialSize = NSSize(width: WidgetMetrics.expandedWidth, height: 512)
        let panel = FloatingPanel(contentRect: NSRect(origin: .zero, size: initialSize),
                                  styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                                  backing: .buffered,
                                  defer: false)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.animationBehavior = .utilityWindow
        panel.appearance = NSAppearance(named: .aqua)
        panel.title = "币安仓位悬浮窗"
        self.panel = panel

        let placeholder = WidgetView(model: model, actions: WidgetActions(hide: {}, openSettings: {}))
        self.hosting = NSHostingView(rootView: placeholder)
        hosting.frame = NSRect(origin: .zero, size: initialSize)
        hosting.autoresizingMask = [.width, .height]
        hosting.wantsLayer = true
        hosting.layer?.cornerRadius = Radius.shell
        hosting.layer?.masksToBounds = true

        let container = NSView(frame: NSRect(origin: .zero, size: initialSize))
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.clear.cgColor
        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)
        panel.contentView = container
        self.containerView = container

        hosting.rootView = WidgetView(model: model, actions: WidgetActions(
            hide: { [weak self] in self?.hide() },
            openSettings: { [weak self] in self?.onOpenSettings?() }
        ))

        panel.alphaValue = 1
        applyLevel()

        moveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification, object: panel, queue: .main
        ) { [weak self] _ in
            self?.savePosition()
            self?.scheduleDragClamp()
        }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.clampToScreen()
        }

        model.$portfolio
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.syncLayout(animated: true) }
            .store(in: &cancellables)
        model.$status
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.syncLayout(animated: true) }
            .store(in: &cancellables)
        model.$settings
            .receive(on: RunLoop.main)
            .sink { [weak self] settings in
                self?.applyLevel(settings)
                self?.syncLayout(animated: true)
            }
            .store(in: &cancellables)
        model.$selectedSymbol
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.syncLayout(animated: true) }
            .store(in: &cancellables)
        model.$isTradingDrawerExpanded
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.syncLayout(animated: true) }
            .store(in: &cancellables)
        model.$isChartExpanded
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.syncLayout(animated: true) }
            .store(in: &cancellables)
        model.$isVolumeTrayExpanded
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.syncLayout(animated: true) }
            .store(in: &cancellables)
        model.$orderBookDepthLimit
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.syncLayout(animated: true) }
            .store(in: &cancellables)

    }

    deinit {
        resizeFallback?.cancel()
        dragClampItem?.cancel()
        if let moveObserver { NotificationCenter.default.removeObserver(moveObserver) }
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
    }

    /// NSAnimationContext on a borderless nonactivating panel often collapses
    /// the frame change into a single jump. Drive it frame by frame instead so
    /// the window, glass and content all share a visible 0.30s transition.
    private func animateResize(to target: NSRect) {
        let from = panel.frame
        let alwaysAnimate = UserDefaults.standard.object(forKey: "AlwaysAnimateTransitions") as? Bool ?? true
        guard alwaysAnimate else {
            panel.setFrame(target, display: true)
            isApplyingFrame = false
            model.isTransitioning = false
            savePosition()
            return
        }

        let expanding = target.width > from.width || target.height > from.height
        isApplyingFrame = true
        panel.hasShadow = false
        hosting.alphaValue = 0
        if expanding {
            panel.setFrame(target, display: true)
        }

        let bounds = NSRect(origin: .zero, size: expanding ? target.size : from.size)
        let oldRect: NSRect
        let newRect: NSRect
        if expanding {
            oldRect = NSRect(x: bounds.width - from.width,
                             y: bounds.height - from.height,
                             width: from.width, height: from.height)
            newRect = NSRect(origin: .zero, size: target.size)
        } else {
            oldRect = NSRect(origin: .zero, size: from.size)
            newRect = NSRect(x: bounds.width - target.width,
                             y: bounds.height - target.height,
                             width: target.width, height: target.height)
        }

        let overlay = NSView(frame: bounds)
        overlay.wantsLayer = true
        overlay.layer?.backgroundColor = NSColor.clear.cgColor
        containerView.addSubview(overlay)

        let glass = CAGradientLayer()
        glass.frame = oldRect
        glass.colors = [
            NSColor(calibratedWhite: 0.985, alpha: 0.98).cgColor,
            NSColor(calibratedWhite: 0.945, alpha: 0.98).cgColor
        ]
        glass.startPoint = CGPoint(x: 0.5, y: 1.0)
        glass.endPoint = CGPoint(x: 0.5, y: 0.0)
        glass.cornerRadius = Radius.shell
        glass.borderWidth = 0.8
        glass.borderColor = NSColor(calibratedWhite: 0.0, alpha: 0.08).cgColor
        overlay.layer?.addSublayer(glass)

        CATransaction.begin()
        CATransaction.setAnimationDuration(0.30)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        resizeFallback?.cancel()
        let fallback = DispatchWorkItem { [weak self] in
            self?.finishResize(overlay: overlay, target: target, expanding: expanding)
        }
        resizeFallback = fallback
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: fallback)
        CATransaction.setCompletionBlock { [weak self] in
            self?.finishResize(overlay: overlay, target: target, expanding: expanding)
        }
        glass.frame = newRect
        CATransaction.commit()

        // The glass animation is the visual transition; do not rely on the
        // CA completion alone (it can coalesce or be skipped). Restore the
        // content after a fixed 0.30s, with the 0.8s fallback above as a net.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) { [weak self] in
            self?.finishResize(overlay: overlay, target: target, expanding: expanding)
        }
    }

    private func finishResize(overlay: NSView, target: NSRect, expanding: Bool) {
        resizeFallback?.cancel()
        resizeFallback = nil
        overlay.removeFromSuperview()
        hosting.alphaValue = 1
        panel.hasShadow = true
        if !expanding {
            panel.setFrame(target, display: true)
        }
        isApplyingFrame = false
        model.isTransitioning = false
        savePosition()
    }

    // MARK: - Visibility

    func show() {
        model.panelVisible = true
        if !hasPositioned {
            restorePosition()
            hasPositioned = true
            savePosition()
        }
        let target: CGFloat = 1
        if !panel.isVisible {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            syncLayout()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.24
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = target
            }
        } else {
            panel.orderFrontRegardless()
            syncLayout()
        }
        Task { await model.refresh(force: true) }
    }

    func hide() {
        model.panelVisible = false
        panel.orderOut(nil)
    }

    func toggle() {
        if panel.isVisible { hide() } else { show() }
    }

    var isVisible: Bool { panel.isVisible }

    func snapshot(to path: String) -> Bool {
        containerView.layoutSubtreeIfNeeded()
        let bounds = containerView.bounds
        guard bounds.width > 0 && bounds.height > 0 else { return false }
        guard let rep = containerView.bitmapImageRepForCachingDisplay(in: bounds) else { return false }
        containerView.cacheDisplay(in: bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { return false }
        do {
            try data.write(to: URL(fileURLWithPath: path))
            return true
        } catch {
            return false
        }
    }

    // MARK: - Layout

    private var desiredSize: NSSize {
        if let sym = model.selectedSymbol {
            let hasPosition = model.portfolio?.positions.contains(where: { $0.symbol == sym }) ?? false
            let showTrading = model.settings.enableQuickTrading && model.isTradingDrawerExpanded && hasPosition
            let is10Depth = (model.orderBookDepthLimit == 10)
            let h = WidgetMetrics.detailHeight(
                showTrading: showTrading,
                isChartExpanded: model.isChartExpanded,
                isVolumeTrayExpanded: model.isVolumeTrayExpanded,
                is10Depth: is10Depth,
                hasPosition: hasPosition
            )
            return NSSize(width: WidgetMetrics.expandedWidth, height: h)
        }
        if model.settings.compact {
            return NSSize(width: WidgetMetrics.compactWidth, height: WidgetMetrics.compactHeight)
        }
        let count = model.portfolio?.positions.count ?? 0
        let hasError = model.status == .failed || model.status == .degraded
        let base = WidgetMetrics.contentHeight(count: count, hasError: hasError, compact: false)
        // Degrade on short displays: never request a window taller than the
        // usable screen area; clamped() then keeps it fully visible.
        let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first
        let maxHeight = max(420, (screen?.visibleFrame.height ?? 900) - 24)
        return NSSize(width: WidgetMetrics.expandedWidth, height: min(base, maxHeight))
    }

    private func restorePosition() {
        let size = desiredSize
        let defaults = UserDefaults.standard
        let hasAnchor = defaults.bool(forKey: PanelDefaults.hasAnchor)
        let anchor = hasAnchor
            ? NSPoint(x: defaults.double(forKey: PanelDefaults.right),
                      y: defaults.double(forKey: PanelDefaults.top))
            : nil
        // Restore on the display that actually held the panel; if that display
        // is gone, fall back to main and let clamped() pull it back on-screen.
        let screen = anchor.flatMap { point in
            NSScreen.screens.first { $0.visibleFrame.insetBy(dx: -24, dy: -24).contains(point) }
        } ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var frame: NSRect
        if let anchor {
            frame = NSRect(x: anchor.x - size.width, y: anchor.y - size.height,
                           width: size.width, height: size.height)
        } else {
            frame = NSRect(x: visible.maxX - size.width - 24,
                           y: visible.maxY - size.height - 56,
                           width: size.width, height: size.height)
        }
        frame = clamped(frame)
        isApplyingFrame = true
        panel.setFrame(frame, display: false)
        isApplyingFrame = false
    }

    func syncLayout(animated: Bool = false) {
        guard hasPositioned else { return }
        let target = desiredSize
        var frame = panel.frame
        if abs(frame.width - target.width) < 0.5 && abs(frame.height - target.height) < 0.5 { return }
        frame = NSRect(x: frame.maxX - target.width,
                       y: frame.maxY - target.height,
                       width: target.width,
                       height: target.height)
        frame = clamped(frame)
        isApplyingFrame = true
        if animated {
            animateResize(to: frame)
        } else {
            panel.setFrame(frame, display: true)
            isApplyingFrame = false
            savePosition()
        }
    }

    private func scheduleDragClamp() {
        dragClampItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, !self.isApplyingFrame else { return }
            let target = self.clamped(self.panel.frame)
            guard target != self.panel.frame else { return }
            self.isApplyingFrame = true
            self.panel.setFrame(target, display: true)
            self.isApplyingFrame = false
            self.savePosition()
        }
        dragClampItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: item)
    }

    private func clamped(_ frame: NSRect) -> NSRect {
        let probe = NSPoint(x: frame.midX, y: frame.midY)
        let screen = NSScreen.screens.first(where: { $0.visibleFrame.insetBy(dx: -24, dy: -24).contains(probe) })
            ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return frame }
        var result = frame
        result.origin.x = min(max(result.origin.x, visible.minX + 8), visible.maxX - result.width - 8)
        result.origin.y = min(max(result.origin.y, visible.minY + 8), visible.maxY - result.height - 8)
        return result
    }

    private func clampToScreen() {
        guard hasPositioned else { return }
        isApplyingFrame = true
        panel.setFrame(clamped(panel.frame), display: true)
        isApplyingFrame = false
        savePosition()
    }

    private func applyLevel(_ settings: AppSettings? = nil) {
        let s = settings ?? model.settings
        // The opacity slider controls the glass tint inside the content, not
        // the whole window, so text stays perfectly crisp.
        panel.alphaValue = 1
        panel.level = s.alwaysOnTop ? .floating : .normal
        panel.hasShadow = true
    }

    // MARK: - Persistence

    func savePosition() {
        guard !isApplyingFrame, hasPositioned else { return }
        let frame = panel.frame
        let defaults = UserDefaults.standard
        defaults.set(Double(frame.maxX), forKey: PanelDefaults.right)
        defaults.set(Double(frame.maxY), forKey: PanelDefaults.top)
        defaults.set(true, forKey: PanelDefaults.hasAnchor)
    }

    func saveNow() {
        savePosition()
    }
}

final class SettingsWindowController: NSWindowController {
    private var screenObserver: NSObjectProtocol?

    init(model: AppModel) {
        let root = SettingsView(model: model)
        let hosting = NSHostingController(rootView: root)
        let window = NSWindow(contentViewController: hosting)
        window.title = "币安仓位悬浮窗 · 设置"
        window.styleMask = [.titled, .closable]
        window.setContentSize(NSSize(width: 468, height: 668))
        if let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame {
            var frame = window.frame
            frame.size.width = min(frame.width, visible.width - 16)
            frame.size.height = min(frame.height, visible.height - 16)
            frame.origin.x = visible.minX + (visible.width - frame.width) / 2
            frame.origin.y = visible.minY + (visible.height - frame.height) / 2
            window.setFrame(frame, display: false)
        } else {
            window.center()
        }
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.backgroundColor = NSColor(calibratedRed: 0.949, green: 0.949, blue: 0.957, alpha: 1)
        window.titlebarAppearsTransparent = false
        super.init(window: window)
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.clampToVisibleScreen()
        }
    }

    deinit {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show() {
        clampToVisibleScreen()
        NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        showWindow(nil)
        window?.orderFrontRegardless()
        DispatchQueue.main.async { [weak self] in
            self?.window?.makeKeyAndOrderFront(nil)
            self?.window?.makeKey()
        }
    }

    private func clampToVisibleScreen() {
        guard let window else { return }
        let screen = window.screen ?? NSScreen.main ?? NSScreen.screens.first
        guard let visible = screen?.visibleFrame else { return }
        var frame = window.frame
        frame.size.width = min(frame.width, max(320, visible.width - 16))
        frame.size.height = min(frame.height, max(320, visible.height - 16))
        let minX = visible.minX + 8
        let minY = visible.minY + 8
        let maxX = max(minX, visible.maxX - frame.width - 8)
        let maxY = max(minY, visible.maxY - frame.height - 8)
        frame.origin.x = min(max(frame.origin.x, minX), maxX)
        frame.origin.y = min(max(frame.origin.y, minY), maxY)
        if frame != window.frame {
            window.setFrame(frame, display: true)
        }
    }
}
