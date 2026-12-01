import XCTest
import OpenSnekAppSupport
import OpenSnekCore
import OpenSnekHardware
@testable import OpenSnek

/// Exercises presence-driven hardware entry boundaries without opening HID or Bluetooth.
final class LocalBridgeBackendPresenceSleepTests: XCTestCase {
    @MainActor func testBluetoothConnectRunsBothScansAndRestoresOnce() async throws {
        let fixture = try BluetoothRestoreFixture()
        defer { fixture.cleanUp() }
        let operations = PresenceHardwareOperations(devices: [fixture.device])
        let presence = Self.backend(operations: operations)
        await fixture.deliver(.connected, from: presence)
        let counts = await operations.counts()
        XCTAssertEqual(counts.discovery, 2)
        await fixture.assertRestores(1)
    }

    @MainActor func testBluetoothDeviceFirstVisibleOnSecondScanRestoresOnce() async throws {
        let fixture = try BluetoothRestoreFixture()
        defer { fixture.cleanUp() }
        let operations = PresenceHardwareOperations(devices: [])
        let device = fixture.device
        let presence = LocalBridgeBackend(client: BridgeClient(startHIDMonitoring: false), discoverDevices: { await operations.discover() }, prepareBluetoothControlConnection: { _ in true }, presenceRefreshDelay: { await operations.setDevices([device]) })
        await fixture.deliver(.connected, from: presence)
        let counts = await operations.counts()
        XCTAssertEqual(counts.discovery, 2)
        XCTAssertEqual(fixture.app.deviceStore.devices.map(\.id), [device.id])
        await fixture.assertRestores(1)
    }

    @MainActor func testBluetoothSameIDReconnectDuringRestoreGetsOneFreshRestore() async throws { for remainsListed in [true, false] { try await checkReconnectDuringRestore(remainsListed: remainsListed) } }

    @MainActor private func checkReconnectDuringRestore(remainsListed: Bool) async throws {
        let fixture = try BluetoothRestoreFixture(holdFirstApply: true)
        defer { fixture.cleanUp() }
        let operations = PresenceHardwareOperations(devices: [fixture.device])
        let presence = Self.backend(operations: operations)
        let first = Task { await fixture.deliver(.connected, from: presence) }
        try await waitForAppStateCondition { await fixture.hardware.applyCount() > 0 }

        // A quick physical replug can leave the same ID in every discovery result.
        if !remainsListed { await operations.setDevices([]) }
        await fixture.deliver(.disconnected, from: presence)
        await operations.setDevices([fixture.device])
        await fixture.deliver(.connected, from: presence)
        await fixture.hardware.releaseFirstApply()
        await first.value
        try await waitForAppStateCondition {
            let started = await fixture.hardware.recordedPatches().filter { $0.dpiStages != nil }.count
            return await MainActor.run { started >= 2 && !fixture.app.deviceController.isRestoringSettings(for: fixture.device) }
        }
        await fixture.assertRestores(2, completed: 1)
    }

    func testReconnectWhileAsleepDefersDiscoveryAndWarmupUntilWakePoll() async throws {
        let device = Self.device()
        let operations = PresenceHardwareOperations(devices: [device])
        let power = DisplaySleepState()
        let backend = Self.backend(operations: operations)
        await backend.setDisplaySleepState(power)
        await backend.updateCachedDevices([device], updatedAt: Date(), publishUpdate: false)
        power.setAsleep(true)
        await backend.handleDevicePresenceEvent(Self.event(device, change: .connected))
        await backend.waitForPresenceWork()
        let asleep = await operations.counts()
        XCTAssertEqual(asleep.discovery, 0)
        XCTAssertEqual(asleep.warmup, 0)
        power.setAsleep(false)
        let devices = try await backend.listDevices()
        XCTAssertEqual(devices, [device])
        try await Self.waitUntil { await operations.counts().warmup == 1 }
        _ = try await backend.listDevices()
        let awake = await operations.counts()
        XCTAssertEqual(awake.discovery, 1)
        XCTAssertEqual(awake.warmup, 1)
    }

