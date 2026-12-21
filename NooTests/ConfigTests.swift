//
//  ConfigTests.swift
//  NooTests
//

import XCTest
@testable import Noo

class ConfigTests: XCTestCase {
    var originalMappings = Config.MAPPINGS
    
    override func setUp() {
        continueAfterFailure = false
        Config.DEFAULTS = UserDefaults.init(suiteName: "ConfigTest")!
        Config.DEFAULTS.removeObject(forKey: Config.USER_DEFAULTS_NAMESPACE)
        originalMappings = Config.MAPPINGS
    }
    
    override func tearDown() {
        Config.MAPPINGS = originalMappings
        Config.DEFAULTS.removeObject(forKey: Config.USER_DEFAULTS_NAMESPACE)
        Config.DEFAULTS = UserDefaults.init(suiteName: "EventLoopTest")!
        AppDelegate.CONFIG.loadDefaults()
    }
    
    func testShortcutRoundTrip() throws {
        let shortcut = Shortcut(id: "finger-4", key: "F3", enabled: true, cmd: true, ctrl: false, option: true, shift: false)
        let decoded = try Shortcut.decode("finger-4", Shortcut.encode(shortcut))
        
        XCTAssertEqual("finger-4", decoded.id)
        XCTAssertEqual("F3", decoded.key)
        XCTAssertEqual(true, decoded.enabled)
        XCTAssertEqual(true, decoded.cmd)
        XCTAssertEqual(false, decoded.ctrl)
        XCTAssertEqual(true, decoded.option)
        XCTAssertEqual(false, decoded.shift)
    }
    
    func testDecodeThrowsOnAMissingField() {
        var dict = Shortcut.encode(Shortcut(id: "finger-3", key: "A", enabled: true))
        dict.removeValue(forKey: "shift")
        XCTAssertThrowsError(try Shortcut.decode("finger-3", dict))
    }
    
    func testDecodeThrowsOnAWrongType() {
        var dict = Shortcut.encode(Shortcut(id: "finger-3", key: "A", enabled: true))
        dict["enabled"] = "yes"
        XCTAssertThrowsError(try Shortcut.decode("finger-3", dict))
    }
    
    func testLoadDefaultsCreatesADisabledShortcutForEveryId() {
        Config.MAPPINGS = [:]
        let config = Config()
        
        XCTAssertEqual(Set(Config.IDS), Set(config.gestures.keys))
        for id in Config.IDS {
            XCTAssertEqual(false, config.gestures[id]!.enabled, id)
        }
    }
    
    func testLoadDefaultsReadsSavedShortcuts() {
        Config.MAPPINGS = ["finger-3": Shortcut.encode(Shortcut(id: "finger-3", key: "F3", enabled: true, cmd: true))]
        let config = Config()
        
        XCTAssertEqual("F3", config.gestures["finger-3"]!.key)
        XCTAssertEqual(true, config.gestures["finger-3"]!.enabled)
        XCTAssertEqual(true, config.gestures["finger-3"]!.cmd)
    }
    
    func testLoadDefaultsResetsAMalformedShortcutInsteadOfCrashing() {
        Config.MAPPINGS = ["finger-3": ["key": "F3"]]
        let config = Config()
        
        XCTAssertEqual(false, config.gestures["finger-3"]!.enabled)
        XCTAssertEqual("0", config.gestures["finger-3"]!.key)
    }
    
    func testSavePersistsToUserDefaults() {
        Config.MAPPINGS = [:]
        let config = Config()
        config.gestures["mouse-button-4"] = Shortcut(id: "mouse-button-4", key: "C", enabled: true, cmd: true)
        config.save()
        
        let saved = Config.DEFAULTS.dictionary(forKey: Config.USER_DEFAULTS_NAMESPACE)!["mouse-button-4"] as! [String: Any]
        XCTAssertEqual("C", saved["key"] as? String)
        XCTAssertEqual(true, saved["enabled"] as? Bool)
    }
    
    func testEveryKeyHasAUniqueName() {
        XCTAssertEqual(Config.KEYS.count, Config.KEY_MAP.count)
    }
}
