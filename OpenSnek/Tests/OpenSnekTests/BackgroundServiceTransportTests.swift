import Foundation
import Network
import XCTest
import OpenSnekCore
@testable import OpenSnek

/// Exercises background service transport behavior.
final class BackgroundServiceTransportTests: XCTestCase {
    func testCoordinatorConnectsToPublishedServiceAndRoutesRequests() async throws {
        let suiteName = "BackgroundServiceTransportTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let backend = StubServiceBackend()
        let host = try BackgroundServiceHost(backend: backend, defaults: defaults)
        try await host.start()
        defer { host.stop() }

        let publishedPort = defaults.integer(forKey: BackgroundServiceCoordinator.portDefaultsKey)
        XCTAssertGreaterThan(publishedPort, 0)
        XCTAssertEqual(defaults.integer(forKey: BackgroundServiceCoordinator.pidDefaultsKey), Int(ProcessInfo.processInfo.processIdentifier))

        let coordinator = await MainActor.run { BackgroundServiceCoordinator(defaults: UserDefaults(suiteName: suiteName)!) }
        let connectedBackend = try await coordinator.connectToRunningService()
        let serviceBackend = try XCTUnwrap(connectedBackend)

        let devices = try await serviceBackend.listDevices()
        XCTAssertEqual(devices.map(\.id), ["test-mouse"])

        let state = try await serviceBackend.readState(device: devices[0])
        XCTAssertEqual(state.poll_rate, 1000)
        XCTAssertEqual(state.dpi_stages.values, [800, 1600, 3200])
        XCTAssertEqual(state.dpi_stages.active_stage, 1)

        let applied = try await serviceBackend.apply(device: devices[0], patch: DevicePatch(pollRate: 500, dpiStages: [1200, 2400, 3600], activeStage: 2))
        XCTAssertEqual(applied.poll_rate, 500)
        XCTAssertEqual(applied.dpi_stages.values, [1200, 2400, 3600])
        XCTAssertEqual(applied.dpi_stages.active_stage, 2)

        let fast = try await serviceBackend.readDpiStagesFast(device: devices[0])
        XCTAssertEqual(fast, DpiFastSnapshot(active: 2, values: [1200, 2400, 3600]))
        let usesFastPolling = await serviceBackend.shouldUseFastDPIPolling(device: devices[0])
        XCTAssertTrue(usesFastPolling)
        let transportStatus = await serviceBackend.dpiUpdateTransportStatus(device: devices[0])
        XCTAssertEqual(transportStatus, .listening)

        let lighting = try await serviceBackend.readLightingColor(device: devices[0])
        XCTAssertEqual(lighting, RGBPatch(r: 10, g: 20, b: 30))

        let binding = try await serviceBackend.debugUSBReadButtonBinding(device: devices[0], slot: 5, profile: 2)
        XCTAssertEqual(binding, [0xAA, 0x55, 0x05, 0x02])

        let softwareLighting = try await serviceBackend.startSoftwareLighting(device: devices[0], request: SoftwareLightingEffectRequest(presetID: .cometChase))
        XCTAssertEqual(softwareLighting.state, .running)
        XCTAssertEqual(softwareLighting.request?.presetID, .cometChase)

        let softwareLightingStatus = await serviceBackend.softwareLightingStatus(deviceID: devices[0].id)
        XCTAssertEqual(softwareLightingStatus?.state, .running)
        XCTAssertEqual(softwareLightingStatus?.request?.presetID, .cometChase)

        let stoppedAllSoftwareLighting = await serviceBackend.stopAllSoftwareLighting()
        XCTAssertEqual(stoppedAllSoftwareLighting.map(\.state), [.stopped])
        XCTAssertEqual(stoppedAllSoftwareLighting.map(\.deviceID), [devices[0].id])

        let stoppedSoftwareLighting = await serviceBackend.stopSoftwareLighting(device: devices[0])
        XCTAssertEqual(stoppedSoftwareLighting?.state, .stopped)
    }