    func testReconnectQueuedBeforeSleepDoesNotStartHardwareUntilWake() async throws {
        let device = Self.device()
        let operations = PresenceHardwareOperations(devices: [device])
        let power = DisplaySleepState()
        let backend = Self.backend(operations: operations)
        await backend.setDisplaySleepState(power)
        await backend.receivePresenceThenSleep(Self.event(device, change: .connected), power: power)
        await backend.waitForPresenceWork()
        let asleep = await operations.counts()
        XCTAssertEqual(asleep.discovery, 0)
        XCTAssertEqual(asleep.warmup, 0)
        power.setAsleep(false)
        _ = try await backend.listDevices()
        try await Self.waitUntil { await operations.counts().warmup == 1 }
        let awake = await operations.counts()
        XCTAssertEqual(awake.discovery, 1)
        XCTAssertEqual(awake.warmup, 1)
    }

    func testWakeBeforeDelayedPresenceRefreshDoesNotDuplicateDeferredWarmup() async throws {
        let device = Self.device()
        let operations = PresenceHardwareOperations(devices: [device])
        let power = DisplaySleepState()
        let backend = Self.backend(operations: operations)
        await backend.setDisplaySleepState(power)
        await backend.receivePresenceThenSleep(Self.event(device, change: .connected), power: power)
        try await Task.sleep(for: .milliseconds(50))
        power.setAsleep(false)
        _ = try await backend.listDevices()
        try await Self.waitUntil { await operations.counts().warmup >= 1 }
        await backend.waitForPresenceWork()
        let awake = await operations.counts()
        XCTAssertEqual(awake.discovery, 1)
        XCTAssertEqual(awake.warmup, 1)
    }

    func testDisconnectBeforeWakeNeverWarmsDisappearedDevice() async throws {
        let device = Self.device()
        let operations = PresenceHardwareOperations(devices: [device])
        let power = DisplaySleepState()
        let backend = Self.backend(operations: operations)
        await backend.setDisplaySleepState(power)
        await backend.updateCachedDevices([device], updatedAt: Date(), publishUpdate: false)
        power.setAsleep(true)
        await backend.handleDevicePresenceEvent(Self.event(device, change: .connected))
        await operations.setDevices([])
        await backend.handleDevicePresenceEvent(Self.event(device, change: .disconnected))
        power.setAsleep(false)
        let devices = try await backend.listDevices()
        XCTAssertTrue(devices.isEmpty)
        let counts = await operations.counts()
        XCTAssertEqual(counts.discovery, 1)
        XCTAssertEqual(counts.warmup, 0)
    }

    func testQueuedReconnectCannotWarmDeviceThatDisconnectedBeforeWake() async throws {
        let device = Self.device()
        let operations = PresenceHardwareOperations(devices: [])
        let power = DisplaySleepState()
        let backend = Self.backend(operations: operations)
        await backend.setDisplaySleepState(power)
        await backend.receiveReconnectAndDisconnectAcrossSleep(Self.event(device, change: .connected), disconnect: Self.event(device, change: .disconnected), power: power)
        _ = try await backend.listDevices()
        await backend.waitForPresenceWork()
        let counts = await operations.counts()
        XCTAssertEqual(counts.warmup, 0)
    }

    func testAwakeReconnectKeepsImmediateWarmupAndPresenceDiscovery() async throws {
        let device = Self.device()
        let operations = PresenceHardwareOperations(devices: [device])
        let backend = Self.backend(operations: operations)
        await backend.handleDevicePresenceEvent(Self.event(device, change: .connected))
        try await Self.waitUntil {
            let counts = await operations.counts()
            return counts.discovery >= 1 && counts.warmup >= 1
        }
        let devices = try await backend.listDevices()
        XCTAssertEqual(devices, [device])
    }

