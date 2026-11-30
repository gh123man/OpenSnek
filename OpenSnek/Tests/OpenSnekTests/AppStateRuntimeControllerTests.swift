import Foundation
import XCTest
import OpenSnekCore
import OpenSnekHardware
@testable import OpenSnek

/// Exercises runtime power transitions without hardware or workspace notifications.
final class AppStateRuntimeControllerTests: XCTestCase {
    @MainActor func testRuntimeWaitReturnsEarlyWhenSignalledAndDuplicateSignalsAreHarmless() async {
        let appState = AppState(launchRole: .service, backend: RuntimePollingRecordingBackend(), autoStart: false)
        let runtime = appState.runtimeController
        let entered = expectation(description: "Runtime wait entered")
        let start = Date()
        let waiting = Task { @MainActor in
            entered.fulfill()
            await runtime.waitForNextRuntimePoll(interval: 0.4)
        }
        await fulfillment(of: [entered], timeout: 1.0)
        runtime.signalRuntimeWake()
        runtime.signalRuntimeWake()
        await waiting.value
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.3)

        // The completed sleeper is released; a duplicate signal leaves no stale pending wake.
        let nextWaitStarted = Date()
        await runtime.waitForNextRuntimePoll(interval: 0.03)
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(nextWaitStarted), 0.02)
    }

    @MainActor func testRuntimeWaitCoalescesPendingSignalsThenHonorsUnsignalledInterval() async {
        let appState = AppState(launchRole: .service, backend: RuntimePollingRecordingBackend(), autoStart: false)
        let runtime = appState.runtimeController
        runtime.signalRuntimeWake()
        runtime.signalRuntimeWake()
        let start = Date()
        await runtime.waitForNextRuntimePoll(interval: 0.4)
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.3)
        let nextWaitStarted = Date()
        await runtime.waitForNextRuntimePoll(interval: 0.03)
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(nextWaitStarted), 0.02)
    }

    @MainActor func testRuntimeWaitSkipsZeroIntervalsAndTeardownClearsPendingSignal() async {
        let appState = AppState(launchRole: .service, backend: RuntimePollingRecordingBackend(), autoStart: false)
        let runtime = appState.runtimeController
        await runtime.waitForNextRuntimePoll(interval: 0)
        await runtime.waitForNextRuntimePoll(interval: 0.000_000_000_1)
        runtime.signalRuntimeWake()
        runtime.tearDown()
        runtime.signalRuntimeWake()
        let start = Date()
        await runtime.waitForNextRuntimePoll(interval: 0.4)
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.3)
    }

    @MainActor func testTeardownReleasesActiveRuntimeWait() async {
        let appState = AppState(launchRole: .service, backend: RuntimePollingRecordingBackend(), autoStart: false)
        let runtime = appState.runtimeController
        let entered = expectation(description: "Runtime wait entered")
        let start = Date()
        let waiting = Task { @MainActor in
            entered.fulfill()
            await runtime.waitForNextRuntimePoll(interval: 0.4)
        }
        await fulfillment(of: [entered], timeout: 1.0)
        runtime.tearDown()
        await waiting.value
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.3)
    }

    @MainActor func testObserverRegistrationWhileDisplaysAlreadyAsleepDefersFirstPollUntilWake() async throws {
        let backend = RuntimePollingRecordingBackend()
        let app = AppState(launchRole: .service, backend: backend, autoStart: false)
        let runtime = app.runtimeController
        runtime.installPowerObservers(displaysAreAsleep: { true })
        await runtime.pollRuntimeOnce()
        let sleeping = await backend.pollCounts()
        XCTAssertTrue(runtime.isDisplayAsleep)
        XCTAssertEqual(sleeping["presence", default: 0], 0)
        runtime.handleDisplayDidWake()
        try await waitForAppStateCondition { await backend.pollCounts()["presence", default: 0] > 0 }
    }

    @MainActor func testDisplaySleepSuspendsPresenceStateAndFastDpiPolling() async {
        let backend = RuntimePollingRecordingBackend()
        let appState = AppState(launchRole: .service, backend: backend, autoStart: false)
        let runtime = appState.runtimeController
        let now = Date()
        await appState.deviceController.refreshDevices()
        await runtime.pollRuntimeOnce(now: now)
        let beforeSleep = await backend.pollCounts()
        XCTAssertGreaterThan(beforeSleep["presence", default: 0], 0)
        XCTAssertGreaterThan(beforeSleep["state", default: 0], 0)
        XCTAssertGreaterThan(beforeSleep["dpi", default: 0], 0)

        runtime.handleDisplayDidSleep()
        runtime.handleDisplayDidSleep()
        XCTAssertTrue(runtime.isDisplayAsleep)
        XCTAssertTrue(runtime.isHardwarePollingSuspended)
        XCTAssertEqual(runtime.runtimeSleepInterval(after: now), RuntimeWakeSchedule.suspendedForSleepInterval)
        await runtime.pollRuntimeOnce(now: now.addingTimeInterval(120))
        await runtime.pollRuntimeOnce(now: now.addingTimeInterval(240))

        let whileAsleep = await backend.pollCounts()
        XCTAssertEqual(whileAsleep, beforeSleep)
    }

    @MainActor func testDisplaySleepDuringPresenceReadPreventsFollowOnHardwareOperations() async throws {
        let backend = RuntimePollingRecordingBackend()
        let appState = AppState(launchRole: .service, backend: backend, autoStart: false)
        await appState.deviceController.refreshDevices()
        let beforePoll = await backend.pollCounts()
        let failuresBeforePoll = appState.deviceController.refreshFailureCountByDeviceID
        let backoffBeforePoll = appState.deviceController.stateRefreshSuppressedUntilByDeviceID
        await backend.pauseNextPresenceRead()
        let poll = Task { await appState.runtimeController.pollRuntimeOnce() }
        try await waitForAppStateCondition { await backend.isPresenceReadPaused() }
        appState.runtimeController.handleDisplayDidSleep()
        await backend.resumePresenceRead()
        await poll.value

        var expected = beforePoll
        expected["presence", default: 0] += 1
        let afterPoll = await backend.pollCounts()
        XCTAssertEqual(afterPoll, expected)
        XCTAssertEqual(appState.deviceController.refreshFailureCountByDeviceID, failuresBeforePoll)
        XCTAssertEqual(appState.deviceController.stateRefreshSuppressedUntilByDeviceID, backoffBeforePoll)
    }

    @MainActor func testTeardownDuringPresenceReadStopsFollowOnPolling() async throws {
        let backend = RuntimePollingRecordingBackend()
        let app = AppState(launchRole: .service, backend: backend, autoStart: false)
        let runtime = app.runtimeController
        await app.deviceController.refreshDevices()
        let before = await backend.pollCounts()
        await backend.pauseNextPresenceRead()
        let poll = Task { await runtime.pollRuntimeOnce() }
        try await waitForAppStateCondition { await backend.isPresenceReadPaused() }
        runtime.tearDown()
        await backend.resumePresenceRead()
        await poll.value
        var expected = before
        expected["presence", default: 0] += 1
        let after = await backend.pollCounts()
        XCTAssertEqual(after, expected)
    }

    @MainActor func testDisplayWakeResetsAllDeadlinesAndImmediatelyResumesPolling() async throws {
        let backend = RuntimePollingRecordingBackend()
        let appState = AppState(launchRole: .service, backend: backend, autoStart: false)
        let runtime = appState.runtimeController
        await appState.deviceController.refreshDevices()
        let now = Date()
        await runtime.pollRuntimeOnce(now: now)
        let beforeSleep = await backend.pollCounts()
        let wakeAt = now.addingTimeInterval(0.01)
        // No normal polling deadline has elapsed, so wake must reset each one.
        runtime.handleDisplayDidSleep()
        runtime.handleDisplayDidWake(now: wakeAt)
        XCTAssertFalse(runtime.isDisplayAsleep)
        XCTAssertTrue(runtime.isHardwarePollingSuspended)
        XCTAssertEqual(runtime.runtimeSleepInterval(after: wakeAt), RuntimeWakeSchedule.suspendedForSleepInterval)

        try await waitForAppStateCondition {
            let counts = await backend.pollCounts()
            return ["presence", "state", "dpi"].allSatisfy { counts[$0, default: 0] > beforeSleep[$0, default: 0] }
        }
        let afterWake = await backend.pollCounts()
        await runtime.pollRuntimeOnce(now: wakeAt)
        let sameDeadline = await backend.pollCounts()
        XCTAssertEqual(sameDeadline, afterWake)
        XCTAssertEqual(runtime.runtimeSleepInterval(after: wakeAt), 1.0, accuracy: 0.001)
    }

    @MainActor func testDisplaySleepWhileSystemAsleepRequiresBothWakeSignalsInEitherOrder() async throws {
        for displayWakesFirst in [false, true] {
            let backend = RuntimePollingRecordingBackend()
            let appState = AppState(launchRole: .service, backend: backend, autoStart: false)
            let runtime = appState.runtimeController
            let now = Date()
            runtime.handleSystemWillSleep(now: now)
            runtime.handleDisplayDidSleep()
            XCTAssertTrue(runtime.isDisplayAsleep)

            if displayWakesFirst { runtime.handleDisplayDidWake(now: now) } else { runtime.handleSystemDidWake(now: now) }
            XCTAssertTrue(runtime.isHardwarePollingSuspended)
            XCTAssertEqual(runtime.runtimeSleepInterval(after: now), RuntimeWakeSchedule.suspendedForSleepInterval)
            await runtime.pollRuntimeOnce(now: now.addingTimeInterval(120))
            let whileAsleep = await backend.pollCounts()
            XCTAssertTrue(whileAsleep.isEmpty)

            if displayWakesFirst { runtime.handleSystemDidWake(now: now) } else { runtime.handleDisplayDidWake(now: now) }
            XCTAssertTrue(runtime.isHardwarePollingSuspended)
            try await waitForAppStateCondition { await backend.pollCounts()["presence", default: 0] > 0 }
            XCTAssertFalse(runtime.isHardwarePollingSuspended)
        }
    }

    @MainActor func testSystemSleepStillSuspendsPollingAfterDisplayOnlySleepCycle() async throws {
        let backend = RuntimePollingRecordingBackend()
        let appState = AppState(launchRole: .service, backend: backend, autoStart: false)
        let runtime = appState.runtimeController
        let now = Date()
        runtime.handleDisplayDidSleep()
        runtime.handleSystemWillSleep(now: now)
        runtime.handleDisplayDidWake(now: now)
        await runtime.pollRuntimeOnce(now: now.addingTimeInterval(120))
        let whileAsleep = await backend.pollCounts()
        XCTAssertTrue(whileAsleep.isEmpty)

        runtime.handleSystemDidWake(now: now)
        try await waitForAppStateCondition { await backend.pollCounts()["presence", default: 0] > 0 }
        XCTAssertFalse(runtime.isDisplayAsleep)
        XCTAssertFalse(runtime.isHardwarePollingSuspended)
    }

    @MainActor func testDisplaySleepMakesHardwareEntryPointsNoOpsWithoutChangingDeviceState() async {
        let backend = RuntimePollingRecordingBackend()
        let appState = AppState(launchRole: .service, backend: backend, autoStart: false)
        let controller = appState.deviceController
        let device = backend.device
        let now = Date()
        appState.runtimeController.handleDisplayDidSleep()
        _ = controller.applyDeviceList([device], source: "test")
        await controller.selectedRecoveryRefreshTask?.value
        let state = makeRefactorTestState(device: device, telemetry: RefactorTestStateTelemetry(connection: "bluetooth", batteryPercent: 80, dpiValues: [800, 1600, 3200], activeStage: 1))
        controller.cacheState(state, sourceDeviceID: device.id, presentationDeviceID: device.id, updatedAt: now)
        appState.deviceStore.state = state
        appState.deviceStore.lastUpdated = now
        appState.deviceStore.errorMessage = "existing error"
        appState.deviceStore.warningMessage = "existing warning"
        controller.armPendingSettingsRestore(for: [device.id])
        let cached = controller.stateCacheByDeviceID
        let connectionState = controller.connectionState(for: device)
        let entries: [(String, @MainActor () async -> Void)] = [
            ("refreshDevices", { await controller.refreshDevices() }), ("pollDevicePresence", { await controller.pollDevicePresence() }), ("refreshState", { await controller.refreshState() }),
            (
                "refreshState(for:)",
                {
                    let refreshed = await controller.refreshState(for: device)
                    XCTAssertFalse(refreshed)
                }
            ), ("refreshAllDeviceStates", { await controller.refreshAllDeviceStates() }), ("refreshDeviceStates", { await controller.refreshDeviceStates(deviceIDs: [device.id]) }), ("refreshVisibleDeviceStates", { await controller.refreshVisibleDeviceStatesForCurrentRuntimeContext() }),
            ("refreshConnectionDiagnostics", { await controller.refreshConnectionDiagnostics(for: device) }), ("refreshDpiUpdateTransportStatuses", { await controller.refreshDpiUpdateTransportStatuses(for: [device]) }), ("refreshDpiFast", { await controller.refreshDpiFast() }),
            ("refreshDpiFast(for:)", { await controller.refreshDpiFast(for: device, now: now) }), ("probeUnavailableUSBReceivers", { await controller.probeUnavailableUSBReceivers(now: now) }), ("probeUSBReceiverRecovery", { await controller.probeUSBReceiverRecovery(for: device) }),
            ("restorePersistedSettingsIfNeeded", { await controller.restorePersistedSettingsIfNeeded(for: device) })
        ]
        for (name, entry) in entries {
            await entry()
            await entry()
            let counts = await backend.pollCounts()
            XCTAssertTrue(counts.isEmpty, name)
            XCTAssertEqual(controller.stateCacheByDeviceID, cached, name)
            XCTAssertEqual(appState.deviceStore.state, state, name)
            XCTAssertEqual(appState.deviceStore.lastUpdated, now, name)
            XCTAssertEqual(appState.deviceStore.errorMessage, "existing error", name)
            XCTAssertEqual(appState.deviceStore.warningMessage, "existing warning", name)
            XCTAssertEqual(controller.connectionState(for: device), connectionState, name)
            XCTAssertTrue(controller.refreshFailureCountByDeviceID.isEmpty, name)
            XCTAssertTrue(controller.stateRefreshSuppressedUntilByDeviceID.isEmpty, name)
            XCTAssertTrue(controller.usbTelemetryUnavailableBackoffDeviceIDs.isEmpty, name)
            XCTAssertTrue(controller.lastUSBReceiverRecoveryProbeAtByDeviceID.isEmpty, name)
            XCTAssertEqual(controller.pendingSettingsRestoreDeviceIDs, [device.id], name)
        }
    }

    @MainActor func testQueuedSelectionAndHydrationFollowOnsDoNotStartAfterDisplaySleep() async {
        let backend = RuntimePollingRecordingBackend()
        let appState = AppState(launchRole: .service, backend: backend, autoStart: false)
        let controller = appState.deviceController
        let device = backend.device
        _ = controller.applyDeviceList([device], source: "test")
        controller.scheduleSelectedDeviceButtonBindingHydration(device: device)
        controller.scheduleSelectedDeviceLightingHydration(device: device)
        controller.scheduleSelectedEditorHydration(device: device)
        appState.runtimeController.handleDisplayDidSleep()
        await controller.selectedRecoveryRefreshTask?.value
        await controller.selectedEditorHydrationTasksByDeviceID[device.id]?.value
        let counts = await backend.pollCounts()
        XCTAssertTrue(counts.isEmpty)
        XCTAssertTrue(controller.refreshFailureCountByDeviceID.isEmpty)
        XCTAssertTrue(controller.stateRefreshSuppressedUntilByDeviceID.isEmpty)
        XCTAssertNil(appState.deviceStore.errorMessage)
        XCTAssertNil(controller.selectedRecoveryRefreshTask)
        XCTAssertTrue(controller.selectedEditorHydrationTasksByDeviceID.isEmpty)
    }

    @MainActor func testDisplaySleepSuspendsUnavailableUSBReceiverProbesUntilWake() async throws {
        let device = makeRefactorTestDevice(id: "runtime-receiver-test", transport: .usb, serial: UUID().uuidString, onboardProfileCount: 1, profileID: .basiliskV3XHyperspeed)
        let state = makeRefactorTestState(device: device, telemetry: RefactorTestStateTelemetry(connection: "usb", batteryPercent: 80, dpiValues: [800, 1600, 3200], activeStage: 1))
        let backend = DeviceListUpdatingStubBackend(devices: [device], stateByDeviceID: [device.id: state])
        let appState = AppState(launchRole: .service, backend: backend, autoStart: false)
        let runtime = appState.runtimeController
        await appState.deviceController.refreshDevices()
        await backend.setTransientReadFailures(["USB device telemetry unavailable. Feature-report interface did not return usable responses."], for: device.id)
        _ = await appState.deviceController.refreshState(for: device)
        let now = Date()
        XCTAssertTrue(appState.deviceController.shouldProbeUSBReceiverRecovery(for: device, now: now))
        let beforeSleep = await backend.usbControlAvailabilityProbeCount(for: device.id)

        runtime.handleDisplayDidSleep()
        await runtime.pollRuntimeOnce(now: now.addingTimeInterval(120))
        let whileAsleep = await backend.usbControlAvailabilityProbeCount(for: device.id)
        XCTAssertEqual(whileAsleep, beforeSleep)

        runtime.handleDisplayDidWake(now: now)
        try await waitForAppStateCondition { await backend.usbControlAvailabilityProbeCount(for: device.id) > beforeSleep }
    }
}

