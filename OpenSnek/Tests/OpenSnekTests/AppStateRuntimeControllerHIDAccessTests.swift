import Foundation
import OpenSnekCore
import OpenSnekHardware
import XCTest

@testable import OpenSnek

/// Covers terminal Input Monitoring denial, explicit refresh re-arming, and system-wake permission checks.
final class AppStateRuntimeControllerHIDAccessTests: XCTestCase {
    @MainActor func testInputMonitoringDenialSuspendsPollingAndStatusRefreshRearmsAccess() async {
        let backend = HIDAccessRuntimeRecordingBackend()
        let appState = AppState(launchRole: .service, backend: backend, autoStart: false)
        let runtime = appState.runtimeController
        runtime.setBackendReady(true)
        await backend.setHIDAccessDenied(true)
        let now = Date()
        await runtime.pollRuntimeOnce(now: now)
        let deniedCounts = await backend.pollCounts()
        XCTAssertEqual(deniedCounts["presence"], 1)
        XCTAssertNil(deniedCounts["state"])
        XCTAssertTrue(appState.runtimeStore.hidAccessStatus.isDenied)
        XCTAssertEqual(appState.runtimeStore.hidAccessStatus.detail, PermissionSupport.hidAccessDeniedMessage)

        for offset in [10.0, 100.0, 1000.0] { await runtime.pollRuntimeOnce(now: now.addingTimeInterval(offset)) }
        await appState.deviceController.refreshDevices()
        await appState.deviceController.refreshState()
        await appState.deviceController.refreshDpiFast()
        let quietCounts = await backend.pollCounts()
        XCTAssertEqual(quietCounts, deniedCounts)

        await runtime.refreshHIDAccessStatus()
        await runtime.pollRuntimeOnce(now: now.addingTimeInterval(2000))
        let unchangedStatusCounts = await backend.pollCounts()
        XCTAssertEqual(unchangedStatusCounts, deniedCounts)

        await backend.setHIDAccessDenied(false)
        // Granting alone does not let a timer re-arm hardware access.
        await runtime.pollRuntimeOnce(now: now.addingTimeInterval(3000))
        let unrefreshedCounts = await backend.pollCounts()
        XCTAssertEqual(unrefreshedCounts, deniedCounts)
        await runtime.refreshHIDAccessStatus()
        XCTAssertFalse(runtime.isHardwarePollingSuspended)
        await runtime.pollRuntimeOnce(now: now)
        let resumedCounts = await backend.pollCounts()
        XCTAssertEqual(resumedCounts["presence"], 2)
        XCTAssertGreaterThan(resumedCounts["state", default: 0], 0)
    }

    @MainActor func testSystemWakeRefreshesCachedInputMonitoringDenialForGrantedAndDeniedOutcomes() async throws {
        for granted in [true, false] {
            let backend = HIDAccessRuntimeRecordingBackend()
            let appState = AppState(launchRole: .service, backend: backend, autoStart: false)
            let runtime = appState.runtimeController
            runtime.setBackendReady(true)
            let now = Date()
            await backend.setHIDAccessDenied(true)
            await runtime.refreshHIDAccessStatus()
            XCTAssertTrue(runtime.isHardwarePollingSuspended)

            runtime.handleSystemWillSleep(now: now)
            await backend.setHIDAccessDenied(!granted)
            await backend.pauseNextHIDAccessStatusRead()

            runtime.handleSystemDidWake(now: now)
            try await waitForAppStateCondition { await backend.isHIDAccessStatusReadPaused() }
            XCTAssertTrue(runtime.isHardwarePollingSuspended)
            await runtime.pollRuntimeOnce(now: now.addingTimeInterval(200))
            let refreshingCounts = await backend.pollCounts()
            XCTAssertTrue(refreshingCounts.isEmpty)
            await backend.resumeHIDAccessStatusRead()
            try await waitForAppStateCondition { await backend.hidAccessStatusReadCount() == 2 }

            if granted {
                try await waitForAppStateCondition { await backend.pollCounts()["state", default: 0] > 0 }
                XCTAssertFalse(runtime.isHardwarePollingSuspended)
                XCTAssertEqual(appState.runtimeStore.hidAccessStatus.authorization, .granted)
                XCTAssertNil(appState.deviceStore.errorMessage)
            } else {
                XCTAssertTrue(runtime.isHardwarePollingSuspended)
                XCTAssertEqual(appState.deviceStore.errorMessage, PermissionSupport.hidAccessDeniedMessage)
                // A later grant, duplicate wake signals and timer ticks cannot re-arm denial.
                await backend.setHIDAccessDenied(false)
                runtime.handleSystemDidWake(now: now)
                for offset in [300.0, 3000.0] { await runtime.pollRuntimeOnce(now: now.addingTimeInterval(offset)) }
                let deniedCounts = await backend.pollCounts()
                let deniedStatusReads = await backend.hidAccessStatusReadCount()
                XCTAssertTrue(deniedCounts.isEmpty)
                XCTAssertEqual(deniedStatusReads, 2)
                XCTAssertTrue(runtime.isHardwarePollingSuspended)
            }
            runtime.tearDown()
        }
    }

