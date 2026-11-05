import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var panelController: FloatingPanelController!
    private var settingsController: SettingsWindowController!
    private var statusBar: StatusBarController!
    private var activationObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if CommandLine.arguments.contains("--reset-position") || ProcessInfo.processInfo.environment["BNF_RESET_POSITION"] == "1" {
            UserDefaults.standard.removeObject(forKey: PanelDefaults.hasAnchor)
        }

        NSApp.setActivationPolicy(.accessory)

        panelController = FloatingPanelController(model: model)
        settingsController = SettingsWindowController(model: model)
        panelController.onOpenSettings = { [weak self] in
            self?.settingsController.show()
        }

        buildMainMenu()

        statusBar = StatusBarController(
            model: model,
            isPanelVisible: { [weak self] in self?.panelController.isVisible ?? false },
            showPanel: { [weak self] in self?.panelController.show() },
            hidePanel: { [weak self] in self?.panelController.hide() },
            openSettings: { [weak self] in self?.settingsController.show() }
        )

        activationObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.mimi.binancefloat.activate"),
            object: nil, queue: .main
        ) { [weak self] note in
            guard let self else { return }
            self.panelController.show()
            if (note.userInfo?["settings"] as? Bool) == true {
                if (note.userInfo?["guide"] as? Bool) == true {
                    self.model.showCredentialGuide = true
                } else if (note.userInfo?["manual"] as? Bool) == true {
                    self.model.showManualCredentialSheet = true
                }
                self.settingsController.show()
            }
        }

        panelController.show()
        model.start()

        if CommandLine.arguments.contains("--expand") || ProcessInfo.processInfo.environment["BNF_EXPAND"] == "1" {
            model.settings.compact = false
            panelController.syncLayout(animated: false)
        }

        if let idx = CommandLine.arguments.firstIndex(of: "--symbol"), idx + 1 < CommandLine.arguments.count {
            let sym = CommandLine.arguments[idx + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                self?.model.selectedSymbol = sym
            }
        } else if let sym = ProcessInfo.processInfo.environment["BNF_SYMBOL"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                self?.model.selectedSymbol = sym
            }
        }

        if CommandLine.arguments.contains("--expand-trade") || ProcessInfo.processInfo.environment["BNF_EXPAND_TRADE"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.model.isTradingDrawerExpanded = true
                self?.panelController.syncLayout(animated: false)
            }
        }
        if CommandLine.arguments.contains("--volume-tray") || ProcessInfo.processInfo.environment["BNF_VOLUME_TRAY"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.model.isVolumeTrayExpanded = true
                self?.panelController.syncLayout(animated: false)
            }
        }
        if CommandLine.arguments.contains("--chart-expand") || ProcessInfo.processInfo.environment["BNF_CHART_EXPAND"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.model.isChartExpanded = true
                self?.panelController.syncLayout(animated: false)
            }
        }

        if CommandLine.arguments.contains("--settings") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.settingsController.show()
            }
        }

        if let idx = CommandLine.arguments.firstIndex(of: "--snapshot"), idx + 1 < CommandLine.arguments.count {
            let snapPath = CommandLine.arguments[idx + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in
                guard let self else { exit(1) }
                let ok = self.panelController.snapshot(to: snapPath)
                print(ok ? "SNAPSHOT_SUCCESS: \(snapPath)" : "SNAPSHOT_FAILED")
                exit(ok ? 0 : 1)
            }
        }
    }

    private func buildMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem(title: "币安仓位悬浮窗", action: nil, keyEquivalent: "")
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu(title: "币安仓位悬浮窗")

        let about = NSMenuItem(title: "关于币安仓位悬浮窗",
                               action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                               keyEquivalent: "")
        about.target = NSApp
        appMenu.addItem(about)
        appMenu.addItem(.separator())

        let settings = NSMenuItem(title: "设置…", action: #selector(openSettingsFromMenu), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(settings)

        let show = NSMenuItem(title: "显示悬浮窗", action: #selector(showPanelFromMenu), keyEquivalent: "")
        show.target = self
        appMenu.addItem(show)

        let hide = NSMenuItem(title: "隐藏悬浮窗", action: #selector(hidePanelFromMenu), keyEquivalent: "")
        hide.target = self
        appMenu.addItem(hide)

        appMenu.addItem(.separator())
        let quit = NSMenuItem(title: "退出币安仓位悬浮窗",
                              action: #selector(NSApplication.terminate(_:)),
                              keyEquivalent: "q")
        quit.target = NSApp
        appMenu.addItem(quit)
        appMenuItem.submenu = appMenu

        let editMenuItem = NSMenuItem(title: "编辑", action: nil, keyEquivalent: "")
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: Selector(("cut:")), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: Selector(("copy:")), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: Selector(("paste:")), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: Selector(("selectAll:")), keyEquivalent: "a")
        editMenuItem.submenu = editMenu

        NSApp.mainMenu = mainMenu
    }

    @objc private func openSettingsFromMenu() {
        settingsController.show()
    }

    @objc private func showPanelFromMenu() {
        panelController.show()
    }

    @objc private func hidePanelFromMenu() {
        panelController.hide()
    }

    func applicationWillTerminate(_ notification: Notification) {
        panelController?.saveNow()
        model.saveHistoryNow()
        model.settings.save()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panelController?.show()
        return true
    }
}