    func testUSBDisconnectRefreshQueuedBeforeSleepWaitsForWake() async throws {
        let device = MouseDevice(id: "usb-test", vendor_id: 0x1532, product_id: 0x00AB, product_name: "Basilisk V3 Pro", transport: .usb, path_b64: "", serial: nil, firmware: nil)
        let operations = PresenceHardwareOperations(devices: [])
        let power = DisplaySleepState()
        let backend = Self.backend(operations: operations)
        await backend.setDisplaySleepState(power)
        await backend.updateCachedDevices([device], updatedAt: Date(), publishUpdate: false)
        await backend.receivePresenceThenSleep(Self.event(device, change: .disconnected), power: power)
        // Wait through the real debounce and its follow-on refresh.
        await backend.waitForPresenceWork()
        let asleepDevices = try await backend.listDevices()
        let asleep = await operations.counts()
        XCTAssertEqual(asleepDevices, [device])
        XCTAssertEqual(asleep.discovery, 0)
        XCTAssertEqual(asleep.warmup, 0)
        power.setAsleep(false)
        let awakeDevices = try await backend.listDevices()
        XCTAssertTrue(awakeDevices.isEmpty)
        let awake = await operations.counts()
        XCTAssertEqual(awake.discovery, 1)
    }

    func testAlreadyStartedWarmupCanFinishWhileAsleep() async throws {
        let device = Self.device()
        let operations = PresenceHardwareOperations(devices: [device])
        await operations.pauseNextWarmup()
        let power = DisplaySleepState()
        let backend = Self.backend(operations: operations)
        await backend.setDisplaySleepState(power)
        _ = try await backend.listDevices()
        try await Self.waitUntil { await operations.isWarmupPaused() }
        power.setAsleep(true)
        await operations.resumeWarmup()
        try await Self.waitUntil { await operations.completedWarmupCount() == 1 }
        let counts = await operations.counts()
        XCTAssertEqual(counts.warmup, 1)
        power.setAsleep(false)
        _ = try await backend.listDevices()
        let awake = await operations.counts()
        XCTAssertEqual(awake.warmup, 1)
    }

    func testSleepDuringDiscoveryAllowsReadToFinishButDefersFollowOnWarmup() async throws {
        let device = Self.device()
        let operations = PresenceHardwareOperations(devices: [device])
        await operations.pauseNextDiscovery()
        let power = DisplaySleepState()
        let backend = Self.backend(operations: operations)
        await backend.setDisplaySleepState(power)
        await backend.handleDevicePresenceEvent(Self.event(device, change: .connected))
        try await Self.waitUntil { await operations.isDiscoveryPaused() }
        power.setAsleep(true)
        let beforeSleep = await operations.counts()
        await operations.resumeDiscovery()
        await backend.waitForPresenceWork()
        let asleep = await operations.counts()
        XCTAssertEqual(asleep.discovery, 1)
        XCTAssertEqual(asleep.warmup, beforeSleep.warmup)
        power.setAsleep(false)
        _ = try await backend.listDevices()
        try await Self.waitUntil { await operations.counts().warmup == beforeSleep.warmup + 1 }
    }

    func testWakeSupersedesDelayedCallbackAfterDiscoveryFinishesDuringSleep() async throws {
        let device = Self.device()
        let operations = PresenceHardwareOperations(devices: [device])
        await operations.pauseNextDiscovery()
        let delay = PresenceRefreshDelay()
        let power = DisplaySleepState()
        let backend = LocalBridgeBackend(client: BridgeClient(startHIDMonitoring: false), discoverDevices: { await operations.discover() }, prepareBluetoothControlConnection: { await operations.warmup($0) }, presenceRefreshDelay: { await delay.wait() })
        await backend.setDisplaySleepState(power)
        await backend.handleDevicePresenceEvent(Self.event(device, change: .connected))
        try await Self.waitUntil { await operations.isDiscoveryPaused() }
        power.setAsleep(true)
        await operations.resumeDiscovery()
        try await Self.waitUntil { await delay.isWaiting() }
        await backend.waitForPresenceWarmups()
        let beforeWake = await operations.counts()
        power.setAsleep(false)
        _ = try await backend.listDevices()
        await backend.waitForPresenceWarmups()
        let reconciled = await operations.counts()
        XCTAssertEqual(reconciled.warmup, beforeWake.warmup + 1)
        await delay.resume()
        await backend.waitForPresenceWork()
        let finished = await operations.counts()
        XCTAssertEqual(finished.discovery, 2)
        XCTAssertEqual(finished.warmup, reconciled.warmup)
    }