    func testSubscriberReceivesPushedStateUpdatesOverTCP() async throws {
        let suiteName = "BackgroundServiceTransportTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let backend = StubServiceBackend()
        let recorder = RemotePresenceRecorder()
        let host = try BackgroundServiceHost(backend: backend, defaults: defaults, remoteClientPresenceHandler: { presence in await recorder.record(presence) })
        try await host.start()
        defer { host.stop() }

        let coordinator = await MainActor.run { BackgroundServiceCoordinator(defaults: UserDefaults(suiteName: suiteName)!) }
        let connectedBackend = try await coordinator.connectToRunningService()
        let serviceBackend = try XCTUnwrap(connectedBackend)
        let stream = await serviceBackend.stateUpdates()
        var updates = stream.makeAsyncIterator()

        try await Self.waitUntil { await recorder.hasPresence(for: Int32(ProcessInfo.processInfo.processIdentifier)) }

        let acknowledgments = [Int32(ProcessInfo.processInfo.processIdentifier): UUID()]
        let snapshot = await backend.snapshot(updatedAt: Date(timeIntervalSince1970: 1_774_000_000), acknowledgedSelections: acknowledgments)
        let permission = HIDAccessStatus.unavailable()
        await backend.emit(.hidAccessStatus(permission))
        await backend.emit(.snapshot(snapshot))
        guard case .hidAccessStatus(let receivedPermission) = await updates.next() else { return XCTFail("Expected permission update") }
        XCTAssertEqual(receivedPermission, permission)

        guard let update = await updates.next() else {
            XCTFail("Expected snapshot update")
            return
        }
        switch update {
        case .snapshot(let receivedSnapshot):
            XCTAssertEqual(receivedSnapshot.devices.map(\.id), [snapshot.devices[0].id])
            XCTAssertEqual(receivedSnapshot.selectedDeviceID, snapshot.devices[0].id)
            XCTAssertEqual(receivedSnapshot.acknowledgedSelections, acknowledgments)
            XCTAssertEqual(receivedSnapshot.stateByDeviceID[snapshot.devices[0].id]?.dpi?.x, snapshot.stateByDeviceID[snapshot.devices[0].id]?.dpi?.x)
        default: XCTFail("Expected snapshot update, got \(update)")
        }
    }

