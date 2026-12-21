//
//  EventTapRecoveryTests.swift
//  NooTests
//
//  Tests that Noo keeps working after the event tap gets disabled, after a gesture timer gets
//  delayed, and on events it can't handle.
//

import XCTest
@testable import Noo

class ThreeFingerMockNSEvent: NooNSEventBase {
    static var touchCount = 3
    
    required init(cgEvent: CGEvent) {}
    var type: NSEvent.EventType { get { return NSEvent.EventType.gesture } }
    var buttonNumber: Int { get { return 0 } }
    func touches(matching phase: NSTouch.Phase, in view: NSView?) -> Set<NSTouch> {
        return Set((0..<ThreeFingerMockNSEvent.touchCount).map { _ in NSTouch() })
    }
}

class UnwrappableMockNSEvent: NooNSEventBase {
    required init?(cgEvent: CGEvent) { return nil }
    var type: NSEvent.EventType { get { fatalError("Unreachable") } }
    var buttonNumber: Int { get { fatalError("Unreachable") } }
    func touches(matching phase: NSTouch.Phase, in view: NSView?) -> Set<NSTouch> { fatalError("Unreachable") }
}

class EventTapRecoveryTests: XCTestCase {
    var OriginalCGEventClass = CGEventClass
    var OriginalNSEventClass = NSEventClass
    var OriginalEventTap = eventTap
    
    let anyEvent = CGEvent.init(keyboardEventSource: nil, virtualKey: 0, keyDown: false)!
    
    override func setUp() {
        continueAfterFailure = false
        MockCGEvent.clear()
        Config.DEFAULTS = UserDefaults.init(suiteName: "EventLoopTest")!
        AppDelegate.CONFIG.loadDefaults()
        
        AppDelegate.CONFIG.gestures["finger-3"] = Shortcut(id: "finger-3", key: "F3", enabled: true, cmd: true)
        AppDelegate.CONFIG.gestures["finger-4"]!.enabled = false
        AppDelegate.CONFIG.gestures["finger-5"]!.enabled = false
        
        CGEventClass = MockCGEvent.self
        NSEventClass = ThreeFingerMockNSEvent.self
        ThreeFingerMockNSEvent.touchCount = 3
        
        // A stand-in for the real tap. The test host doesn't create one.
        OriginalEventTap = eventTap
        eventTap = CFMachPortCreate(nil, { _, _, _, _ in }, nil, nil)
        
        NSApplication.shared.keyWindow?.close()
        resetFingerCount()
    }
    
    override func tearDown() {
        resetFingerCount()
        if let tap = eventTap { CFMachPortInvalidate(tap) }
        eventTap = OriginalEventTap
        CGEventClass = OriginalCGEventClass
        NSEventClass = OriginalNSEventClass
    }
    
    func callback(_ type: CGEventType? = nil) -> CGEvent? {
        return eventCallback(
            proxy: CGEventTapProxy(bitPattern: 1)!,
            type: type ?? anyEvent.type,
            event: anyEvent,
            refcon: nil
        )?.takeUnretainedValue()
    }
    
    func wait(_ seconds: TimeInterval, mode: RunLoop.Mode = .default) {
        let deadline = Date(timeIntervalSinceNow: seconds)
        while Date() < deadline {
            RunLoop.current.run(mode: mode, before: deadline)
        }
    }
    
    func checkFinger3Shortcut() {
        XCTAssertEqual(2, MockCGEvent.events.count)
        XCTAssertEqual([true, false], MockCGEvent.events.map { $0.keyDown })
        XCTAssertEqual([Config.KEY_MAP["F3"], Config.KEY_MAP["F3"]], MockCGEvent.events.map { $0.virtualKey })
        XCTAssertEqual([CGEventFlags.maskCommand, CGEventFlags.maskCommand], MockCGEvent.events.map { $0.flags })
        XCTAssertEqual([true, true], MockCGEvent.events.map { $0.posted })
    }
    
    // MARK: - The tap being disabled
    
    func testTimeoutReenablesTheTap() {
        XCTAssertEqual(anyEvent, callback(.tapDisabledByTimeout))
        XCTAssertTrue(MockCGEvent.tapEnableInvoked!.tap === eventTap!)
        XCTAssertEqual(true, MockCGEvent.tapEnableInvoked!.enable)
    }
    
    func testUserInputReenablesTheTap() {
        XCTAssertEqual(anyEvent, callback(.tapDisabledByUserInput))
        XCTAssertTrue(MockCGEvent.tapEnableInvoked!.tap === eventTap!)
        XCTAssertEqual(true, MockCGEvent.tapEnableInvoked!.enable)
    }
    
