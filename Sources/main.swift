import AppKit
import AVFoundation
import Combine
import QuartzCore
import SwiftUI

final class Arcade: NSObject, NSApplicationDelegate {
    private let settings = ArcadeSettings()
    private let microphone = Microphone()
    private var controlWindow: NSWindow!
    private var panel: NSPanel!
    private var arena: ArenaView!
    private var statusItem: NSStatusItem!
    private var displayTimer: Timer?
    private var pendingImpact: DispatchWorkItem?
    private var queuedClaps = 0
    private var subscriptions: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        arena = ArenaView()
        arena.reducedMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel = NSPanel(contentRect: arena.frame, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.title = "Clap Arcade overlay"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.contentView = arena

        let controls = Controls(settings: settings, toggleMicrophone: { [weak self] in self?.toggleMicrophone() },
                                testHit: { [weak self] in self?.testHit() }, quit: { NSApp.terminate(nil) })
        controlWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 334, height: 374),
                                 styleMask: [.titled, .closable, .fullSizeContentView],
                                 backing: .buffered, defer: false)
        controlWindow.title = "Clap Arcade"
        controlWindow.titleVisibility = .hidden
        controlWindow.titlebarAppearsTransparent = true
        controlWindow.backgroundColor = NSColor(hex: 0x111521)
        controlWindow.isMovableByWindowBackground = true
        controlWindow.isReleasedWhenClosed = false
        controlWindow.contentViewController = NSHostingController(rootView: controls)
        controlWindow.center()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(toggleControls)
            button.toolTip = "Clap Arcade · 拍手甩鞭"
        }

        microphone.onState = { [weak self] state in self?.microphoneDidChange(state) }
        microphone.onLevel = { [weak self] level in
            guard let self, self.controlWindow.isVisible else { return }
            self.settings.level = level
        }
        microphone.onClap = { [weak self] in self?.swing() }

        settings.$sensitivity.sink { [weak self] value in
            UserDefaults.standard.set(value, forKey: "clapSensitivityFast")
            self?.microphone.setSensitivity(value)
        }.store(in: &subscriptions)
        arena.onDragEnded = { origin in
            UserDefaults.standard.set(NSStringFromPoint(origin), forKey: "draggedPetOrigin")
        }
        positionPanel()
        settings.$pet.sink { [weak self] pet in
            UserDefaults.standard.set(pet.rawValue, forKey: "petKind")
            self?.arena.pet = pet
        }.store(in: &subscriptions)
        settings.$isVisible.sink { [weak self] visible in
            self?.setPanelVisible(visible)
        }.store(in: &subscriptions)

        NotificationCenter.default.addObserver(self, selector: #selector(screenChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(accessibilityChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil
        )
        microphoneDidChange(.off)

        showControls()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showControls()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        displayTimer?.invalidate()
        pendingImpact?.cancel()
        microphone.stop()
    }

    @objc private func toggleControls() {
        if controlWindow.isVisible && controlWindow.isKeyWindow {
            controlWindow.orderOut(nil)
        } else {
            showControls()
        }
    }

    private func showControls() {
        settings.level = 0
        NSApp.activate()
        controlWindow.makeKeyAndOrderFront(nil)
    }

    @objc private func screenChanged() { positionPanel() }

    @objc private func accessibilityChanged() {
        arena.reducedMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        arena.needsDisplay = true
    }

    private func microphoneDidChange(_ state: MicrophoneState) {
        settings.microphone = state
        if state != .listening { settings.level = 0 }
        arena.listening = state == .listening
        arena.needsDisplay = true
        let symbol = state == .listening ? "hands.clap.fill" : "hands.clap"
        statusItem?.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Clap Arcade")
    }

    private func toggleMicrophone() {
        switch settings.microphone {
        case .listening:
            microphone.stop()
        case .requesting:
            break
        case .denied:
            if AVCaptureDevice.authorizationStatus(for: .audio) == .authorized {
                microphone.start()
            } else if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                NSWorkspace.shared.open(url)
            }
        case .off, .unavailable:
            if !settings.isVisible { settings.isVisible = true }
            microphone.start()
        }
    }

    private func testHit() {
        if !settings.isVisible { settings.isVisible = true }
        swing()
    }

    private func swing() {
        guard settings.isVisible else { return }
        arena.acknowledgeClap(at: CACurrentMediaTime())
        queuedClaps += 1
        if pendingImpact == nil { playNextClap() }
    }

    private func playNextClap() {
        guard settings.isVisible, queuedClaps > 0 else { return }
        queuedClaps -= 1
        arena.swing = CACurrentMediaTime()
        arena.needsDisplay = true
        let impact = DispatchWorkItem { [weak self] in
            guard let self else { return }
            var score = self.settings.score
            if score.hit(at: CACurrentMediaTime()) {
                self.settings.score = score
                self.arena.score = score
                self.arena.needsDisplay = true
            }
            let next = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.pendingImpact = nil
                self.playNextClap()
            }
            self.pendingImpact = next
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04, execute: next)
        }
        pendingImpact = impact
        DispatchQueue.main.asyncAfter(deadline: .now() + ArenaScore.impactDelay, execute: impact)
    }

    private func positionPanel() {
        let screens = NSScreen.screens
        guard let main = screens.first else { return }
        let saved = UserDefaults.standard.string(forKey: "draggedPetOrigin").map(NSPointFromString)
        let preferredScreen = saved.flatMap { point in
            screens.first { $0.frame.contains(CGPoint(x: point.x + 20, y: point.y + 10)) }
        } ?? main
        let visible = preferredScreen.visibleFrame
        let size = ArenaView.stage
        let scale = min(1, (visible.width - 20) / size.width, (visible.height - 20) / size.height)
        let width = size.width * scale
        let height = size.height * scale
        let oldCorner = UserDefaults.standard.string(forKey: "desktopCorner") ?? ""
        let defaultX = oldCorner.hasSuffix("left") ? visible.minX + 10 : visible.maxX - width - 10
        let defaultY = oldCorner.hasPrefix("Top") ? visible.maxY - height - 9 : visible.minY + 7
        let x = min(max(saved?.x ?? defaultX, visible.minX), visible.maxX - width)
        let y = min(max(saved?.y ?? defaultY, visible.minY), visible.maxY - height)
        panel.setFrame(CGRect(x: x, y: y, width: width, height: height), display: true)
    }

    private func setPanelVisible(_ visible: Bool) {
        if visible {
            panel.orderFrontRegardless()
            if displayTimer == nil {
                let timer = Timer(timeInterval: 1 / 60.0, repeats: true) { [weak self] _ in
                    self?.arena.refresh(at: CACurrentMediaTime())
                }
                timer.tolerance = 0.003
                RunLoop.main.add(timer, forMode: .common)
                displayTimer = timer
            }
        } else {
            panel.orderOut(nil)
            displayTimer?.invalidate()
            displayTimer = nil
            pendingImpact?.cancel()
            pendingImpact = nil
            queuedClaps = 0
            arena.clearClapFlashes()
            arena.swing = nil
            microphone.stop()
        }
    }
}

let application = NSApplication.shared
application.setActivationPolicy(.accessory)
let arcade = Arcade()
application.delegate = arcade
application.run()