    func testLegacySubscriptionStillReceivesSnapshotAfterPermissionChange() async throws {
        let suite = "legacy-permission-stream.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let backend = StubServiceBackend()
        let recorder = RemotePresenceRecorder()
        let host = try BackgroundServiceHost(backend: backend, defaults: defaults, remoteClientPresenceHandler: { await recorder.record($0) })
        try await host.start()
        defer { host.stop() }
        let port = UInt16(defaults.integer(forKey: BackgroundServiceCoordinator.portDefaultsKey))
        let connection = NWConnection(host: .ipv4(.loopback), port: try XCTUnwrap(NWEndpoint.Port(rawValue: port)), using: .tcp)
        defer { connection.cancel() }
        try await BackgroundServiceTransport.awaitReady(connection: connection)
        let legacyRequest = Data(#"{"sourceProcessID":157,"supportsWindowReopen":true}"#.utf8)
        let subscribe = BackgroundServiceRequestEnvelope(method: .subscribeStateUpdates, payload: legacyRequest)
        try await BackgroundServiceTransport.sendFrame(BackendCodec.encode(subscribe), over: connection)
        _ = try await BackgroundServiceTransport.receiveFrame(from: connection)
        try await Self.waitUntil { await recorder.hasPresence(for: 157) }
        await backend.emit(.hidAccessStatus(.unknown()))
        await backend.emit(.snapshot(await backend.snapshot(updatedAt: Date())))
        let frame = try await BackgroundServiceTransport.receiveFrame(from: connection)
        let envelope = try BackendCodec.decode(BackgroundServiceStreamServerEnvelope.self, from: frame)
        let update = try BackendCodec.decode(BackendStateUpdate.self, from: XCTUnwrap(envelope.payload))
        guard case .snapshot = update else { return XCTFail("The service sent the legacy subscriber an event its decoder cannot read: \(update)") }
    }

    func testSubscriberPresenceRoutesOverTCPAndClearsOnDisconnect() async throws {
        let suiteName = "BackgroundServiceTransportTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let backend = StubServiceBackend()
        let recorder = RemotePresenceRecorder()
        let host = try BackgroundServiceHost(backend: backend, defaults: defaults, remoteClientPresenceHandler: { presence in await recorder.record(presence) }, remoteClientDisconnectHandler: { processID in await recorder.disconnect(processID) })
        try await host.start()
        defer { host.stop() }

        let coordinator = await MainActor.run { BackgroundServiceCoordinator(defaults: UserDefaults(suiteName: suiteName)!) }
        let connectedBackend = try await coordinator.connectToRunningService()
        let serviceBackend = try XCTUnwrap(connectedBackend)
        let stream = await serviceBackend.stateUpdates()
        let consumer = Task { for await _ in stream {} }
        defer { consumer.cancel() }

        let expectedProcessID = Int32(ProcessInfo.processInfo.processIdentifier)
        try await Self.waitUntil { await recorder.hasPresence(for: expectedProcessID) }

        let requestID = UUID()
        await serviceBackend.updateRemoteClientPresence(CrossProcessClientPresence(sourceProcessID: expectedProcessID, selectedDeviceID: backend.device.id, isExplicitSelection: true, selectionRequestID: requestID))

        try await Self.waitUntil { await recorder.selectedDeviceID(for: expectedProcessID) == backend.device.id }
        let receivedRequestID = await recorder.selectionRequestID(for: expectedProcessID)
        XCTAssertEqual(receivedRequestID, requestID)

        consumer.cancel()
        _ = await consumer.result

        try await Self.waitUntil { await recorder.didDisconnect(processID: expectedProcessID) }
    }

    func testHostDeliversOpenSettingsControlEventOverTCPStream() async throws {
        let suiteName = "BackgroundServiceTransportTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let backend = StubServiceBackend()
        let recorder = RemotePresenceRecorder()
        let host = try BackgroundServiceHost(backend: backend, defaults: defaults, remoteClientPresenceHandler: { presence in await recorder.record(presence) })
        try await host.start()
        defer { host.stop() }

        let coordinator = await MainActor.run { BackgroundServiceCoordinator(defaults: UserDefaults(suiteName: suiteName)!) }
        let connectedBackend = try await coordinator.connectToRunningService()
        let serviceBackend = try XCTUnwrap(connectedBackend)
        let stream = await serviceBackend.stateUpdates()
        async let receivedUpdate = Self.firstUpdate(from: stream)

        try await Self.waitUntil { await recorder.hasPresence(for: Int32(ProcessInfo.processInfo.processIdentifier)) }

        let delivered = await host.requestOpenSettingsForConnectedClients()
        XCTAssertTrue(delivered)

        guard let update = await receivedUpdate else {
            XCTFail("Expected openSettingsRequested update")
            return
        }
        switch update {
        case .openSettingsRequested: break
        default: XCTFail("Expected openSettingsRequested, got \(update)")
        }
    }

    @MainActor func testClientLeavesPartialHostRegistrationIntact() async throws {
        let suite = "BackgroundServiceTransportTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(61333, forKey: BackgroundServiceCoordinator.portDefaultsKey)
        let coordinator = BackgroundServiceCoordinator(defaults: defaults)
        let backend = try await coordinator.connectToRunningService()
        XCTAssertNil(backend)
        XCTAssertEqual(defaults.integer(forKey: BackgroundServiceCoordinator.portDefaultsKey), 61333)
    }

    func testHostNegotiatesAndDeliversWindowReopenOverTCPStream() async throws {
        let suiteName = "BackgroundServiceTransportTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let recorder = RemotePresenceRecorder()
        let host = try BackgroundServiceHost(backend: StubServiceBackend(), defaults: defaults, remoteClientPresenceHandler: { presence in await recorder.record(presence) })
        try await host.start()
        defer { host.stop() }
        let coordinator = await MainActor.run { BackgroundServiceCoordinator(defaults: UserDefaults(suiteName: suiteName)!) }
        let connected = try await coordinator.connectToRunningService()
        let backend = try XCTUnwrap(connected)
        let stream = await backend.stateUpdates()
        let supported = await backend.supportsWindowReopen
        XCTAssertTrue(supported)
        try await Self.waitUntil { await recorder.hasPresence(for: Int32(ProcessInfo.processInfo.processIdentifier)) }
        let delivered = await host.requestOpenMainWindow()
        XCTAssertTrue(delivered)
        guard delivered else { return }
        guard case .openMainWindowRequested = await Self.firstUpdate(from: stream) else { return XCTFail("Expected a main window reopen request") }
    }

    @MainActor func testResidentEditorRetriesFailedReopenAndKeepsPollingWhileWindowIsOrderedOut() async throws {
        let suite = "BackgroundServiceTransportTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let recorder = RemotePresenceRecorder()
        let host = try BackgroundServiceHost(backend: StubServiceBackend(), defaults: defaults, remoteClientPresenceHandler: { await recorder.record($0) })
        try await host.start()
        defer { host.stop() }
        let service = BackgroundServiceCoordinator(defaults: defaults)
        let connected = try await service.connectToRunningService()
        let state = AppState(launchRole: .app, backend: try XCTUnwrap(connected), shouldCheckForReleaseUpdates: false, serviceCoordinator: service, autoStart: false)
        let controller = state.runtimeController
        await controller.ensureBackendStateUpdatesStarted()

        let app = NSApplication.shared
        let policy = app.activationPolicy()
        defer { app.setActivationPolicy(policy) }
        let chrome = WindowChromeConfigurator.Coordinator(runtimeController: controller)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer {
            state.runtimeController.tearDown()
            window.close()
        }
        var attempts = 0
        controller.openEditorWindow = {
            attempts += 1
            if attempts == 2 {
                chrome.attach(to: window)
                window.orderFront(nil)
            }
        }

        XCTAssertTrue(controller.keepEditorForReopen())
        XCTAssertTrue(controller.reopenEditorIfClosed())
        controller.requestSettingsInEditor()
        XCTAssertEqual(attempts, 1)
        try await Task.sleep(for: .milliseconds(350))
        XCTAssertEqual(app.activationPolicy(), .accessory)

        XCTAssertTrue(controller.reopenEditorIfClosed())
        window.orderOut(nil)
        XCTAssertFalse(window.isVisible)
        try await Task.sleep(for: .milliseconds(350))
        XCTAssertFalse(controller.reopenEditorIfClosed())
        XCTAssertEqual(app.activationPolicy(), .regular)
        XCTAssertEqual(attempts, 2)
        let countAfterHide = await recorder.presenceCount
        try await Self.waitUntil(timeout: 3) { await recorder.presenceCount > countAfterHide }
    }

    func testRemoteHIDAccessStatusCanReuseServiceHIDManager() async throws {
        let suiteName = "BackgroundServiceTransportTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let backend = StubServiceBackend()
        let host = try BackgroundServiceHost(backend: backend, defaults: defaults)
        try await host.start()
        defer { host.stop() }

        let coordinator = await MainActor.run { BackgroundServiceCoordinator(defaults: UserDefaults(suiteName: suiteName)!) }
        let connectedBackend = try await coordinator.connectToRunningService()
        let serviceBackend = try XCTUnwrap(connectedBackend)

        let status = await serviceBackend.hidAccessStatus(forceRefresh: false)
        let recordedForceRefreshes = await backend.recordedHIDAccessForceRefreshes()

        XCTAssertEqual(status.authorization, .granted)
        XCTAssertEqual(recordedForceRefreshes, [false])
    }

    private static func firstUpdate(from stream: AsyncStream<BackendStateUpdate>) async -> BackendStateUpdate? {
        for await update in stream { return update }
        return nil
    }

    private static func waitUntil(timeout: TimeInterval = 2.0, pollInterval: UInt64 = 20_000_000, condition: @escaping @Sendable () async -> Bool) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if await condition() { return }
            try await Task.sleep(nanoseconds: pollInterval)
        }
        XCTFail("Timed out waiting for condition")
    }
}