    func testDisabledWithoutATapDoesNotCrash() {
        eventTap = nil
        XCTAssertEqual(anyEvent, callback(.tapDisabledByUserInput))
        XCTAssertNil(MockCGEvent.tapEnableInvoked)
    }
    
    func testDisabledNoticeIsNotTreatedAsAGesture() {
        XCTAssertEqual(anyEvent, callback(.tapDisabledByUserInput))
        XCTAssertEqual(0, currentFingerCount)
        wait(0.25)
        XCTAssertEqual(0, MockCGEvent.events.count)
    }
    
    // MARK: - Events Noo can't handle
    
    func testEventThatIsNotAnNSEventIsPassedThrough() {
        NSEventClass = UnwrappableMockNSEvent.self
        XCTAssertEqual(anyEvent, callback())
        XCTAssertEqual(0, MockCGEvent.events.count)
    }
    
    func testTwoFingersArePassedThrough() {
        ThreeFingerMockNSEvent.touchCount = 2
        XCTAssertEqual(anyEvent, callback())
        XCTAssertEqual(0, currentFingerCount)
        wait(0.25)
        XCTAssertEqual(0, MockCGEvent.events.count)
    }
    
    // MARK: - The gesture timer
    
    func testHoldingThreeFingersFiresOnce() {
        XCTAssertNil(callback())
        // More events for the same touch, as the trackpad keeps sending while the fingers rest.
        XCTAssertEqual(anyEvent, callback())
        XCTAssertEqual(anyEvent, callback())
        wait(0.25)
        checkFinger3Shortcut()
    }
    
    func testFreshFingerCountIsKept() {
        // A gesture in progress must not be restarted by later events of the same touch.
        XCTAssertNil(callback())
        wait(0.05)
        XCTAssertEqual(3, currentFingerCount)
        XCTAssertEqual(anyEvent, callback())
        XCTAssertEqual(3, currentFingerCount)
        wait(0.25)
        checkFinger3Shortcut()
    }
    
    func testStaleFingerCountDoesNotBlockTheNextGesture() {
        // A reset timer that never fired, e.g. delayed by App Nap or by sleep.
        currentFingerCount = 3
        currentFingerCountSetAt = Date(timeIntervalSinceNow: -60)
        
        XCTAssertNil(callback())
        wait(0.25)
        checkFinger3Shortcut()
    }
    
    func testStaleFingerCountIsResetEvenForUnmappedGestures() {
        AppDelegate.CONFIG.gestures["finger-3"]!.enabled = false
        currentFingerCount = 5
        currentFingerCountSetAt = Date(timeIntervalSinceNow: -60)
        
        XCTAssertEqual(anyEvent, callback())
        XCTAssertEqual(0, currentFingerCount)
    }
    
    func testResetFingerCountCancelsThePendingShortcut() {
        XCTAssertNil(callback())
        resetFingerCount()
        wait(0.25)
        XCTAssertEqual(0, MockCGEvent.events.count)
        XCTAssertEqual(0, currentFingerCount)
    }
    
    func testTimerFiresWhileAMenuIsOpen() {
        // A menu being open runs the main run loop in the event tracking mode.
        XCTAssertNil(callback())
        wait(0.25, mode: .eventTracking)
        checkFinger3Shortcut()
        XCTAssertEqual(0, currentFingerCount)
    }
    
    func testGestureWorksAgainAfterTheShortcutFires() {
        XCTAssertNil(callback())
        wait(0.25)
        checkFinger3Shortcut()
        
        MockCGEvent.clear()
        XCTAssertNil(callback())
        wait(0.25)
        checkFinger3Shortcut()
    }
    
    // MARK: - trigger
    
    func testTriggerWithAnUnknownKeyPostsNothing() {
        AppDelegate.CONFIG.gestures["mouse-button-3"] = Shortcut(id: "mouse-button-3", key: "NotAKey", enabled: true, cmd: true)
        trigger("mouse-button-3")
        XCTAssertEqual(0, MockCGEvent.events.count)
    }
    
    func testTriggerWithADisabledShortcutPostsNothing() {
        AppDelegate.CONFIG.gestures["mouse-button-3"] = Shortcut(id: "mouse-button-3", key: "F3", enabled: false, cmd: true)
        trigger("mouse-button-3")
        XCTAssertEqual(0, MockCGEvent.events.count)
    }
    
    func testTriggerWithAnUnknownIdPostsNothing() {
        trigger("finger-42")
        XCTAssertEqual(0, MockCGEvent.events.count)
    }
}