/// Records runtime hardware requests while returning entirely synthetic device data.
private actor RuntimePollingRecordingBackend: DeviceBackend {
    nonisolated var usesRemoteServiceTransport: Bool { false }
    nonisolated let device: MouseDevice
    private var counts: [String: Int] = [:]
    private var shouldPausePresenceRead = false
    private var presenceReadContinuation: CheckedContinuation<Void, Never>?

    init() { device = makeRefactorTestDevice(id: "runtime-power-test", transport: .bluetooth, serial: UUID().uuidString, onboardProfileCount: 1, profileID: .basiliskV3XHyperspeed) }

    func listDevices() async throws -> [MouseDevice] {
        counts["presence", default: 0] += 1
        if shouldPausePresenceRead {
            shouldPausePresenceRead = false
            await withCheckedContinuation { presenceReadContinuation = $0 }
        }
        return [device]
    }

    func readState(device: MouseDevice) async throws -> MouseState {
        counts["state", default: 0] += 1
        return makeRefactorTestState(device: device, telemetry: RefactorTestStateTelemetry(connection: device.transport.rawValue, batteryPercent: 80, dpiValues: [800, 1600, 3200], activeStage: 1))
    }

    func readDpiStagesFast(device _: MouseDevice) async throws -> DpiFastSnapshot? {
        counts["dpi", default: 0] += 1
        return DpiFastSnapshot(active: 1, values: [800, 1600, 3200])
    }

    func usbControlAvailability(device _: MouseDevice) async throws -> USBControlAvailability {
        counts["receiver", default: 0] += 1
        return .unknown
    }

    func shouldUseFastDPIPolling(device _: MouseDevice) async -> Bool { true }

    func dpiUpdateTransportStatus(device _: MouseDevice) async -> DpiUpdateTransportStatus {
        counts["diagnostics", default: 0] += 1
        return .pollingFallback
    }

    func hidAccessStatus() async -> HIDAccessStatus { HIDAccessStatus(authorization: .granted, hostLabel: "Test", bundleIdentifier: nil, detail: nil) }

    func stateUpdates() async -> AsyncStream<BackendStateUpdate> { AsyncStream { $0.finish() } }

    func apply(device: MouseDevice, patch _: DevicePatch) async throws -> MouseState { try await readState(device: device) }

    func readLightingColor(device _: MouseDevice) async throws -> RGBPatch? {
        counts["lighting", default: 0] += 1
        return nil
    }

    func debugUSBReadButtonBinding(device _: MouseDevice, slot _: Int, profile _: Int) async throws -> [UInt8]? {
        counts["buttons", default: 0] += 1
        return nil
    }

    func pollCounts() -> [String: Int] { counts }

    func pauseNextPresenceRead() { shouldPausePresenceRead = true }

    func isPresenceReadPaused() -> Bool { presenceReadContinuation != nil }

    func resumePresenceRead() {
        presenceReadContinuation?.resume()
        presenceReadContinuation = nil
    }
}