/// Provides a stub service backend test double.
private actor StubServiceBackend: HIDAccessRefreshControllingBackend {
    nonisolated var usesRemoteServiceTransport: Bool { false }

    nonisolated let device = MouseDevice(
        id: "test-mouse", vendor_id: 0x1532, product_id: 0x00B9, product_name: "Stub Mouse", transport: .usb, path_b64: "", serial: "SERIAL", firmware: "1.0.0", location_id: 1, profile_id: .basiliskV3XHyperspeed, supports_advanced_lighting_effects: true, onboard_profile_count: 1)

    private var stateUpdatesStream: AsyncStream<BackendStateUpdate>
    private var stateUpdatesContinuation: AsyncStream<BackendStateUpdate>.Continuation
    private var hidAccessForceRefreshes: [Bool] = []
    private var softwareLightingStatusByDeviceID: [String: SoftwareLightingEngineStatus] = [:]
    private var state = MouseState(
        device: DeviceSummary(id: "test-mouse", product_name: "Stub Mouse", serial: "SERIAL", transport: .usb, firmware: "1.0.0"), connection: "usb", battery_percent: 87, charging: false, dpi: DpiPair(x: 800, y: 800), dpi_stages: DpiStages(active_stage: 1, values: [800, 1600, 3200]),
        poll_rate: 1000, device_mode: DeviceMode(mode: 0x00, param: 0x00), led_value: 64, capabilities: Capabilities(dpi_stages: true, poll_rate: true, power_management: true, button_remap: true, lighting: true))

    init() {
        let (stream, continuation) = AsyncStream.makeStream(of: BackendStateUpdate.self)
        stateUpdatesStream = stream
        stateUpdatesContinuation = continuation
    }

    func listDevices() async throws -> [MouseDevice] { [device] }

    func readState(device _: MouseDevice) async throws -> MouseState { state }

    func readDpiStagesFast(device _: MouseDevice) async throws -> DpiFastSnapshot? {
        guard let active = state.dpi_stages.active_stage, let values = state.dpi_stages.values else { return nil }
        return DpiFastSnapshot(active: active, values: values)
    }

    func shouldUseFastDPIPolling(device _: MouseDevice) async -> Bool { true }

    func dpiUpdateTransportStatus(device _: MouseDevice) async -> DpiUpdateTransportStatus { .listening }

    func hidAccessStatus() async -> HIDAccessStatus { await hidAccessStatus(forceRefresh: true) }

    func hidAccessStatus(forceRefresh: Bool) async -> HIDAccessStatus {
        hidAccessForceRefreshes.append(forceRefresh)
        return HIDAccessStatus(authorization: .granted, hostLabel: "Test Host (io.opensnek.OpenSnek)", bundleIdentifier: "io.opensnek.OpenSnek", detail: nil)
    }

    func recordedHIDAccessForceRefreshes() -> [Bool] { hidAccessForceRefreshes }

    func stateUpdates() async -> AsyncStream<BackendStateUpdate> { stateUpdatesStream }

    func emit(_ update: BackendStateUpdate) { stateUpdatesContinuation.yield(update) }

    func snapshot(updatedAt: Date, acknowledgedSelections: [Int32: UUID] = [:]) -> SharedServiceSnapshot {
        SharedServiceSnapshot(devices: [device], stateByDeviceID: [device.id: state], lastUpdatedByDeviceID: [device.id: updatedAt], softwareLightingStatusByDeviceID: softwareLightingStatusByDeviceID, selectedDeviceID: device.id, acknowledgedSelections: acknowledgedSelections)
    }

    func apply(device _: MouseDevice, patch: DevicePatch) async throws -> MouseState {
        let nextValues = patch.dpiStages ?? state.dpi_stages.values
        let nextActive = patch.activeStage ?? state.dpi_stages.active_stage
        let nextPollRate = patch.pollRate ?? state.poll_rate
        let nextDpiValue = nextValues?.dropFirst(max(0, (nextActive ?? 1) - 1)).first ?? state.dpi?.x ?? 800

        state = MouseState(
            device: state.device, connection: state.connection, battery_percent: state.battery_percent, charging: state.charging, dpi: DpiPair(x: nextDpiValue, y: nextDpiValue), dpi_stages: DpiStages(active_stage: nextActive, values: nextValues), poll_rate: nextPollRate,
            sleep_timeout: state.sleep_timeout, device_mode: state.device_mode, low_battery_threshold_raw: state.low_battery_threshold_raw, scroll_mode: state.scroll_mode, scroll_acceleration: state.scroll_acceleration, scroll_smart_reel: state.scroll_smart_reel,
            active_onboard_profile: state.active_onboard_profile, onboard_profile_count: state.onboard_profile_count, led_value: state.led_value, capabilities: state.capabilities)
        return state
    }

    func readLightingColor(device _: MouseDevice) async throws -> RGBPatch? { RGBPatch(r: 10, g: 20, b: 30) }

    func debugUSBReadButtonBinding(device _: MouseDevice, slot: Int, profile: Int) async throws -> [UInt8]? { [0xAA, 0x55, UInt8(slot & 0xFF), UInt8(profile & 0xFF)] }

    func startSoftwareLighting(device: MouseDevice, request: SoftwareLightingEffectRequest) async throws -> SoftwareLightingEngineStatus {
        let status = SoftwareLightingEngineStatus(deviceID: device.id, state: .running, request: request, updatedAt: Date(timeIntervalSince1970: 1_774_000_100))
        softwareLightingStatusByDeviceID[device.id] = status
        return status
    }

    func stopSoftwareLighting(deviceID: String) async -> SoftwareLightingEngineStatus? {
        let status = SoftwareLightingEngineStatus(deviceID: deviceID, state: .stopped, request: softwareLightingStatusByDeviceID[deviceID]?.request, updatedAt: Date(timeIntervalSince1970: 1_774_000_101))
        softwareLightingStatusByDeviceID[deviceID] = status
        return status
    }

    func stopAllSoftwareLighting() async -> [SoftwareLightingEngineStatus] {
        let statuses = softwareLightingStatusByDeviceID.keys.sorted().map { deviceID in SoftwareLightingEngineStatus(deviceID: deviceID, state: .stopped, request: softwareLightingStatusByDeviceID[deviceID]?.request, updatedAt: Date(timeIntervalSince1970: 1_774_000_101)) }
        for status in statuses { softwareLightingStatusByDeviceID[status.deviceID] = status }
        return statuses
    }

    func softwareLightingStatus(deviceID: String) async -> SoftwareLightingEngineStatus? { softwareLightingStatusByDeviceID[deviceID] }
}

/// Stores remote presence recorder test data.
private actor RemotePresenceRecorder {
    private var latestPresenceByProcessID: [Int32: CrossProcessClientPresence] = [:]
    private var disconnectedProcessIDs: Set<Int32> = []

    private(set) var presenceCount = 0

    func record(_ presence: CrossProcessClientPresence) {
        presenceCount += 1
        latestPresenceByProcessID[presence.sourceProcessID] = presence
    }

    func disconnect(_ processID: Int32) {
        disconnectedProcessIDs.insert(processID)
        latestPresenceByProcessID.removeValue(forKey: processID)
    }

    func hasPresence(for processID: Int32) -> Bool { latestPresenceByProcessID[processID] != nil }

    func selectedDeviceID(for processID: Int32) -> String? { latestPresenceByProcessID[processID]?.selectedDeviceID }

    func selectionRequestID(for processID: Int32) -> UUID? { latestPresenceByProcessID[processID]?.selectionRequestID }

    func didDisconnect(processID: Int32) -> Bool { disconnectedProcessIDs.contains(processID) }
}
