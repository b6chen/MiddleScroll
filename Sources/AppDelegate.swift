import Cocoa
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = ScrollSettings()
    private lazy var engine = ScrollEngine(settings: settings)
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        menu.delegate = self
        statusItem.menu = menu

        settings.onChange = { [weak self] in
            self?.engine.cancelAllScrolling()
            self?.updateStatusIcon()
        }

        engine.onStateChange = { [weak self] in
            self?.updateStatusIcon()
        }

        engine.start()
        updateStatusIcon()
    }

    func applicationWillTerminate(_ notification: Notification) {
        engine.stop()
    }

    // MARK: - Status Icon

    private func updateStatusIcon() {
        guard let button = statusItem.button else { return }

        let symbolName: String
        let alpha: CGFloat
        let tooltip: String

        if !engine.hasAccessibilityPermission {
            symbolName = "exclamationmark.triangle"
            alpha = 1.0
            tooltip = "MiddleScroll — Accessibility Permission Required"
        } else if settings.isEnabled && engine.isTapActive {
            symbolName = "computermouse.fill"
            alpha = 1.0
            tooltip = "MiddleScroll — Active (\(settings.mode.displayName))"
        } else {
            symbolName = "computermouse"
            alpha = 0.5
            tooltip = "MiddleScroll — Paused"
        }

        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "MiddleScroll")
        image?.isTemplate = true
        button.image = image
        button.alphaValue = alpha
        button.toolTip = tooltip
    }

    // MARK: - Menu Construction

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let statusTitle: String
        if !engine.hasAccessibilityPermission {
            statusTitle = "⚠️ Accessibility Permission Needed"
        } else if settings.isEnabled && engine.isTapActive {
            statusTitle = "MiddleScroll — Active"
        } else if !settings.isEnabled {
            statusTitle = "MiddleScroll — Paused"
        } else {
            statusTitle = "⚠️ Event Tap Inactive"
        }

        let headerItem = NSMenuItem(title: statusTitle, action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        menu.addItem(headerItem)

        if !engine.hasAccessibilityPermission {
            let permItem = NSMenuItem(
                title: "Grant Accessibility Permission…",
                action: #selector(requestAccessibilityPermission),
                keyEquivalent: ""
            )
            permItem.target = self
            menu.addItem(permItem)
        }

        menu.addItem(.separator())

        let enabledItem = NSMenuItem(title: "Enabled", action: #selector(toggleEnabled), keyEquivalent: "e")
        enabledItem.target = self
        enabledItem.state = settings.isEnabled ? .on : .off
        menu.addItem(enabledItem)

        menu.addItem(.separator())

        let modeHeader = NSMenuItem(title: "Middle Button Mode", action: nil, keyEquivalent: "")
        modeHeader.isEnabled = false
        menu.addItem(modeHeader)

        for mode in ScrollMode.allCases {
            let item = NSMenuItem(title: mode.displayName, action: #selector(selectMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = (settings.mode == mode) ? .on : .off
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let speedItem = NSMenuItem(title: "Scroll Speed", action: nil, keyEquivalent: "")
        let speedSubmenu = NSMenu()
        for preset in ScrollSettings.speedPresets {
            let item = NSMenuItem(title: preset.label, action: #selector(selectSpeed(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = preset.value
            item.state = abs(settings.speedMultiplier - preset.value) < 0.01 ? .on : .off
            speedSubmenu.addItem(item)
        }
        speedItem.submenu = speedSubmenu
        menu.addItem(speedItem)

        let invertItem = NSMenuItem(
            title: "Invert Direction (Grab Scroll)",
            action: #selector(toggleInvertDirection),
            keyEquivalent: ""
        )
        invertItem.target = self
        invertItem.state = settings.invertDirection ? .on : .off
        menu.addItem(invertItem)

        let horizontalItem = NSMenuItem(
            title: "Horizontal Scrolling",
            action: #selector(toggleHorizontal),
            keyEquivalent: ""
        )
        horizontalItem.target = self
        horizontalItem.state = settings.horizontalScrollEnabled ? .on : .off
        menu.addItem(horizontalItem)

        let inertiaItem = NSMenuItem(
            title: "Smooth Momentum (Grab Scroll)",
            action: #selector(toggleInertia),
            keyEquivalent: ""
        )
        inertiaItem.target = self
        inertiaItem.state = settings.inertiaEnabled ? .on : .off
        menu.addItem(inertiaItem)

        menu.addItem(.separator())

        let wheelHeader = NSMenuItem(title: "Mouse Wheel", action: nil, keyEquivalent: "")
        wheelHeader.isEnabled = false
        menu.addItem(wheelHeader)

        let linearWheelItem = NSMenuItem(
            title: "Linear Mouse Wheel",
            action: #selector(toggleLinearWheel),
            keyEquivalent: ""
        )
        linearWheelItem.target = self
        linearWheelItem.state = settings.linearWheelEnabled ? .on : .off
        menu.addItem(linearWheelItem)

        let wheelStepItem = NSMenuItem(title: "Wheel Step Size", action: nil, keyEquivalent: "")
        let wheelStepSubmenu = NSMenu()
        for preset in ScrollSettings.wheelStepPresets {
            let item = NSMenuItem(title: preset.label, action: #selector(selectWheelStep(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = preset.value
            item.state = abs(settings.wheelStepPixels - preset.value) < 0.5 ? .on : .off
            wheelStepSubmenu.addItem(item)
        }
        wheelStepItem.submenu = wheelStepSubmenu
        wheelStepItem.isEnabled = settings.linearWheelEnabled
        menu.addItem(wheelStepItem)

        let smoothWheelItem = NSMenuItem(
            title: "Smooth Wheel Animation",
            action: #selector(toggleSmoothWheel),
            keyEquivalent: ""
        )
        smoothWheelItem.target = self
        smoothWheelItem.state = settings.smoothWheelEnabled ? .on : .off
        smoothWheelItem.isEnabled = settings.linearWheelEnabled
        menu.addItem(smoothWheelItem)

        let reverseWheelItem = NSMenuItem(
            title: "Reverse Mouse Wheel Direction",
            action: #selector(toggleReverseWheel),
            keyEquivalent: ""
        )
        reverseWheelItem.target = self
        reverseWheelItem.state = settings.reverseWheelDirection ? .on : .off
        reverseWheelItem.isEnabled = settings.linearWheelEnabled
        menu.addItem(reverseWheelItem)

        menu.addItem(.separator())

        let launchItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        launchItem.target = self
        launchItem.state = (SMAppService.mainApp.status == .enabled) ? .on : .off
        menu.addItem(launchItem)

        let quitItem = NSMenuItem(title: "Quit MiddleScroll", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    // MARK: - Actions

    @objc private func requestAccessibilityPermission() {
        ScrollEngine.requestAccessibilityPrompt()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func toggleEnabled() {
        settings.isEnabled.toggle()
    }

    @objc private func selectMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = ScrollMode(rawValue: raw) else {
            return
        }
        settings.mode = mode
    }

    @objc private func selectSpeed(_ sender: NSMenuItem) {
        guard let speed = sender.representedObject as? Double else { return }
        settings.speedMultiplier = speed
    }

    @objc private func toggleInvertDirection() {
        settings.invertDirection.toggle()
    }

    @objc private func toggleLinearWheel() {
        settings.linearWheelEnabled.toggle()
    }

    @objc private func selectWheelStep(_ sender: NSMenuItem) {
        guard let step = sender.representedObject as? Double else { return }
        settings.wheelStepPixels = step
    }

    @objc private func toggleSmoothWheel() {
        settings.smoothWheelEnabled.toggle()
    }

    @objc private func toggleReverseWheel() {
        settings.reverseWheelDirection.toggle()
    }

    @objc private func toggleHorizontal() {
        settings.horizontalScrollEnabled.toggle()
    }

    @objc private func toggleInertia() {
        settings.inertiaEnabled.toggle()
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Launch at Login Unavailable"
            alert.informativeText = "Move MiddleScroll.app to /Applications before enabling Launch at Login.\n\nDetails: \(error.localizedDescription)"
            alert.alertStyle = .informational
            alert.runModal()
        }
    }

    @objc private func quitApp() {
        NSApplication.shared.terminate(nil)
    }
}