    @MainActor func testWakeDeliversDeferredDisconnectWithDeveloperPollingOff() async throws {
        let defaults = UserDefaults.standard
        let key = DeveloperRuntimeOptions.pollingEnabledDefaultsKey
        let previous = defaults.object(forKey: key)
        defaults.set(false, forKey: key)
        defer { defaults.set(previous, forKey: key) }
        try XCTSkipIf(DeveloperRuntimeOptions.pollingEnabled(), "The polling override is only available in Debug builds")
        let device = Self.device()
        let operations = PresenceHardwareOperations(devices: [])
        let backend = Self.backend(operations: operations)
        let app = AppState(launchRole: .service, backend: backend, autoStart: false)
        await app.runtimeController.ensureBackendStateUpdatesStarted()
        await backend.updateCachedDevices([device], updatedAt: Date(), publishUpdate: false)
        app.deviceStore.devices = [device]
        app.runtimeController.handleDisplayDidSleep()
        await backend.handleDevicePresenceEvent(Self.event(device, change: .disconnected))
        let asleep = await operations.counts()
        XCTAssertEqual(asleep.discovery, 0)
        app.runtimeController.handleDisplayDidWake()
        try await waitForAppStateCondition { await MainActor.run { app.deviceStore.devices.isEmpty } }
        await app.runtimeController.pollRuntimeOnce(now: Date().addingTimeInterval(120))
        let afterWake = await operations.counts()
        XCTAssertEqual(afterWake.discovery, 1)
    }

    private static func backend(operations: PresenceHardwareOperations) -> LocalBridgeBackend { LocalBridgeBackend(client: BridgeClient(startHIDMonitoring: false), discoverDevices: { await operations.discover() }, prepareBluetoothControlConnection: { await operations.warmup($0) }) }

    private static func device() -> MouseDevice { BridgeClient.makeBluetoothFallbackDevice(summary: BLEVendorTransportClient.ConnectedPeripheralSummary(name: "BSK V3 PRO", identifier: UUID())) }

    private static func event(_ device: MouseDevice, change: HIDDevicePresenceChangeKind) -> HIDDevicePresenceEvent {
        HIDDevicePresenceEvent(deviceID: device.id, vendorID: device.vendor_id, productID: device.product_id, locationID: 0, transport: device.transport, change: change, observedAt: Date())
    }

    private static func waitUntil(_ condition: () async -> Bool) async throws {
        for _ in 0..<100 {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Presence work did not complete")
    }
}

/// Feeds real presence scans through the restore controller with isolated settings and simulated hardware.
@MainActor private struct BluetoothRestoreFixture {
    let device = makeRefactorTestDevice(id: "bt-presence", transport: .bluetooth, serial: "bt-presence", onboardProfileCount: 1)
    let hardware: AppStateRefactorStubBackend
    let app: AppState
    private let suite = "OpenSnekTests.bluetoothRestore.\(UUID().uuidString)"
    private let defaults: UserDefaults

    init(holdFirstApply: Bool = false) throws {
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let preferences = DevicePreferenceStore(defaults: defaults)
        preferences.persistConnectBehavior(.restoreOpenSnekSettings, device: device)
        preferences.persistDeviceSettingsSnapshot(makeRefactorSettingsSnapshot(color: RGBColor(r: 10, g: 20, b: 30)), device: device)
        let state = makeRefactorTestState(device: device, telemetry: RefactorTestStateTelemetry(connection: "bluetooth", batteryPercent: 80, dpiValues: [1400], activeStage: 0))
        hardware = AppStateRefactorStubBackend(devices: [device], stateByDeviceID: [device.id: state], holdFirstApply: holdFirstApply)
        app = AppState(launchRole: .app, backend: hardware, autoStart: false, preferenceStore: preferences)
    }

    func cleanUp() { defaults.removePersistentDomain(forName: suite) }

