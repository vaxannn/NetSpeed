import AppKit
import QuartzCore
import SwiftUI
import ServiceManagement

@main
struct NetSpeedLauncher {
    static func main() {
        // Single-instance guard: if NetSpeed is already running, notify it to open its popover and exit.
        let bundleID = Bundle.main.bundleIdentifier ?? "am.vaxan.netspeed"
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let existing = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != currentPID }
        if !existing.isEmpty {
            DistributedNotificationCenter.default().postNotificationName(
                Notification.Name("am.vaxan.netspeed.showPopover"),
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
            return
        }

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = NetSpeedAppDelegate()
        app.delegate = delegate
        app.run()
    }
}

@MainActor
final class NetSpeedAppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    private var speedLayer: CALayer!
    private var currentStatusWidth: CGFloat = 0
    private let speedRenderer = StatusBarSpeedRenderer()
    private var popover: NSPopover?
    private var outsideClickMonitor: Any?

    private let monitor = NetSpeedMonitor.shared

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusItem()
        setupLifecycleObservers()

        monitor.onMenuBarUpdate = { [weak self] upText, dnText, upActive, dnActive, connected, colored, fontSize, unitMode in
            guard let self, let button = self.statusItem.button, let layer = self.speedLayer else { return }

            let neededWidth = StatusBarSpeedRenderer.requiredWidth(fontSize: fontSize, unitMode: unitMode)
            if abs(neededWidth - self.currentStatusWidth) > 0.5 {
                self.currentStatusWidth = neededWidth
                self.statusItem.length = neededWidth
                self.updateSpeedLayerFrame(for: button, width: neededWidth)
            }

            let scale = button.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
            if let cgImg = self.speedRenderer.renderCGImageIfNeeded(
                uploadText: upText,
                downloadText: dnText,
                uploadActive: upActive,
                downloadActive: dnActive,
                isConnected: connected,
                coloredArrows: colored,
                fontSize: fontSize,
                width: self.currentStatusWidth,
                appearance: button.effectiveAppearance,
                scale: scale
            ) {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.contentsScale = scale
                layer.contents = cgImg
                CATransaction.commit()
            }
        }
        monitor.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        monitor.stop()
        removeOutsideClickMonitor()
    }

    // MARK: - Status Item (Tight Responsive Width Per Font Size, Direct CALayer Updates, Zero WindowServer Spam)

    private func setupStatusItem() {
        let initialWidth = StatusBarSpeedRenderer.requiredWidth(
            fontSize: CGFloat(monitor.menuBarFontSize),
            unitMode: monitor.unitMode
        )
        currentStatusWidth = initialWidth
        statusItem = NSStatusBar.system.statusItem(withLength: initialWidth)
        guard let button = statusItem.button else { return }

        button.title = ""
        button.image = nil
        button.wantsLayer = true
        button.target = self
        button.action = #selector(handleStatusBarClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])

        let layer = CALayer()
        layer.contentsGravity = .center
        layer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2.0
        button.layer?.addSublayer(layer)
        speedLayer = layer
        updateSpeedLayerFrame(for: button, width: initialWidth)
    }

    private func updateSpeedLayerFrame(for button: NSStatusBarButton, width: CGFloat) {
        guard let layer = speedLayer else { return }
        let buttonH = button.bounds.height > 0 ? button.bounds.height : 22
        let canvasH = StatusBarSpeedRenderer.canvasHeight
        let yOffset = floor((buttonH - canvasH) * 0.5)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.frame = CGRect(x: 0, y: yOffset, width: width, height: canvasH)
        CATransaction.commit()
    }

    @objc private func handleStatusBarClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopover()
            return
        }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    // MARK: - Lazy Popover (Zero SwiftUI Memory / GPU When Closed)

    private func togglePopover() {
        if let pop = popover, pop.isShown {
            closePopover()
        } else {
            showPopover()
        }
    }

    private func showPopover() {
        guard let button = statusItem.button else { return }

        let pop = popover ?? {
            let p = NSPopover()
            p.behavior = .transient
            p.animates = true
            p.delegate = self
            p.appearance = NSAppearance(named: .darkAqua)
            return p
        }()
        popover = pop

        let rootView = NetSpeedPopoverView(
            monitor: monitor,
            launchAtLogin: isLaunchAtLoginEnabled(),
            onToggleLaunchAtLogin: { [weak self] enabled in
                self?.setLaunchAtLogin(enabled)
            },
            onQuit: {
                NSApp.terminate(nil)
            }
        )
        let hosting = NSHostingController(rootView: rootView)
        hosting.sizingOptions = .preferredContentSize
        pop.contentViewController = hosting

        NSApp.activate(ignoringOtherApps: true)
        pop.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        installOutsideClickMonitor()
    }

    private func closePopover() {
        popover?.performClose(nil)
    }

    func popoverDidClose(_ notification: Notification) {
        // Release SwiftUI hosting view immediately so idle RAM & GPU stay minimal
        popover?.contentViewController = nil
        removeOutsideClickMonitor()
    }

    private func installOutsideClickMonitor() {
        removeOutsideClickMonitor()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                if self?.popover?.isShown == true {
                    self?.closePopover()
                }
            }
        }
    }

    private func removeOutsideClickMonitor() {
        if let mon = outsideClickMonitor {
            NSEvent.removeMonitor(mon)
            outsideClickMonitor = nil
        }
    }

    // MARK: - Right-Click Context Menu

    private func showContextMenu() {
        if popover?.isShown == true {
            closePopover()
        }
        let lang = monitor.language
        let menu = NSMenu()

        let resetItem = NSMenuItem(
            title: nsLoc("Reset Session", hy: "Զրոյացնել սեսիան", lang: lang),
            action: #selector(handleResetSession),
            keyEquivalent: ""
        )
        resetItem.target = self
        menu.addItem(resetItem)

        let unitTitle = monitor.unitMode == .bytes
            ? nsLoc("Switch to Mbps (bits/s)", hy: "Փոխել Mbps-ի (բիթ/վ)", lang: lang)
            : nsLoc("Switch to MB/s (bytes/s)", hy: "Փոխել MB/s-ի (բայթ/վ)", lang: lang)
        let unitItem = NSMenuItem(title: unitTitle, action: #selector(handleToggleUnit), keyEquivalent: "")
        unitItem.target = self
        menu.addItem(unitItem)

        menu.addItem(.separator())

        let loginItem = NSMenuItem(
            title: nsLoc("Launch at Login", hy: "Միացնել Mac-ի հետ", lang: lang),
            action: #selector(handleToggleLogin),
            keyEquivalent: ""
        )
        loginItem.target = self
        loginItem.state = isLaunchAtLoginEnabled() ? .on : .off
        menu.addItem(loginItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: nsLoc("Quit NetSpeed", hy: "Դուրս գալ NetSpeed-ից", lang: lang),
            action: #selector(handleQuit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        if let button = statusItem.button {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
        }
    }

    @objc private func handleResetSession() {
        monitor.resetSession()
    }

    @objc private func handleToggleUnit() {
        monitor.unitMode = (monitor.unitMode == .bytes) ? .bits : .bytes
    }

    @objc private func handleToggleLogin() {
        setLaunchAtLogin(!isLaunchAtLoginEnabled())
    }

    @objc private func handleQuit() {
        NSApp.terminate(nil)
    }

    // MARK: - Sleep / Wake & Reopen Lifecycle

    private func setupLifecycleObservers() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        wsCenter.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.monitor.pauseForSleep() }
        }
        wsCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.monitor.pauseForSleep() }
        }
        wsCenter.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.monitor.resumeAfterWake() }
        }
        wsCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.monitor.resumeAfterWake() }
        }

        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("am.vaxan.netspeed.showPopover"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.showPopover() }
        }
    }

    // MARK: - Launch at Login (Native SMAppService, Zero Legacy Plists)

    private func isLaunchAtLoginEnabled() -> Bool {
        SMAppService.mainApp.status == .enabled
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // Silently ignore if user cancels approval or app is run outside /Applications
        }
    }
}
