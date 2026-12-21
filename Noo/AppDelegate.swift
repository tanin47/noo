//
//  AppDelegate.swift
//  Noo
//
//  Created by Tanin Na Nakorn on 4/26/20.
//  Copyright © 2020 Tanin Na Nakorn. All rights reserved.
//

import Cocoa

class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    
    static let CONFIG = Config()
    static let controller: SettingsViewController = SettingsViewController()
    
    var statusItem: NSStatusItem?;
    let window: NSWindow;
    var healthCheckTimer: Timer?
    
    override init() {
        NSLog("Init Noo.app")
        
        self.window = NSWindow.init(
            contentRect: NSRect.init(x: 0, y: 0, width: 10, height: 10),
            styleMask: NSWindow.StyleMask.init(arrayLiteral: NSWindow.StyleMask.closable, NSWindow.StyleMask.resizable, NSWindow.StyleMask.miniaturizable, NSWindow.StyleMask.titled),
            backing: NSWindow.BackingStoreType.buffered,
            defer: false)
        window.isReleasedWhenClosed = false;
        window.setIsVisible(false)
        
        super.init()
        
        
        window.contentViewController = AppDelegate.controller
        window.title = "Noo"
        window.delegate = AppDelegate.controller
    }
    
    @objc func showSettings() {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.center()
        window.makeKeyAndOrderFront(self)
        window.setIsVisible(true)
    }

    
    @objc func terminate() {
        NSApp.terminate(nil)
    }
    
    @objc func hide() {
        statusItem!.isVisible = false;
    }
    
    func setupEventLoop() {
        let accessibilityEnabled = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeRetainedValue() as NSString: true] as NSDictionary);
        NSLog("Noo can access Accessibility: %@", accessibilityEnabled ? "true" : "false");
        
        if !createEventTap() {
            NSLog("Unable to invoke CGEvent.tapCreate. Please enable Accessibility for Noo.app");
            let alert = NSAlert()
            alert.messageText = "Accessibility is off"
            alert.informativeText = "Please grant Accessibility and start Noo again."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Open the Accessibility setting and quit Noo")
            alert.runModal()
            
            let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
            NSWorkspace.shared.open(url)
            
            NSApp.terminate(nil)
            return
        }
        
        // The tap can be disabled or invalidated without us receiving any callback (e.g. after sleep/wake).
        // Check its health periodically and on wake.
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(ensureEventTapIsHealthy),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(ensureEventTapIsHealthy),
            name: NSWorkspace.sessionDidBecomeActiveNotification,
            object: nil
        )
        
        let timer = Timer(timeInterval: 5, target: self, selector: #selector(ensureEventTapIsHealthy), userInfo: nil, repeats: true)
        timer.tolerance = 1
        RunLoop.current.add(timer, forMode: .common)
        healthCheckTimer = timer
    }
    
    func createEventTap() -> Bool {
        if let source = eventLoop {
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, CFRunLoopMode.commonModes)
            eventLoop = nil
        }
        if let tap = eventTap {
            CFMachPortInvalidate(tap)
            eventTap = nil
        }
        
        eventTap = CGEvent.tapCreate(
            tap: CGEventTapLocation.cghidEventTap,
            place: CGEventTapPlacement.headInsertEventTap,
            options: CGEventTapOptions.defaultTap,
            eventsOfInterest: NSEvent.EventTypeMask.init(
                arrayLiteral:
                NSEvent.EventTypeMask.otherMouseUp,
                NSEvent.EventTypeMask.otherMouseDown,
                NSEvent.EventTypeMask.otherMouseDragged,
                NSEvent.EventTypeMask.rightMouseUp,
                NSEvent.EventTypeMask.rightMouseDown,
                NSEvent.EventTypeMask.rightMouseDragged,
                NSEvent.EventTypeMask.gesture
            ).rawValue,
            callback: eventCallback,
            userInfo: nil)
        
        guard let tap = eventTap else { return false }
        
        eventLoop = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), eventLoop!, CFRunLoopMode.commonModes)
        
        CGEvent.tapEnable(tap: tap, enable: true);
        return true
    }
    
    @objc func ensureEventTapIsHealthy() {
        // This check used to run on every event, which is slow enough to make macOS disable the tap by timeout.
        if !AXIsProcessTrusted() {
            healthCheckTimer?.invalidate()
            handleAccessibilityRevoked()
            return
        }
        
        // A stuck finger count would make Noo ignore 3/4/5-finger gestures.
        if currentFingerCount != 0 && Date().timeIntervalSince(currentFingerCountSetAt) > FINGER_COUNT_STALE_INTERVAL {
            resetFingerCount()
        }
        
        guard let tap = eventTap, CFMachPortIsValid(tap) else {
            NSLog("Noo's event tap is invalid. Recreating it.")
            _ = createEventTap()
            return
        }
        
        if !CGEvent.tapIsEnabled(tap: tap) {
            NSLog("Noo's event tap is disabled. Re-enabling it.")
            CGEvent.tapEnable(tap: tap, enable: true)
        }
    }
    
    func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: 25)
        item.isVisible = true
        
        item.button!.cell!.font = NSFont.init(name: "Font Awesome 5 Free", size: 14)
        
        item.button!.title = "\u{f8cc}"
        item.button!.isEnabled = true
        
        item.menu = NSMenu.init(title: "Noo")
        item.menu!.addItem(withTitle: "Settings", action: #selector(showSettings), keyEquivalent: "")
        item.menu!.addItem(withTitle: "Hide this menu", action: #selector(hide), keyEquivalent: "")
        item.menu!.addItem(NSMenuItem.separator())
        item.menu!.addItem(withTitle: "Quit", action: #selector(terminate), keyEquivalent: "")
        statusItem = item
    }
    
    // When the app hosts unit tests, we don't install the event tap or show any window: CI machines don't grant
    // Accessibility, and the "Accessibility is off" alert would block and then quit the test host.
    static let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    
    func applicationDidBecomeActive(_ notification: Notification) {
        if AppDelegate.isRunningTests { return }
        // App is activated by user double-clicking on the binary.
        statusItem!.isVisible = true;
        showSettings()
    }
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusItem()
        if AppDelegate.isRunningTests { return }
        setupEventLoop()
        
        let event = NSAppleEventManager.shared().currentAppleEvent
        let launchedAsLogInItem =
            event?.eventID == kAEOpenApplication &&
            event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        
        if (!launchedAsLogInItem) {
            showSettings()
        }
    }
}
