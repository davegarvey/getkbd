import AppKit
import Carbon
import XCTest
@testable import GetKbd

final class MonitorShortcutTests: XCTestCase {
    @MainActor
    func testRecordsUnmodifiedF19() throws {
        let name = try XCTUnwrap(UnicodeScalar(NSF19FunctionKey))
        let shortcut = try XCTUnwrap(makeShortcut(keyCode: kVK_F19, characters: String(name), modifiers: .function))

        XCTAssertEqual(shortcut.keyCode, UInt32(kVK_F19))
        XCTAssertEqual(shortcut.modifiers, 0)
        XCTAssertEqual(shortcut.displayName, "F19")
    }

    @MainActor
    func testRequiresModifierForTypingKey() throws {
        XCTAssertNil(try makeShortcut(keyCode: kVK_ANSI_K, characters: "k", modifiers: []))
        let shortcut = try XCTUnwrap(makeShortcut(keyCode: kVK_ANSI_K, characters: "k", modifiers: [.control, .option]))

        XCTAssertEqual(shortcut.keyCode, UInt32(kVK_ANSI_K))
        XCTAssertEqual(shortcut.modifiers, UInt32(controlKey | optionKey))
        XCTAssertEqual(shortcut.displayName, "Control-Option-K")
    }

    @MainActor
    private func makeShortcut(keyCode: Int, characters: String, modifiers: NSEvent.ModifierFlags) throws -> MonitorShortcut? {
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: false,
            keyCode: UInt16(keyCode)
        ))
        return MonitorShortcut(event: event)
    }
}