    func deliver(_ change: HIDDevicePresenceChangeKind, from presence: LocalBridgeBackend) async {
        let updates = await presence.stateUpdates()
        let event = HIDDevicePresenceEvent(deviceID: device.id, vendorID: device.vendor_id, productID: device.product_id, locationID: 1, transport: .bluetooth, change: change, observedAt: Date())
        await presence.handleDevicePresenceEvent(event)
        await presence.waitForPresenceWork()
        // Mark the end of this callback's buffered updates so duplicate scans are counted deterministically.
        await presence.updateCachedDevices([device], updatedAt: .distantFuture, publishUpdate: true)
        for await update in updates {
            guard case .deviceList(let devices, let updatedAt, let reconnects) = update else { continue }
            if updatedAt == .distantFuture { break }
            await app.deviceController.handleBackendDeviceListUpdate(devices, updatedAt: updatedAt, reconnectedDeviceIDs: reconnects)
        }
    }

    func assertRestores(_ expected: Int, completed: Int? = nil, file: StaticString = #filePath, line: UInt = #line) async {
        let patches = await hardware.recordedPatches()
        XCTAssertEqual(patches.compactMap(\.dpiStages), Array(repeating: [900, 1800, 3600], count: expected), file: file, line: line)
        XCTAssertEqual(patches.compactMap(\.buttonBinding).count, (completed ?? expected) * ButtonSlotDescriptor.defaults.count, file: file, line: line)
        XCTAssertEqual(app.deviceStore.state?.dpi_stages.values, [900, 1800, 3600], file: file, line: line)
    }
}

/// Records the hardware boundary and supplies the currently connected inventory.
private actor PresenceHardwareOperations {
    private var devices: [MouseDevice]
    private var discoveries = 0
    private var warmups = 0
    private var pauseWarmup = false
    private var warmupContinuation: CheckedContinuation<Void, Never>?
    private var completedWarmups = 0
    private var pauseDiscovery = false
    private var discoveryContinuation: CheckedContinuation<Void, Never>?

    init(devices: [MouseDevice]) { self.devices = devices }

    func setDevices(_ devices: [MouseDevice]) { self.devices = devices }

    func pauseNextDiscovery() { pauseDiscovery = true }

    func isDiscoveryPaused() -> Bool { discoveryContinuation != nil }

    func resumeDiscovery() {
        discoveryContinuation?.resume()
        discoveryContinuation = nil
    }

    func discover() async -> [MouseDevice] {
        discoveries += 1
        if pauseDiscovery {
            pauseDiscovery = false
            await withCheckedContinuation { discoveryContinuation = $0 }
        }
        return devices
    }

    func pauseNextWarmup() { pauseWarmup = true }

    func isWarmupPaused() -> Bool { warmupContinuation != nil }

    func resumeWarmup() {
        warmupContinuation?.resume()
        warmupContinuation = nil
    }

    func completedWarmupCount() -> Int { completedWarmups }

    func warmup(_: String?) async -> Bool {
        warmups += 1
        if pauseWarmup {
            pauseWarmup = false
            await withCheckedContinuation { warmupContinuation = $0 }
        }
        completedWarmups += 1
        return true
    }

    func counts() -> (discovery: Int, warmup: Int) { (discoveries, warmups) }
}

/// Delivers sleep before actor-inherited callback tasks can enter hardware operations.
private extension LocalBridgeBackend {
    func receivePresenceThenSleep(_ event: HIDDevicePresenceEvent, power: DisplaySleepState) {
        handleDevicePresenceEvent(event)
        power.setAsleep(true)
    }

    func receiveReconnectAndDisconnectAcrossSleep(_ connect: HIDDevicePresenceEvent, disconnect: HIDDevicePresenceEvent, power: DisplaySleepState) {
        handleDevicePresenceEvent(connect)
        power.setAsleep(true)
        handleDevicePresenceEvent(disconnect)
        power.setAsleep(false)
    }
}

/// Holds the delayed callback until wake reconciliation and its warmup have finished.
private actor PresenceRefreshDelay {
    private var continuation: CheckedContinuation<Void, Never>?
    func wait() async { await withCheckedContinuation { continuation = $0 } }
    func isWaiting() -> Bool { continuation != nil }
    func resume() {
        continuation?.resume()
        continuation = nil
    }
}
