import CryptoKit
import Foundation
import Network

struct PeerPresenceMessage: Codable, Equatable, Sendable {
    let peerID: String
    let keyboardHash: String
    let ready: Bool
}

struct PeerPresenceTracker: Sendable {
    static let defaultStalenessInterval: TimeInterval = 30

    let localPeerID: String
    let stalenessInterval: TimeInterval
    private(set) var localKeyboardHash: String?
    private var peers: [String: (ready: Bool, lastSeenUptime: TimeInterval)] = [:]

    init(
        localPeerID: String = UUID().uuidString,
        stalenessInterval: TimeInterval = PeerPresenceTracker.defaultStalenessInterval
    ) {
        self.localPeerID = localPeerID
        self.stalenessInterval = stalenessInterval
    }

    static func keyboardHash(for identifier: String?) -> String? {
        guard let identifier, !identifier.isEmpty else { return nil }
        let normalized = normalizedBluetoothIdentifier(identifier)
        guard !normalized.isEmpty else { return nil }
        let digest = SHA256.hash(data: Data(normalized.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    mutating func setLocalKeyboardIdentifier(_ identifier: String?) {
        let newHash = Self.keyboardHash(for: identifier)
        if newHash != localKeyboardHash {
            localKeyboardHash = newHash
            peers.removeAll()
        }
    }

    mutating func record(_ message: PeerPresenceMessage, receivedAtUptime now: TimeInterval) -> Bool {
        guard message.peerID != localPeerID,
              let localKeyboardHash,
              message.keyboardHash == localKeyboardHash else {
            return false
        }
        peers[message.peerID] = (ready: message.ready, lastSeenUptime: now)
        return true
    }

    mutating func removePeer(id: String) {
        peers.removeValue(forKey: id)
    }

    mutating func reset() {
        peers.removeAll()
    }

    func isPeerReady(atUptime now: TimeInterval) -> Bool {
        guard localKeyboardHash != nil else { return false }
        return peers.values.contains { entry in
            entry.ready && now >= entry.lastSeenUptime && (now - entry.lastSeenUptime) <= stalenessInterval
        }
    }
}

struct PeerLocalReadiness: Equatable, Sendable {
    var keyboardIdentifier: String?
    var isSystemSleeping = false
    var areScreensSleeping = false
    var bluetoothPoweredOn = false

    var keyboardHash: String? {
        PeerPresenceTracker.keyboardHash(for: keyboardIdentifier)
    }

    var isReady: Bool {
        keyboardHash != nil && !isSystemSleeping && !areScreensSleeping && bluetoothPoweredOn
    }
}

@MainActor
final class PeerPresenceMonitor {
    static let serviceType = "_getkbd._tcp"
    static let heartbeatIntervalSeconds: TimeInterval = 10

    private let queue = DispatchQueue(label: "com.getkbd.peer-presence", qos: .utility)
    private var tracker: PeerPresenceTracker
    private var readiness = PeerLocalReadiness()
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private var connectionPeerIDs: [ObjectIdentifier: String] = [:]
    private var receiveBuffers: [ObjectIdentifier: Data] = [:]
    private var lastBrowseResults: Set<NWBrowser.Result> = []
    private var lastPeerReady: [String: Bool] = [:]
    private var heartbeatTimer: Timer?
    private(set) var isRunning = false

    private static let maxFrameSize = 4096

    init(
        localPeerID: String = UUID().uuidString,
        stalenessInterval: TimeInterval = PeerPresenceTracker.defaultStalenessInterval
    ) {
        self.tracker = PeerPresenceTracker(localPeerID: localPeerID, stalenessInterval: stalenessInterval)
    }

    var isPeerReady: Bool {
        guard isRunning else { return false }
        return tracker.isPeerReady(atUptime: ProcessInfo.processInfo.systemUptime)
    }

    func start(readiness: PeerLocalReadiness) {
        self.readiness = readiness
        tracker.setLocalKeyboardIdentifier(readiness.keyboardIdentifier)
        guard !isRunning else {
            broadcastReadiness()
            return
        }

        isRunning = true
        GetKbdLog.event("peer.presence.started", "peer=\(tracker.localPeerID)")
        startListener()
        startBrowser()
        let timer = Timer(timeInterval: Self.heartbeatIntervalSeconds, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.connectToMissingPeers()
                self?.broadcastReadiness()
            }
        }
        timer.tolerance = 1.0
        RunLoop.main.add(timer, forMode: .common)
        heartbeatTimer = timer
    }

    func stop() {
        guard isRunning || listener != nil || browser != nil || !connections.isEmpty else { return }
        isRunning = false
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
        listener?.cancel()
        listener = nil
        browser?.cancel()
        browser = nil
        for connection in connections.values {
            connection.cancel()
        }
        connections.removeAll()
        connectionPeerIDs.removeAll()
        receiveBuffers.removeAll()
        lastBrowseResults.removeAll()
        lastPeerReady.removeAll()
        tracker.reset()
        GetKbdLog.event("peer.presence.stopped")
    }

    func updateReadiness(_ newReadiness: PeerLocalReadiness) {
        let changed = newReadiness != readiness
        readiness = newReadiness
        tracker.setLocalKeyboardIdentifier(newReadiness.keyboardIdentifier)
        guard isRunning, changed else { return }
        broadcastReadiness()
    }

    func broadcastReadiness() {
        guard isRunning, let message = currentMessage() else { return }
        guard let payload = Self.encodeFrame(message) else { return }
        for connection in connections.values where connection.state == .ready {
            connection.send(content: payload, completion: .contentProcessed { _ in })
        }
    }

    private func currentMessage() -> PeerPresenceMessage? {
        guard let keyboardHash = readiness.keyboardHash else { return nil }
        return PeerPresenceMessage(
            peerID: tracker.localPeerID,
            keyboardHash: keyboardHash,
            ready: readiness.isReady
        )
    }

    private func startListener() {
        do {
            let parameters = NWParameters.tcp
            parameters.includePeerToPeer = true
            let listener = try NWListener(using: parameters)
            let txt = NWTXTRecord(["peerID": tracker.localPeerID])
            listener.service = NWListener.Service(name: tracker.localPeerID, type: Self.serviceType, txtRecord: txt)
            listener.newConnectionHandler = { [weak self] connection in
                Task { @MainActor [weak self] in
                    self?.register(connection: connection)
                }
            }
            listener.stateUpdateHandler = { state in
                if case .failed(let error) = state {
                    Task { @MainActor in
                        GetKbdLog.error("peer.listener.failed", error.localizedDescription)
                    }
                }
            }
            self.listener = listener
            listener.start(queue: queue)
        } catch {
            GetKbdLog.error("peer.listener.failed", error.localizedDescription)
        }
    }

    private func startBrowser() {
        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = true
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: Self.serviceType, domain: nil), using: parameters)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            Task { @MainActor [weak self] in
                self?.handleBrowseResults(results)
            }
        }
        browser.stateUpdateHandler = { state in
            if case .failed(let error) = state {
                Task { @MainActor in
                    GetKbdLog.error("peer.browser.failed", error.localizedDescription)
                }
            }
        }
        self.browser = browser
        browser.start(queue: queue)
    }

    private func handleBrowseResults(_ results: Set<NWBrowser.Result>) {
        guard isRunning else { return }
        lastBrowseResults = results
        connectToMissingPeers()
    }

    private func connectToMissingPeers() {
        guard isRunning else { return }
        for result in lastBrowseResults {
            guard case .service(let name, _, _, _) = result.endpoint else { continue }
            guard name != tracker.localPeerID else { continue }
            guard !connectionPeerIDs.values.contains(name) else { continue }

            let parameters = NWParameters.tcp
            parameters.includePeerToPeer = true
            let connection = NWConnection(to: result.endpoint, using: parameters)
            register(connection: connection, knownPeerID: name)
        }
    }

    private func register(connection: NWConnection, knownPeerID: String? = nil) {
        let id = ObjectIdentifier(connection)
        connections[id] = connection
        if let knownPeerID {
            connectionPeerIDs[id] = knownPeerID
        }
        receiveBuffers[id] = Data()
        let direction = knownPeerID == nil ? "inbound" : "outbound"

        connection.stateUpdateHandler = { [weak self] state in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch state {
                case .ready:
                    GetKbdLog.event("peer.connected", "direction=\(direction) peer=\(self.connectionPeerIDs[id] ?? "unknown")")
                    self.sendCurrentMessage(on: connection)
                    self.receiveLoop(on: connection)
                case .failed(let error):
                    self.unregister(connection: connection, reason: error.localizedDescription)
                case .cancelled:
                    self.unregister(connection: connection, reason: "cancelled")
                default:
                    break
                }
            }
        }
        connection.start(queue: queue)
    }

    private func unregister(connection: NWConnection, reason: String) {
        let id = ObjectIdentifier(connection)
        guard connections.removeValue(forKey: id) != nil else { return }
        receiveBuffers.removeValue(forKey: id)
        if let peerID = connectionPeerIDs.removeValue(forKey: id) {
            let hasOtherConnection = connectionPeerIDs.values.contains(peerID)
            if !hasOtherConnection {
                tracker.removePeer(id: peerID)
                lastPeerReady.removeValue(forKey: peerID)
            }
            GetKbdLog.event("peer.disconnected", "peer=\(peerID) remaining=\(hasOtherConnection) reason=\(reason)")
        }
    }

    private func sendCurrentMessage(on connection: NWConnection) {
        guard isRunning, let message = currentMessage(), let payload = Self.encodeFrame(message) else { return }
        connection.send(content: payload, completion: .contentProcessed { _ in })
    }

    private func receiveLoop(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: Self.maxFrameSize) { [weak self] data, _, isComplete, error in
            Task { @MainActor [weak self] in
                guard let self, self.isRunning else { return }
                let id = ObjectIdentifier(connection)
                if let data, !data.isEmpty {
                    var buffer = self.receiveBuffers[id] ?? Data()
                    buffer.append(data)
                    if buffer.count > Self.maxFrameSize * 2 {
                        connection.cancel()
                        return
                    }
                    let messages = Self.decodeFrames(from: &buffer)
                    self.receiveBuffers[id] = buffer
                    let now = ProcessInfo.processInfo.systemUptime
                    for message in messages {
                        if message.peerID != self.tracker.localPeerID {
                            // If another connection for this peer is already ready, close this duplicate.
                            let duplicateReady = self.connectionPeerIDs.contains { otherID, otherPeerID in
                                otherID != id && otherPeerID == message.peerID && self.connections[otherID]?.state == .ready
                            }
                            if duplicateReady {
                                connection.cancel()
                                return
                            }
                            self.connectionPeerIDs[id] = message.peerID
                        }
                        if self.tracker.record(message, receivedAtUptime: now),
                           self.lastPeerReady[message.peerID] != message.ready {
                            self.lastPeerReady[message.peerID] = message.ready
                            GetKbdLog.event("peer.readiness.changed", "peer=\(message.peerID) ready=\(message.ready)")
                        }
                    }
                }
                if isComplete || error != nil {
                    connection.cancel()
                    return
                }
                self.receiveLoop(on: connection)
            }
        }
    }

    nonisolated static func encodeFrame(_ message: PeerPresenceMessage) -> Data? {
        guard var data = try? JSONEncoder().encode(message) else { return nil }
        data.append(0x0A)
        return data
    }

    nonisolated static func decodeFrames(from buffer: inout Data) -> [PeerPresenceMessage] {
        var messages: [PeerPresenceMessage] = []
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer.subdata(in: buffer.startIndex..<newline)
            buffer.removeSubrange(buffer.startIndex...newline)
            guard !line.isEmpty,
                  let message = try? JSONDecoder().decode(PeerPresenceMessage.self, from: line) else {
                continue
            }
            messages.append(message)
        }
        return messages
    }
}
