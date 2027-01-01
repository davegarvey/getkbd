import XCTest
@testable import GetKbd

final class AppSettingsTests: XCTestCase {
    func testLegacySettingsMigrate() throws {
        let json = """
        {
          "selectedKeyboard": {"identifier": "keyboard", "name": "Keyboard"},
          "selectedDisplay": {"identifier": "display", "name": "Display", "isBuiltIn": false},
          "selectedUSBHub": {"identifier": "hub", "name": "Hub", "manufacturer": "", "vendorID": 1, "productID": 2},
          "shortcut": {"keyCode": 40, "modifiers": 6400},
          "launchAtLogin": false
        }
        """

        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))

        XCTAssertEqual(settings.selectedUSBHubs.map(\.identifier), ["hub"])
        XCTAssertTrue(settings.switchMainDisplay)
        XCTAssertEqual(settings.sleepBehavior, .keepPaired)
        XCTAssertFalse(settings.launchAtLogin)
        XCTAssertFalse(settings.needsOnboarding)
        XCTAssertNil(settings.monitorShortcut)
    }

    func testLegacyKeepKeyboardPairedOnSleepMigrates() throws {
        let keepJSON = """
        {
          "keepKeyboardPairedOnSleep": true
        }
        """
        let releaseJSON = """
        {
          "keepKeyboardPairedOnSleep": false
        }
        """

        XCTAssertEqual(
            try JSONDecoder().decode(AppSettings.self, from: Data(keepJSON.utf8)).sleepBehavior,
            .keepPaired
        )
        XCTAssertEqual(
            try JSONDecoder().decode(AppSettings.self, from: Data(releaseJSON.utf8)).sleepBehavior,
            .alwaysRelease
        )
    }

    func testSleepBehaviorRoundTripsAndWritesLegacyKey() throws {
        for behavior in SleepBehavior.allCases {
            var settings = AppSettings.initial
            settings.sleepBehavior = behavior
            let data = try JSONEncoder().encode(settings)
            let decoded = try JSONDecoder().decode(AppSettings.self, from: data)
            let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]

            XCTAssertEqual(decoded.sleepBehavior, behavior)
            XCTAssertEqual(
                object?["keepKeyboardPairedOnSleep"] as? Bool,
                behavior != .alwaysRelease
            )
        }
    }

    func testRoundTripKeepsGroupAndWritesLegacyHub() throws {
        var settings = AppSettings.initial
        settings.selectedUSBHubs = [
            USBHubDescriptor(identifier: "hub-a", name: "A", manufacturer: "", vendorID: 1, productID: 2),
            USBHubDescriptor(identifier: "hub-b", name: "B", manufacturer: "", vendorID: 1, productID: 3)
        ]
        settings.switchMainDisplay = false
        settings.sleepBehavior = .alwaysRelease

        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: data)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let legacy = object?["selectedUSBHub"] as? [String: Any]

        XCTAssertEqual(decoded, settings)
        XCTAssertEqual(legacy?["identifier"] as? String, "hub-a")
    }

    func testMonitorShortcutRoundTripAndClear() throws {
        var settings = AppSettings.initial
        let shortcut = MonitorShortcut(keyCode: 80, modifiers: 0, keyName: "F19")
        settings.monitorShortcut = shortcut
        let bound = try JSONEncoder().encode(settings)
        XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: bound).monitorShortcut, shortcut)

        settings.monitorShortcut = nil
        let cleared = try JSONEncoder().encode(settings)
        XCTAssertNil(try JSONDecoder().decode(AppSettings.self, from: cleared).monitorShortcut)
    }

    func testInitialSettingsEnableMainDisplaySwitching() {
        XCTAssertTrue(AppSettings.initial.switchMainDisplay)
        XCTAssertEqual(AppSettings.initial.sleepBehavior, .keepPaired)
        XCTAssertTrue(AppSettings.initial.needsOnboarding)
    }
}
