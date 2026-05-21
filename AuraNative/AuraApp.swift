import SwiftUI

@main
struct AuraApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    var body: some Scene {
        MenuBarExtra("Aura", systemImage: "sparkles") {
            Button("Show Settings") {
                appDelegate.showSettingsWindow()
            }
            Divider()
            Button("Quit Aura") {
                NSApp.terminate(nil)
            }
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var floatingWindow: FloatingWindow!
    var settingsWindow: NSWindow?
    var hotkeyMonitor: Any?
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        setupCrashHandlers()
        
        // Hide dock icon
        NSApp.setActivationPolicy(.accessory)
        
        setupFloatingWindow()
        // showSettingsWindow() - Removed to fix extra screen bug on launch
        setupGlobalHotkey()
        setupNotificationObservers()
    }
    
    private func setupCrashHandlers() {
        NSSetUncaughtExceptionHandler { exception in
            let message = "Uncaught Exception: \(exception.name.rawValue): \(exception.reason ?? "No reason")\n" +
                          "Call Stack:\n" + exception.callStackSymbols.joined(separator: "\n")
            AppLogger.shared.logCrash(message)
        }
        
        // Handle UNIX signals
        signal(SIGILL) { sig in AppLogger.shared.logCrash("Signal SIGILL (Instruction was illegal): \(sig)"); exit(sig) }
        signal(SIGTRAP) { sig in AppLogger.shared.logCrash("Signal SIGTRAP: \(sig)"); exit(sig) }
        signal(SIGABRT) { sig in AppLogger.shared.logCrash("Signal SIGABRT (Aborted): \(sig)"); exit(sig) }
        signal(SIGFPE) { sig in AppLogger.shared.logCrash("Signal SIGFPE (Math error): \(sig)"); exit(sig) }
        signal(SIGBUS) { sig in AppLogger.shared.logCrash("Signal SIGBUS (Memory access error): \(sig)"); exit(sig) }
        signal(SIGSEGV) { sig in AppLogger.shared.logCrash("Signal SIGSEGV (Segmentation Fault): \(sig)"); exit(sig) }
        signal(SIGSYS) { sig in AppLogger.shared.logCrash("Signal SIGSYS (Bad system call): \(sig)"); exit(sig) }
    }
    
    func setupNotificationObservers() {
        NotificationCenter.default.addObserver(self, selector: #selector(showSettingsWindow), name: NSNotification.Name("ShowSettings"), object: nil)
    }
    
    func setupFloatingWindow() {
        let contentView = ContentView()
        floatingWindow = FloatingWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 600),
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered,
            defer: false
        )
        
        floatingWindow.contentView = NSHostingView(rootView: contentView)
        floatingWindow.makeKeyAndOrderFront(nil)
        floatingWindow.center()
    }
    
    func setupGlobalHotkey() {
        // Listen for Cmd+Shift+A (KeyCode 0 for 'A', modifier flags for Cmd + Shift)
        let opts: NSDictionary = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        let accessEnabled = AXIsProcessTrustedWithOptions(opts)
        AppLogger.shared.log("Accessibility (Global Hotkey) Access: \(accessEnabled)")
        
        hotkeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // Shift = 131072, Cmd = 1048576. Easiest is to check contains
            if event.modifierFlags.contains(.command) && event.modifierFlags.contains(.shift) && event.keyCode == 0 {
                AppLogger.shared.log("Global Hotkey (Cmd+Shift+A) detected!")
                self?.triggerAnalysisFromHotkey()
            }
        }
    }
    
    func triggerAnalysisFromHotkey() {
        // Find the generic instance to call. In SwiftUI we normally pass this down, but 
        // to keep it simple, we can post a notification.
        NotificationCenter.default.post(name: NSNotification.Name("TriggerAnalysis"), object: nil)
    }
    
    @objc func showSettingsWindow() {
        if settingsWindow == nil {
            let settingsView = SettingsView()
            settingsWindow = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 400, height: 450),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            settingsWindow?.title = "Aura Settings"
            settingsWindow?.contentView = NSHostingView(rootView: settingsView)
            settingsWindow?.level = .floating // Ensure it appears above the main panel
            settingsWindow?.isReleasedWhenClosed = false
            settingsWindow?.delegate = self
            settingsWindow?.center()
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    
    func windowWillClose(_ notification: Notification) {
        if (notification.object as? NSWindow) == settingsWindow {
            settingsWindow = nil
        }
    }
}

class FloatingWindow: NSPanel {
    override init(contentRect: NSRect, styleMask style: NSWindow.StyleMask, backing backingStoreType: NSWindow.BackingStoreType, defer flag: Bool) {
        super.init(contentRect: contentRect, styleMask: style, backing: backingStoreType, defer: flag)
        
        self.isFloatingPanel = true
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        
        // CRITICAL: Make the window invisible to screen sharing
        self.sharingType = .none
        
        // Appearance
        self.backgroundColor = .clear
        self.isOpaque = false
        self.hasShadow = true
    }
    
    override var canBecomeKey: Bool {
        return true
    }
    
    override var canBecomeMain: Bool {
        return true
    }
}
