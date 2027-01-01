import XCTest
@testable import GetKbd

final class PeerPresenceTests: XCTestCase {
    func testKeyboardHashNormalizesBluetoothAddress() {
        let a = PeerPresenceTracker.keyboardHash(for: "AA:BB:CC:DD:EE:FF")
        let b = PeerPresenceTracker.keyboardHash(for: "aa-bb-cc-dd-ee-ff")
        let c = PeerPresenceTracker.keyboardHash(for: "11:22:33:44:55:66")

        XCTAssertNotNil(a)
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, c)
        XCTAssertNil(PeerPresenceTracker.keyboardHash(for: nil))
        XCTAssertNil(PeerPresenceTracker.keyboardHash(for: ""))
    }

    func testTrackerMatchesOnlyOtherPeerWithSameKeyboardHash() {
        var tracker = PeerPresenceTracker(localPeerID: "mac-a", stalenessInterval: 30)
        tracker.setLocalKeyboardIdentifier("AA:BB:CC:DD:EE:FF")
        let matchingHash = PeerPresenceTracker.keyboardHash(for: "aa-bb-cc-dd-ee-ff")!
        let otherHash = PeerPresenceTracker.keyboardHash(for: "11:22:33:44:55:66")!

        // Self message is ignored.
        XCTAssertFalse(tracker.record(.init(peerID: "mac-a", keyboardHash: matchingHash, ready: true), receivedAtUptime: 100))
        XCTAssertFalse(tracker.isPeerReady(atUptime: 100))

        // Different keyboard is ignored.
        XCTAssertFalse(tracker.record(.init(peerID: "mac-b", keyboardHash: otherHash, ready: true), receivedAtUptime: 100))
        XCTAssertFalse(tracker.isPeerReady(atUptime: 100))

        // Matching peer is accepted.
        XCTAssertTrue(tracker.record(.init(peerID: "mac-b", keyboardHash: matchingHash, ready: true), receivedAtUptime: 100))
        XCTAssertTrue(tracker.isPeerReady(atUptime: 100))
    }

    func testTrackerRespectsNotReadyAndStalenessWindow() {
        var tracker = PeerPresenceTracker(localPeerID: "mac-a", stalenessInterval: 30)
        tracker.setLocalKeyboardIdentifier("AA:BB:CC:DD:EE:FF")
        let hash = PeerPresenceTracker.keyboardHash(for: "AA:BB:CC:DD:EE:FF")!

        XCTAssertTrue(tracker.record(.init(peerID: "mac-b", keyboardHash: hash, ready: true), receivedAtUptime: 100))
        XCTAssertTrue(tracker.isPeerReady(atUptime: 130))
        XCTAssertFalse(tracker.isPeerReady(atUptime: 130.1))

        XCTAssertTrue(tracker.record(.init(peerID: "mac-b", keyboardHash: hash, ready: false), receivedAtUptime: 140))
        XCTAssertFalse(tracker.isPeerReady(atUptime: 140))
    }

    func testTrackerClearsPeersWhenLocalKeyboardChanges() {
        var tracker = PeerPresenceTracker(localPeerID: "mac-a", stalenessInterval: 30)
        tracker.setLocalKeyboardIdentifier("AA:BB:CC:DD:EE:FF")
        let hash = PeerPresenceTracker.keyboardHash(for: "AA:BB:CC:DD:EE:FF")!
        XCTAssertTrue(tracker.record(.init(peerID: "mac-b", keyboardHash: hash, ready: true), receivedAtUptime: 100))
        XCTAssertTrue(tracker.isPeerReady(atUptime: 100))

        tracker.setLocalKeyboardIdentifier("11:22:33:44:55:66")
        XCTAssertFalse(tracker.isPeerReady(atUptime: 100))
    }

    func testLocalReadinessRequiresAwakeScreensAndBluetooth() {
        var readiness = PeerLocalReadiness(
            keyboardIdentifier: "AA:BB:CC:DD:EE:FF",
            isSystemSleeping: false,
            areScreensSleeping: false,
            bluetoothPoweredOn: true
        )
        XCTAssertTrue(readiness.isReady)

        readiness.isSystemSleeping = true
        XCTAssertFalse(readiness.isReady)

        readiness.isSystemSleeping = false
        readiness.areScreensSleeping = true
        XCTAssertFalse(readiness.isReady)

        readiness.areScreensSleeping = false
        readiness.bluetoothPoweredOn = false
        XCTAssertFalse(readiness.isReady)

        readiness.bluetoothPoweredOn = true
        readiness.keyboardIdentifier = nil
        XCTAssertFalse(readiness.isReady)
    }

    func testFrameRoundTripAndPartialBuffer() {
        let first = PeerPresenceMessage(peerID: "mac-b", keyboardHash: "abc", ready: true)
        let second = PeerPresenceMessage(peerID: "mac-b", keyboardHash: "abc", ready: false)
        var buffer = Data()
        buffer.append(PeerPresenceMonitor.encodeFrame(first)!)
        let secondData = PeerPresenceMonitor.encodeFrame(second)!
        buffer.append(secondData.prefix(5))

        let decodedFirst = PeerPresenceMonitor.decodeFrames(from: &buffer)
        XCTAssertEqual(decodedFirst, [first])

        buffer.append(secondData.dropFirst(5))
        let decodedSecond = PeerPresenceMonitor.decodeFrames(from: &buffer)
        XCTAssertEqual(decodedSecond, [second])
        XCTAssertTrue(buffer.isEmpty)
    }
}