    @MainActor func testInputMonitoringStateReadDenialDoesNotScheduleFailureBackoff() async {
        let backend = HIDAccessRuntimeRecordingBackend()
        let appState = AppState(launchRole: .service, backend: backend, autoStart: false)
        appState.runtimeController.setBackendReady(true)
        await appState.deviceController.refreshDevices()
        let device = appState.deviceStore.devices[0]
        await backend.setHIDAccessDenied(true)
        _ = await appState.deviceController.refreshState(for: device)
        let deniedCounts = await backend.pollCounts()
        XCTAssertTrue(appState.runtimeStore.hidAccessStatus.isDenied)
        XCTAssertNil(appState.deviceController.stateRefreshSuppressedUntilByDeviceID[device.id])
        XCTAssertEqual(appState.deviceController.refreshFailureCountByDeviceID[device.id], 0)
        _ = await appState.deviceController.refreshState(for: device)
        let quietCounts = await backend.pollCounts()
        XCTAssertEqual(quietCounts, deniedCounts)
        await backend.setHIDAccessDenied(false)
        await appState.runtimeController.refreshHIDAccessStatus()
        _ = await appState.deviceController.refreshState(for: device)
        let resumedCounts = await backend.pollCounts()
        XCTAssertEqual(resumedCounts["state", default: 0], deniedCounts["state", default: 0] + 1)
    }

    @MainActor func testServicePermissionStatusSubscriptionRearmsAfterAnotherRuntimeRefreshesGrant() async {
        let backend = HIDAccessRuntimeRecordingBackend()
        let service = AppState(launchRole: .service, backend: backend, autoStart: false)
        let app = AppState(launchRole: .app, backend: backend, autoStart: false)
        service.runtimeController.setBackendReady(true)
        app.runtimeController.setBackendReady(true)
        await service.runtimeController.ensureBackendStateUpdatesStarted()
        await app.runtimeController.ensureBackendStateUpdatesStarted()
        await backend.setHIDAccessDenied(true)
        await service.runtimeController.refreshHIDAccessStatus()
        for _ in 0..<1000 {
            if app.runtimeStore.hidAccessStatus.isDenied { break }
            await Task.yield()
        }
        XCTAssertTrue(app.runtimeStore.hidAccessStatus.isDenied)
        XCTAssertTrue(service.runtimeController.isHardwarePollingSuspended)

        await backend.setHIDAccessDenied(false)
        // The UI observes the grant, while the service must resume from the subscription.
        await app.runtimeController.refreshHIDAccessStatus()
        for _ in 0..<1000 {
            if !service.runtimeStore.hidAccessStatus.isDenied { break }
            await Task.yield()
        }
        XCTAssertEqual(service.runtimeStore.hidAccessStatus.authorization, .granted)
        XCTAssertFalse(service.runtimeController.isHardwarePollingSuspended)
        XCTAssertNil(service.deviceStore.errorMessage)
        await service.runtimeController.pollRuntimeOnce()
        let counts = await backend.pollCounts()
        XCTAssertEqual(counts["presence"], 1)
        XCTAssertGreaterThan(counts["state", default: 0], 0)
        service.runtimeController.tearDown()
        app.runtimeController.tearDown()
    }

    @MainActor func testIdenticalPermissionStatusDoesNotChurnPresentationOrResetPollingDeadlines() async {
        let backend = HIDAccessRuntimeRecordingBackend()
        let appState = AppState(launchRole: .service, backend: backend, autoStart: false)
        let runtime = appState.runtimeController
        runtime.setBackendReady(true)
        let denied = HIDAccessStatus(authorization: .denied, hostLabel: "Test Host", bundleIdentifier: nil, detail: nil)
        XCTAssertTrue(runtime.applyHIDAccessStatus(denied))
        appState.deviceStore.errorMessage = "Preserved diagnostic"
        XCTAssertFalse(runtime.applyHIDAccessStatus(denied))
        XCTAssertEqual(appState.deviceStore.errorMessage, "Preserved diagnostic")
        let granted = HIDAccessStatus(authorization: .granted, hostLabel: "Test Host", bundleIdentifier: nil, detail: nil)
        XCTAssertTrue(runtime.applyHIDAccessStatus(granted))
        let now = Date()
        await runtime.pollRuntimeOnce(now: now)
        let counts = await backend.pollCounts()
        XCTAssertFalse(runtime.applyHIDAccessStatus(granted))
        await runtime.pollRuntimeOnce(now: now)
        let unchangedCounts = await backend.pollCounts()
        XCTAssertEqual(unchangedCounts["presence"], counts["presence"])
    }
}

