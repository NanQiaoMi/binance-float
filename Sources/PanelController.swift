import AppKit
import SwiftUI
import QuartzCore
import CoreVideo
import Combine

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class FloatingPanelController {
    let model: AppModel
    let panel: FloatingPanel
    private let hosting: NSHostingView<WidgetView>
    private var cancellables = Set<AnyCancellable>()
    private var moveObserver: NSObjectProtocol?
    private var screenObserver: NSObjectProtocol?
    private var isApplyingFrame = false
    private var displayLink: CVDisplayLink?
    private var isResizing = false
    private var resizeFrom: NSRect = .zero
    private var resizeTo: NSRect = .zero
    private var resizeStart: CFTimeInterval = 0
    private var resizeDuration: CFTimeInterval = 0
    private var hasPositioned = false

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
        panel.contentView = hosting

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
    }

    deinit {
        stopDisplayLink()
        if let moveObserver { NotificationCenter.default.removeObserver(moveObserver) }
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
    }

    /// NSAnimationContext on a borderless nonactivating panel often collapses
    /// the frame change into a single jump. Drive it frame by frame instead so
    /// the window, glass and content all share a visible 0.30s transition.
    private func animateResize(to target: NSRect) {
        stopDisplayLink()
        let from = panel.frame
        let alwaysAnimate = UserDefaults.standard.object(forKey: "AlwaysAnimateTransitions") as? Bool ?? true
        let duration: CFTimeInterval = alwaysAnimate ? 0.30 : 0
        isApplyingFrame = true
        if duration <= 0 {
            panel.setFrame(target, display: true)
            isApplyingFrame = false
            savePosition()
            return
        }
        resizeFrom = from
        resizeTo = target
        resizeStart = CACurrentMediaTime()
        resizeDuration = duration
        isResizing = true

        var link: CVDisplayLink?
        CVDisplayLinkCreateWithActiveCGDisplays(&link)
        guard let link else {
            isResizing = false
            panel.setFrame(target, display: true)
            isApplyingFrame = false
            savePosition()
            return
        }
        CVDisplayLinkSetOutputCallback(link, { _, _, _, _, _, context -> CVReturn in
            guard let context else { return kCVReturnError }
            let controller = Unmanaged<FloatingPanelController>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { controller.stepResize() }
            return kCVReturnSuccess
        }, Unmanaged.passUnretained(self).toOpaque())
        CVDisplayLinkStart(link)
        displayLink = link
    }

    private func stepResize() {
        guard isResizing else { return }
        let progress = min(1, (CACurrentMediaTime() - resizeStart) / resizeDuration)
        let eased = progress * progress * (3 - 2 * progress)
        let width = resizeFrom.width + (resizeTo.width - resizeFrom.width) * eased
        let height = resizeFrom.height + (resizeTo.height - resizeFrom.height) * eased
        let rect = NSRect(x: resizeTo.maxX - width,
                          y: resizeTo.maxY - height,
                          width: width,
                          height: height)
        panel.setFrame(rect, display: true)
        if progress >= 1 {
            isResizing = false
            stopDisplayLink()
            panel.setFrame(resizeTo, display: true)
            isApplyingFrame = false
            savePosition()
        }
    }

    private func stopDisplayLink() {
        if let displayLink {
            CVDisplayLinkStop(displayLink)
            self.displayLink = nil
        }
    }

    // MARK: - Visibility

    func show() {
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
    }

    func hide() {
        panel.orderOut(nil)
    }

    func toggle() {
        if panel.isVisible { hide() } else { show() }
    }

    var isVisible: Bool { panel.isVisible }

    // MARK: - Layout

    private var desiredSize: NSSize {
        if model.settings.compact {
            return NSSize(width: WidgetMetrics.compactWidth, height: WidgetMetrics.compactHeight)
        }
        let count = model.portfolio?.positions.count ?? 0
        let hasError = model.status == .failed || model.status == .degraded
        return NSSize(width: WidgetMetrics.expandedWidth,
                      height: WidgetMetrics.contentHeight(count: count, hasError: hasError, compact: false))
    }

    private func restorePosition() {
        let size = desiredSize
        let defaults = UserDefaults.standard
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var frame: NSRect
        if defaults.bool(forKey: PanelDefaults.hasAnchor) {
            let right = defaults.double(forKey: PanelDefaults.right)
            let top = defaults.double(forKey: PanelDefaults.top)
            frame = NSRect(x: right - size.width, y: top - size.height,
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

    private func syncLayout(animated: Bool = false) {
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
    init(model: AppModel) {
        let root = SettingsView(model: model)
        let hosting = NSHostingController(rootView: root)
        let window = NSWindow(contentViewController: hosting)
        window.title = "币安仓位悬浮窗 · 设置"
        window.styleMask = [.titled, .closable]
        window.setContentSize(NSSize(width: 468, height: 668))
        window.center()
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.backgroundColor = NSColor(calibratedRed: 0.949, green: 0.949, blue: 0.957, alpha: 1)
        window.titlebarAppearsTransparent = false
        super.init(window: window)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show() {
        NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        showWindow(nil)
        window?.orderFrontRegardless()
        DispatchQueue.main.async { [weak self] in
            self?.window?.makeKeyAndOrderFront(nil)
            self?.window?.makeKey()
        }
    }
}
