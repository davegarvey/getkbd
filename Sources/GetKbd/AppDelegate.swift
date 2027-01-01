import AppKit
import Foundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settingsStore = SettingsStore()
    private let monitorShortcut = ShortcutController()
    private let sleepMonitor = SleepMonitor()
    private let monitorInputControl: MonitorInputControl = IOAVMonitorInputControl()
    private lazy var monitorInputLearner = MonitorInputLearner(control: monitorInputControl)
    private var monitorSwitchWatchdog: Task<Void, Never>?
    private let bluetoothRecovery = BluetoothRecoveryMonitor()
    private let peerPresence = PeerPresenceMonitor()
    private var peerReadiness = PeerLocalReadiness()

    private var keyboardController: IOBluetoothKeyboardController!
    private var displayMonitor: DisplayMonitor!
    private var usbHubMonitor: USBHubMonitor!
    private var ownershipController: OwnershipController!
    private var menuBarController: MenuBarController!
    private var settingsWindowController: SettingsWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let settings = settingsStore.value
        keyboardController = IOBluetoothKeyboardController(configuredKeyboard: settings.selectedKeyboard)
        displayMonitor = DisplayMonitor(configuredMonitor: settings.monitorIdentity)
        usbHubMonitor = USBHubMonitor(configuredHubIdentifiers: settings.selectedUSBHubIdentifiers)
        displayMonitor.primarySyncEnabled = settings.switchMainDisplay
        ownershipController = OwnershipController(
            keyboard: keyboardController,
            sleepBehavior: settings.sleepBehavior
        )
        ownershipController.isPeerReadyForSleep = { [weak self] in
            self?.peerPresence.isPeerReady ?? false
        }

        menuBarController = MenuBarController(
            ownership: ownershipController,
            settingsStore: settingsStore,
            currentDisplayIdentifier: { [weak self] in self?.displayMonitor.currentDisplayIdentifier },
            showSettings: { [weak self] in self?.showSettings() },
            switchMonitor: { [weak self] action in self?.switchMonitor(action) },
            enableBluetooth: { [weak self] in
                let succeeded = await BluetoothPowerController().enable()
                self?.keyboardController.refreshState()
                if succeeded {
                    GetKbdLog.event("bluetooth.enable.success")
                } else {
                    GetKbdLog.error("bluetooth.enable.failed", "Bluetooth could not be enabled; use System Settings")
                }
                return succeeded
            },
            quit: { NSApp.terminate(nil) }
        )

        monitorShortcut.onShortcut = { [weak self] in
            guard let self, self.settingsWindowController?.finishRecordingCurrentShortcut() != true else { return }
            self.menuBarController.performMonitorAction(.switchToOtherMac)
        }
        if let shortcut = settings.monitorShortcut {
            monitorShortcut.register(shortcut)
        }

        bluetoothRecovery.isOperationInProgress = { [weak self] in
            self?.ownershipController.isOperationInProgress ?? false
        }
        ownershipController.operationGate = { [weak self] target in
            guard let self else { return true }
            // Releases go ahead so that no pairing is left behind; the relaunch follows.
            return target == .connected
                ? self.bluetoothRecovery.allowClaim()
                : !self.bluetoothRecovery.isRelaunching
        }
        ownershipController.onOperationFinished = { [weak self] target, succeeded, automatic, unanswered in
            self?.bluetoothRecovery.operationFinished(
                target: target,
                succeeded: succeeded,
                automatic: automatic,
                unanswered: unanswered
            )
        }

        ownershipController.onChange = { [weak self] snapshot in
            guard let self else { return }
            self.settingsWindowController?.update(snapshot: snapshot)
            self.menuBarController.refresh()
            self.syncPeerPresence(bluetoothAvailability: snapshot.bluetoothAvailability)
        }
        ownershipController.onKeyboardReconfigurationFailure = { [weak self] message in
            guard let self else { return }
            var restoredSettings = self.settingsStore.value
            restoredSettings.selectedKeyboard = self.keyboardController.configuredKeyboard
            self.settingsStore.replace(restoredSettings)
            self.settingsWindowController?.reload()
            self.settingsWindowController?.showMessage(message)
            self.menuBarController.refresh()
        }
        displayMonitor.onIdentifierChange = { [weak self] _ in
            self?.monitorConnectionChanged()
        }
        displayMonitor.onChange = { [weak self] isPresent in
            if isPresent {
                self?.ownershipController.monitorConnected()
                self?.learnMonitorInput()
            } else {
                self?.ownershipController.monitorDisconnected()
            }
        }
        usbHubMonitor.onChange = { [weak self] isPresent in
            guard let self else { return }
            self.displayMonitor.updatePrimaryHubSignal(
                configured: !self.settingsStore.value.selectedUSBHubs.isEmpty,
                present: isPresent
            )
            if isPresent {
                self.ownershipController.usbHubConnected()
            } else {
                self.ownershipController.usbHubDisconnected()
            }
            self.monitorSwitchWatchdog?.cancel()
            self.monitorSwitchWatchdog = nil
            self.learnMonitorInput()
        }
        monitorInputLearner.onReading = { [weak self] value, isThisMac, displayIdentifier in
            self?.recordMonitorInput(value, isThisMac: isThisMac, displayIdentifier: displayIdentifier)
        }
        monitorInputLearner.onAvailabilityChange = { [weak self] available in
            self?.menuBarController.monitorControlAvailable = available
        }
        usbHubMonitor.onDevicesChanged = { [weak self] in
            self?.settingsWindowController?.usbHubListChanged()
        }


        sleepMonitor.onWillSleep = { [weak self] in
            guard let self else { return }
            self.peerReadiness.isSystemSleeping = true
            self.peerPresence.updateReadiness(self.peerReadiness)
            self.bluetoothRecovery.willSleep()
            self.displayMonitor.setPrimaryDisplaySleeping(true)
            self.ownershipController.willSleep()
        }
        sleepMonitor.onDidWake = { [weak self] in
            guard let self else { return }
            self.peerReadiness.isSystemSleeping = false
            self.syncPeerPresence()
            // Before the wake-time claim, so a restart during sleep is handled first.
            self.bluetoothRecovery.didWake()
            self.displayMonitor.setPrimaryDisplaySleeping(true)
            self.usbHubMonitor.refresh()
            self.displayMonitor.updatePrimaryHubSignal(
                configured: !self.settingsStore.value.selectedUSBHubs.isEmpty,
                present: self.usbHubMonitor.isPresent
            )
            self.displayMonitor.setPrimaryDisplaySleeping(false)
            self.ownershipController.didWake(
                monitorPresent: self.displayMonitor.isPresent,
                usbHubPresent: self.usbHubMonitor.isPresent
            )
            self.learnMonitorInput()
        }

        sleepMonitor.onScreensDidSleep = { [weak self] in
            guard let self else { return }
            self.peerReadiness.areScreensSleeping = true
            self.peerPresence.updateReadiness(self.peerReadiness)
            self.displayMonitor.setPrimaryScreensSleeping(true)
        }
        sleepMonitor.onScreensDidWake = { [weak self] in
            guard let self else { return }
            self.peerReadiness.areScreensSleeping = false
            self.syncPeerPresence()
            // Refresh while display changes are suspended, then reconcile after settling.
            self.displayMonitor.setPrimaryScreensSleeping(true)
            self.usbHubMonitor.refresh()
            self.displayMonitor.updatePrimaryHubSignal(
                configured: !self.settingsStore.value.selectedUSBHubs.isEmpty,
                present: self.usbHubMonitor.isPresent
            )
            self.displayMonitor.setPrimaryScreensSleeping(false)
        }

        // Record the Bluetooth daemon before any claim, so that a later restart is recognised.
        bluetoothRecovery.start()
        sleepMonitor.start()
        let monitorPresent = displayMonitor.start()
        usbHubMonitor.start()
        ownershipController.start(
            monitorPresent: monitorPresent,
            usbHubPresent: usbHubMonitor.isPresent
        )
        displayMonitor.updatePrimaryHubSignal(
            configured: !settings.selectedUSBHubs.isEmpty,
            present: usbHubMonitor.isPresent
        )
        if settings.launchAtLogin {
            _ = LoginItemController.setEnabled(true)
        }

        monitorConnectionChanged()
        menuBarController.refresh()
        learnMonitorInput()
        syncPeerPresence()

        if settings.needsOnboarding {
            DispatchQueue.main.async { [weak self] in
                self?.showSettings()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        monitorShortcut.unregister()
        peerPresence.stop()
        bluetoothRecovery.stop()
        sleepMonitor.stop()
        displayMonitor.stop()
        usbHubMonitor.stop()
        keyboardController.stop()
        monitorInputLearner.cancel()
    }

    /// Saves a newly recognised connection of the monitor so that it is recognised by
    /// identity from then on, and learns the inputs for the current connection.
    private func monitorConnectionChanged() {
        var settings = settingsStore.value
        if let displayIdentifier = displayMonitor.currentDisplayIdentifier,
           settings.selectedDisplay != nil,
           settings.connection(for: displayIdentifier) == nil {
            settings.addConnection(displayIdentifier: displayIdentifier)
            settingsStore.replace(settings)
            displayMonitor.configuredMonitor = settings.monitorIdentity
            GetKbdLog.event("monitor.connection.added", displayIdentifier)
        }
        menuBarController.refresh()
        learnMonitorInput()
    }

    /// Reads the monitor's input for the current hub state so that the menu can offer
    /// monitor switching. Learning never affects keyboard ownership.
    private func learnMonitorInput() {
        let settings = settingsStore.value
        guard !settings.needsOnboarding,
              let displayIdentifier = displayMonitor.currentDisplayIdentifier else {
            monitorInputLearner.cancel()
            return
        }
        monitorInputLearner.learn(displayIdentifier: displayIdentifier, hubPresent: usbHubMonitor.isPresent)
    }

    private func recordMonitorInput(_ value: Int, isThisMac: Bool, displayIdentifier: String) {
        var settings = settingsStore.value
        guard settings.monitorIdentity?.knownIdentifiers.contains(displayIdentifier) == true else { return }
        let existing = settings.monitorInputs(for: displayIdentifier)
        guard let inputs = LearnedMonitorInputs.recording(
            value,
            forThisMac: isThisMac,
            displayIdentifier: displayIdentifier,
            into: existing
        ) else {
            GetKbdLog.event("monitor.input.conflict", "\(isThisMac ? "thisMac" : "otherMac")=\(value)")
            return
        }
        settings.setMonitorInputs(inputs)
        guard settings.monitorInputs(for: displayIdentifier) != existing else { return }

        settingsStore.replace(settings)
        GetKbdLog.event("monitor.input.learned", "\(isThisMac ? "thisMac" : "otherMac")=\(value)")
        menuBarController.refresh()
    }

    private func switchMonitor(_ action: MonitorAction) {
        let settings = settingsStore.value
        guard let displayIdentifier = displayMonitor.currentDisplayIdentifier,
              let inputs = settings.monitorInputs(for: displayIdentifier),
              let target = action == .switchToOtherMac ? inputs.otherMac : inputs.thisMac else {
            return
        }

        let control = monitorInputControl
        GetKbdLog.event("monitor.switch.requested", "input=\(target)")
        monitorSwitchWatchdog?.cancel()
        monitorSwitchWatchdog = Task { [weak self] in
            let sent = await control.setInput(target, displayIdentifier: displayIdentifier)
            guard sent else {
                GetKbdLog.error("monitor.switch.failed", "The input change could not be sent")
                self?.monitorSwitchWatchdog = nil
                return
            }
            // A hub-group transition cancels this task; reaching the end means the monitor ignored the command.
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            guard !Task.isCancelled else { return }
            GetKbdLog.error("monitor.switch.failed", "The hub group did not change within 15 seconds")
            self?.monitorSwitchWatchdog = nil
        }
    }

    private func showSettings() {
        if let settingsWindowController {
            settingsWindowController.showAndFocus()
            return
        }

        let controller = SettingsWindowController(
            settingsStore: settingsStore,
            keyboard: keyboardController,
            usbHub: usbHubMonitor,
            display: displayMonitor,
            ownership: ownershipController,
            monitorShortcut: monitorShortcut,
            onChange: { [weak self] settings in
                self?.apply(settings)
            }
        )
        settingsWindowController = controller
        controller.showAndFocus()
    }

    private func apply(_ settings: AppSettings) {
        let previous = settingsStore.value
        var settings = settings
        let displayChanged = previous.selectedDisplay?.identifier != settings.selectedDisplay?.identifier
        if displayChanged {
            settings.monitorConnections = []
        }
        settingsStore.replace(settings)

        if displayChanged {
            displayMonitor.configuredMonitor = settings.monitorIdentity
        }
        if previous.selectedUSBHubIdentifiers != settings.selectedUSBHubIdentifiers {
            usbHubMonitor.configuredHubIdentifiers = settings.selectedUSBHubIdentifiers
        }
        displayMonitor.primarySyncEnabled = settings.switchMainDisplay
        ownershipController.sleepBehavior = settings.sleepBehavior
        syncPeerPresence()

        displayMonitor.updatePrimaryHubSignal(
            configured: !settings.selectedUSBHubs.isEmpty,
            present: usbHubMonitor.isPresent
        )

        ownershipController.updateSignals(
            monitorPresent: displayMonitor.isPresent,
            usbHubPresent: usbHubMonitor.isPresent
        )

        if previous.selectedKeyboard != settings.selectedKeyboard {
            ownershipController.reconfigureKeyboard(to: settings.selectedKeyboard)
        }

        if displayChanged || previous.selectedUSBHubIdentifiers != settings.selectedUSBHubIdentifiers {
            monitorConnectionChanged()
        }
        menuBarController.refresh()
    }

    private func syncPeerPresence(bluetoothAvailability: BluetoothAvailability? = nil) {
        let settings = settingsStore.value
        peerReadiness.keyboardIdentifier = settings.selectedKeyboard?.identifier
        peerReadiness.bluetoothPoweredOn = (bluetoothAvailability ?? keyboardController.bluetoothAvailability) == .poweredOn

        if settings.sleepBehavior == .releaseWhenPeerReady {
            peerPresence.start(readiness: peerReadiness)
            peerPresence.updateReadiness(peerReadiness)
        } else {
            peerPresence.stop()
        }
    }
}