/// Records runtime hardware polling calls and simulates terminal HID permission denial.
private actor HIDAccessRuntimeRecordingBackend: DeviceBackend {
    nonisolated var usesRemoteServiceTransport: Bool { false }
    nonisolated let device: MouseDevice
    private var counts: [String: Int] = [:]
    private var hidAccessDenied = false
    private var lastPublishedHIDAccessStatus: HIDAccessStatus?
    private let stateUpdatesStream = BroadcastStream<BackendStateUpdate>()
    private var statusReadCount = 0
    private var shouldPauseHIDAccessStatusRead = false
    private var hidAccessStatusReadContinuation: CheckedContinuation<Void, Never>?

    init() { device = makeRefactorTestDevice(id: "runtime-hid-access-test", transport: .bluetooth, serial: UUID().uuidString, onboardProfileCount: 1, profileID: .basiliskV3XHyperspeed) }

    func listDevices() async throws -> [MouseDevice] {
        counts["presence", default: 0] += 1
        if hidAccessDenied { throw BridgeError.commandFailed(PermissionSupport.hidAccessDeniedMessage) }
        return [device]
    }

    func readState(device: MouseDevice) async throws -> MouseState {
        counts["state", default: 0] += 1
        if hidAccessDenied { throw BridgeError.commandFailed(PermissionSupport.hidAccessDeniedMessage) }
        return makeRefactorTestState(device: device, telemetry: RefactorTestStateTelemetry(connection: device.transport.rawValue, batteryPercent: 80, dpiValues: [800, 1600, 3200], activeStage: 1))
    }

    func readDpiStagesFast(device _: MouseDevice) async throws -> DpiFastSnapshot? {
        counts["fastDpi", default: 0] += 1
        if hidAccessDenied { throw BridgeError.commandFailed(PermissionSupport.hidAccessDeniedMessage) }
        return DpiFastSnapshot(active: 1, values: [800, 1600, 3200])
    }

    func shouldUseFastDPIPolling(device _: MouseDevice) async -> Bool { true }

    func dpiUpdateTransportStatus(device _: MouseDevice) async -> DpiUpdateTransportStatus {
        counts["diagnostics", default: 0] += 1
        return .pollingFallback
    }

    func hidAccessStatus() async -> HIDAccessStatus {
        if shouldPauseHIDAccessStatusRead {
            shouldPauseHIDAccessStatusRead = false
            await withCheckedContinuation { hidAccessStatusReadContinuation = $0 }
        }
        statusReadCount += 1
        let status = HIDAccessStatus(authorization: hidAccessDenied ? .denied : .granted, hostLabel: "Test Host", bundleIdentifier: nil, detail: nil)
        if lastPublishedHIDAccessStatus != status {
            lastPublishedHIDAccessStatus = status
            stateUpdatesStream.yield(.hidAccessStatus(status))
        }
        return status
    }

    func hidAccessStatusReadCount() -> Int { statusReadCount }

    func pauseNextHIDAccessStatusRead() { shouldPauseHIDAccessStatusRead = true }

    func isHIDAccessStatusReadPaused() -> Bool { hidAccessStatusReadContinuation != nil }

    func resumeHIDAccessStatusRead() {
        hidAccessStatusReadContinuation?.resume()
        hidAccessStatusReadContinuation = nil
    }

    func setHIDAccessDenied(_ denied: Bool) { hidAccessDenied = denied }

    func stateUpdates() async -> AsyncStream<BackendStateUpdate> { stateUpdatesStream.makeStream() }

    func apply(device: MouseDevice, patch _: DevicePatch) async throws -> MouseState { try await readState(device: device) }

    func readLightingColor(device _: MouseDevice) async throws -> RGBPatch? { nil }

    func debugUSBReadButtonBinding(device _: MouseDevice, slot _: Int, profile _: Int) async throws -> [UInt8]? { nil }

    func pollCounts() -> [String: Int] { counts }
}
