import Foundation
import XCTest
import OpenSnekCore
import OpenSnekHardware
@testable import OpenSnek

/// Exercises display-sleep lighting transitions without hardware or workspace notifications.
final class SoftwareLightingDisplaySleepTests: XCTestCase {
    func testDisplaySleepFreezesPhaseAndRetainsRunAndLastWrittenFrame() async throws {
        let clock = LightingTestUptime()
        let power = DisplaySleepState(uptime: { clock.now() })
        let writer = DisplaySleepFrameWriter()
        let engine = SoftwareLightingEngine(frameWriter: writer, displaySleepState: power)
        let device = displaySleepLightingDevice()
        let request = SoftwareLightingEffectRequest(presetID: .scrollingRainbow, framesPerSecond: 30)
        let running = try await engine.start(device: device, request: request)
        try await Self.waitUntil { await writer.frames().count == 1 }
        clock.advance(0.5)
        try await Self.waitUntil { await writer.frames().count == 2 }

        power.setAsleep(true)
        power.setAsleep(true)
        clock.advance(100)
        try await Task.sleep(nanoseconds: 100_000_000)
        let asleepFrames = await writer.frames()
        let asleepStatus = await engine.status(deviceID: device.id)
        XCTAssertEqual(asleepFrames.count, 2)
        XCTAssertEqual(asleepStatus, running)
        let unnecessaryResume = try await engine.resumeIfNeeded(device: device)
        XCTAssertNil(unnecessaryResume)

        power.setAsleep(false)
        power.setAsleep(false)
        try await Task.sleep(nanoseconds: 100_000_000)
        let unchangedFrames = await writer.frames()
        let awakeStatus = await engine.status(deviceID: device.id)
        // No clear frame, status publication or generation restart on wake; the unchanged
        // frozen frame is still deduplicated by the same running loop.
        XCTAssertEqual(unchangedFrames, asleepFrames)
        XCTAssertEqual(awakeStatus, running)
        clock.advance(0.1)
        try await Self.waitUntil { await writer.frames().count == 3 }
        let resumedFrames = await writer.frames()
        let expected = SoftwareLightingRenderer.render(request: request, layout: try XCTUnwrap(device.softwareLightingFrameLayout), elapsedTime: 0.6)
        XCTAssertEqual(resumedFrames.last, expected)
        await engine.stopAll()
    }

    func testStartReplaceAndStopAllWhileAsleepLeaveNoFramesOnWake() async throws {
        let power = DisplaySleepState()
        power.setAsleep(true)
        let writer = DisplaySleepFrameWriter()
        let engine = SoftwareLightingEngine(frameWriter: writer, displaySleepState: power)
        let first = displaySleepLightingDevice()
        let second = displaySleepLightingDevice(id: "second")
        _ = try await engine.start(device: first, request: SoftwareLightingEffectRequest(presetID: .batteryMeter))
        try await Task.sleep(nanoseconds: 80_000_000)
        let initialBatteryFrames = await writer.frames()
        XCTAssertTrue(initialBatteryFrames.isEmpty, "Even the battery meter's initial clear must wait for wake")
        _ = try await engine.start(device: first, request: SoftwareLightingEffectRequest(presetID: .flame))
        _ = try await engine.start(device: second, request: SoftwareLightingEffectRequest(presetID: .flame))
        try await Task.sleep(nanoseconds: 80_000_000)
        let beforeStop = await writer.frames()
        XCTAssertTrue(beforeStop.isEmpty)
        let stopped = await engine.stopAll()
        XCTAssertEqual(stopped.count, 2)
        XCTAssertTrue(stopped.allSatisfy { $0.state == .stopped })
        power.setAsleep(false)
        try await Task.sleep(nanoseconds: 80_000_000)
        let afterWake = await writer.frames()
        XCTAssertTrue(afterWake.isEmpty)
    }

    func testDisconnectWhileAsleepStillSuspendsAndRecoversOnWake() async throws {
        let power = DisplaySleepState()
        let writer = DisplaySleepFrameWriter()
        let engine = SoftwareLightingEngine(frameWriter: writer, displaySleepState: power)
        let device = displaySleepLightingDevice()
        _ = try await engine.start(device: device, request: SoftwareLightingEffectRequest(presetID: .flame))
        try await Self.waitUntil { await writer.frames().count > 0 }
        power.setAsleep(true)
        await writer.setUnavailable(true)
        let countBeforeSleep = await writer.frames().count
        try await Task.sleep(nanoseconds: 80_000_000)
        let whileAsleep = await writer.frames().count
        XCTAssertEqual(whileAsleep, countBeforeSleep)
        power.setAsleep(false)
        try await Self.waitUntil { await engine.status(deviceID: device.id)?.state == .suspended }
        await writer.setUnavailable(false)
        let recovered = try await engine.resumeIfNeeded(device: device)
        XCTAssertEqual(recovered?.state, .running)
        try await Self.waitUntil { await writer.frames().count > countBeforeSleep }
        await engine.stopAll()
    }

    @MainActor func testRuntimeInjectedStatePausesPeriodicHeartbeatAndFramesWithoutRestart() async throws {
        let writer = DisplaySleepFrameWriter()
        let probes = DisplaySleepLightingOperations()
        let engine = SoftwareLightingEngine(frameWriter: writer)
        let backend = makeBackend(engine: engine, operations: probes)
        let device = displaySleepLightingDevice()
        await backend.updateCachedDevices([device], updatedAt: Date(), publishUpdate: false)
        let appState = AppState(launchRole: .service, backend: backend, autoStart: false)
        let runtime = appState.runtimeController
        await runtime.restartBackendStateUpdates()
        _ = try await backend.startSoftwareLighting(device: device, request: SoftwareLightingEffectRequest(presetID: .flame))
        try await Self.waitUntil { await probes.readCount() >= 2 }
        let running = await engine.status(deviceID: device.id)
        runtime.handleDisplayDidSleep()
        let readsBeforeSleep = await probes.readCount()
        let framesBeforeSleep = await writer.frames().count
        try await Task.sleep(nanoseconds: 150_000_000)
        let asleepReads = await probes.readCount()
        let asleepFrames = await writer.frames().count
        XCTAssertEqual(asleepReads, readsBeforeSleep)
        XCTAssertEqual(asleepFrames, framesBeforeSleep)

        // Isolate the lighting actors from discovery and device polling. Waking the screen
        // alone must leave both the heartbeat and the frame writer paused until permission returns.
        runtime.displaySleepState.setAsleep(false)
        try await Task.sleep(for: .milliseconds(150))
        let pendingReads = await probes.readCount()
        let pendingFrames = await writer.frames().count
        XCTAssertEqual(pendingReads, readsBeforeSleep)
        XCTAssertEqual(pendingFrames, framesBeforeSleep)
        runtime.applyHIDAccessStatus(HIDAccessStatus(authorization: .granted, hostLabel: "Test", bundleIdentifier: nil, detail: nil))
        try await Self.waitUntil { await probes.readCount() > readsBeforeSleep }
        try await Self.waitUntil { await writer.frames().count > framesBeforeSleep }
        let afterWake = await engine.status(deviceID: device.id)
        XCTAssertEqual(afterWake, running)
        let restores = await probes.restoreCount()
        XCTAssertEqual(restores, 0)

        runtime.handleDisplayDidSleep()
        _ = await backend.stopAllSoftwareLighting()
        let readsAtStop = await probes.readCount()
        let framesAtStop = await writer.frames().count
        runtime.displaySleepState.setAsleep(false)
        try await Task.sleep(nanoseconds: 120_000_000)
        let readsAfterStop = await probes.readCount()
        let framesAfterStop = await writer.frames().count
        XCTAssertEqual(readsAfterStop, readsAtStop)
        XCTAssertEqual(framesAfterStop, framesAtStop)
        runtime.tearDown()
    }

    func testStopCompletesOnboardRestoreWhenDisplaySleepsAfterProfileRead() async throws {
        let power = DisplaySleepState()
        let operations = DisplaySleepLightingOperations(power: power, sleepAfter: .read)
        let writer = DisplaySleepFrameWriter()
        let backend = makeBackend(engine: SoftwareLightingEngine(frameWriter: writer), operations: operations)
        await backend.setDisplaySleepState(power)
        let device = displaySleepLightingDevice()
        _ = try await backend.startSoftwareLighting(device: device, request: SoftwareLightingEffectRequest(presetID: .flame))

        let stopped = await backend.stopSoftwareLighting(device: device)

        XCTAssertEqual(stopped?.state, .stopped)
        XCTAssertTrue(power.snapshot().isAsleep)
        let phases = await operations.restorePhases()
        let mutation = await operations.restoredMutation()
        XCTAssertEqual(phases, [.refresh, .read, .update, .activate])
        XCTAssertEqual(mutation, OnboardProfileMutation(brightnessByLEDID: [4: 96], staticColorByLEDID: [4: RGBPatch(r: 12, g: 34, b: 56)]))
    }

    func testStopCompletesOnboardRestoreWhenDisplaySleepsAfterActiveProfileRefresh() async throws {
        let power = DisplaySleepState()
        let operations = DisplaySleepLightingOperations(power: power, sleepAfter: .refresh)
        let backend = makeBackend(engine: SoftwareLightingEngine(frameWriter: DisplaySleepFrameWriter()), operations: operations)
        await backend.setDisplaySleepState(power)
        let device = displaySleepLightingDevice()
        _ = try await backend.startSoftwareLighting(device: device, request: SoftwareLightingEffectRequest(presetID: .flame))

        let stopped = await backend.stopSoftwareLighting(device: device)

        XCTAssertEqual(stopped?.state, .stopped)
        XCTAssertTrue(power.snapshot().isAsleep)
        let phases = await operations.restorePhases()
        XCTAssertEqual(phases, [.refresh, .read, .update, .activate])
    }

    func testStopCompletesOnboardRestoreWhenDisplaySleepsAfterProfileUpdate() async throws {
        let power = DisplaySleepState()
        let operations = DisplaySleepLightingOperations(power: power, sleepAfter: .update)
        let backend = makeBackend(engine: SoftwareLightingEngine(frameWriter: DisplaySleepFrameWriter()), operations: operations)
        await backend.setDisplaySleepState(power)
        let device = displaySleepLightingDevice()
        _ = try await backend.startSoftwareLighting(device: device, request: SoftwareLightingEffectRequest(presetID: .flame))

        let stopped = await backend.stopSoftwareLighting(device: device)

        XCTAssertEqual(stopped?.state, .stopped)
        XCTAssertTrue(power.snapshot().isAsleep)
        let phases = await operations.restorePhases()
        XCTAssertEqual(phases, [.refresh, .read, .update, .activate])
    }

    func testAwakeStopRestoresOnboardLighting() async throws {
        let operations = DisplaySleepLightingOperations()
        let backend = makeBackend(engine: SoftwareLightingEngine(frameWriter: DisplaySleepFrameWriter()), operations: operations)
        let device = displaySleepLightingDevice()
        _ = try await backend.startSoftwareLighting(device: device, request: SoftwareLightingEffectRequest(presetID: .flame))

        let stopped = await backend.stopSoftwareLighting(device: device)

        XCTAssertEqual(stopped?.state, .stopped)
        let phases = await operations.restorePhases()
        let mutation = await operations.restoredMutation()
        XCTAssertEqual(phases, [.refresh, .read, .update, .activate])
        XCTAssertEqual(mutation, OnboardProfileMutation(brightnessByLEDID: [4: 96], staticColorByLEDID: [4: RGBPatch(r: 12, g: 34, b: 56)]))
    }

    func testRestoreFailuresWhileFallingAsleepAreLoggedWithoutRetries() async throws {
        let previousLogLevel = AppLog.currentLevel
        AppLog.currentLevel = .warning
        defer { AppLog.currentLevel = previousLogLevel }
        let allPhases: [LightingRestorePhase] = [.refresh, .read, .update, .activate]
        for (index, failurePhase) in allPhases.enumerated() {
            let power = DisplaySleepState()
            let operations = DisplaySleepLightingOperations(power: power, sleepAfter: .refresh, failureAt: failurePhase)
            let backend = makeBackend(engine: SoftwareLightingEngine(frameWriter: DisplaySleepFrameWriter()), operations: operations)
            await backend.setDisplaySleepState(power)
            let device = displaySleepLightingDevice(id: "restore-failure-\(UUID().uuidString)")
            _ = try await backend.startSoftwareLighting(device: device, request: SoftwareLightingEffectRequest(presetID: .flame))

            let stopped = await backend.stopSoftwareLighting(device: device)

            XCTAssertEqual(stopped?.state, .stopped)
            XCTAssertTrue(power.snapshot().isAsleep)
            let phases = await operations.restorePhases()
            XCTAssertEqual(phases, Array(allPhases.prefix(index + 1)))
            let message = failurePhase == .refresh ? "active-profile refresh failed" : "onboard restore failed"
            try await Self.waitUntil {
                let log = try String(contentsOfFile: AppLog.path, encoding: .utf8)
                return log.split(separator: "\n").contains { line in line.contains("[WARN] [Backend] software lighting stop \(message) device=\(device.id)") && line.contains("Injected onboard restore failure") }
            }
            power.setAsleep(false)
            try await Task.sleep(nanoseconds: 80_000_000)
            let phasesAfterWake = await operations.restorePhases()
            XCTAssertEqual(phasesAfterWake, phases, "A failed command must not retry on wake")
        }
    }

    func testStopWhileAsleepSkipsRestoreForActiveUSBRunAndBluetoothDevice() async throws {
        let power = DisplaySleepState()
        let writer = DisplaySleepFrameWriter()
        let operations = DisplaySleepLightingOperations()
        let engine = SoftwareLightingEngine(frameWriter: writer)
        let backend = makeBackend(engine: engine, operations: operations)
        await backend.setDisplaySleepState(power)
        let usb = displaySleepLightingDevice()
        let bluetooth = displaySleepLightingDevice(id: "bluetooth", transport: .bluetooth)
        _ = try await backend.startSoftwareLighting(device: usb, request: SoftwareLightingEffectRequest(presetID: .flame))
        try await Self.waitUntil { await writer.frames().count > 0 }
        power.setAsleep(true)
        for device in [usb, bluetooth] {
            let stopped = await backend.stopSoftwareLighting(device: device)
            XCTAssertEqual(stopped?.state, .stopped)
        }
        // Non-user cancellation uses the same stop paths and must not restore either.
        _ = try await backend.startSoftwareLighting(device: usb, request: SoftwareLightingEffectRequest(presetID: .flame))
        let cancelled = await backend.stopSoftwareLighting(deviceID: usb.id)
        XCTAssertEqual(cancelled?.state, .stopped)
        _ = try await backend.startSoftwareLighting(device: usb, request: SoftwareLightingEffectRequest(presetID: .flame))
        let cancelledAll = await backend.stopAllSoftwareLighting()
        XCTAssertEqual(cancelledAll.map(\.state), [.stopped])
        let framesAtStop = await writer.frames()
        let phasesAsleep = await operations.restorePhases()
        XCTAssertTrue(phasesAsleep.isEmpty, "Already-asleep stops and cancellations must not read or write profiles")
        power.setAsleep(false)
        try await Task.sleep(nanoseconds: 80_000_000)
        let phasesAfterWake = await operations.restorePhases()
        let framesAfterWake = await writer.frames()
        XCTAssertTrue(phasesAfterWake.isEmpty)
        XCTAssertEqual(framesAfterWake, framesAtStop)
        _ = await backend.stopSoftwareLighting(device: usb)
        let awakeRestores = await operations.restoreCount()
        XCTAssertEqual(awakeRestores, 1, "The hardware operations seam must be live while awake")
    }

    func testDeviceListDisconnectDuringSleepRecoversThroughExistingBackendPath() async throws {
        let power = DisplaySleepState()
        let writer = DisplaySleepFrameWriter()
        let engine = SoftwareLightingEngine(frameWriter: writer)
        let operations = DisplaySleepLightingOperations()
        let backend = makeBackend(engine: engine, operations: operations)
        let device = displaySleepLightingDevice()
        await backend.setDisplaySleepState(power)
        await backend.updateCachedDevices([device], updatedAt: Date(), publishUpdate: false)
        _ = try await backend.startSoftwareLighting(device: device, request: SoftwareLightingEffectRequest(presetID: .flame))
        try await Self.waitUntil { await writer.frames().count > 0 }
        power.setAsleep(true)
        await backend.updateCachedDevices([], updatedAt: Date(), publishUpdate: false)
        try await Self.waitUntil { await engine.status(deviceID: device.id)?.state == .suspended }
        let framesAtDisconnect = await writer.frames().count
        await backend.updateCachedDevices([device], updatedAt: Date(), publishUpdate: false)
        try await Self.waitUntil { await engine.status(deviceID: device.id)?.state == .running }
        try await Task.sleep(nanoseconds: 80_000_000)
        let framesWhileAsleep = await writer.frames().count
        XCTAssertEqual(framesWhileAsleep, framesAtDisconnect)
        power.setAsleep(false)
        try await Self.waitUntil { await writer.frames().count > framesAtDisconnect }
        _ = await backend.stopAllSoftwareLighting()
        let restores = await operations.restoreCount()
        XCTAssertEqual(restores, 0)
    }

    func testBluetoothSoftwareLightingRemainsUnsupported() async throws {
        let writer = DisplaySleepFrameWriter()
        let engine = SoftwareLightingEngine(frameWriter: writer)
        do {
            _ = try await engine.start(device: displaySleepLightingDevice(transport: .bluetooth), request: SoftwareLightingEffectRequest(presetID: .flame))
            XCTFail("Bluetooth software lighting must not be enabled")
        } catch SoftwareLightingEngineError.unsupportedDevice {
            let frames = await writer.frames()
            XCTAssertTrue(frames.isEmpty)
        }
    }

    func testSameIDUSBReplugDuringDisplaySleepRestoresUnchangedFrame() async throws {
        let device = displaySleepLightingDevice()
        let writer = DisplaySleepFrameWriter()
        let probes = DisplaySleepLightingOperations()
        let power = DisplaySleepState()
        let engine = SoftwareLightingEngine(frameWriter: writer, displaySleepState: power)
        let backend = LocalBridgeBackend(client: BridgeClient(startHIDMonitoring: false), softwareLightingEngine: engine, softwareLightingUSBHeartbeatInterval: 0.03, softwareLightingUSBHeartbeatRead: { _ in await probes.read() }, discoverDevices: { [device] })
        await backend.setDisplaySleepState(power)
        _ = try await backend.listDevices()
        let request = SoftwareLightingEffectRequest(presetID: .scrollingRainbow, palette: [RGBPatch(r: 255, g: 0, b: 0)])
        _ = try await backend.startSoftwareLighting(device: device, request: request)
        try await Self.waitUntil { await probes.readCount() >= 3 }
        let before = await writer.frames()
        XCTAssertFalse(before.isEmpty)
        power.setAsleep(true)
        for change in [HIDDevicePresenceChangeKind.disconnected, .connected] { await backend.handleDevicePresenceEvent(HIDDevicePresenceEvent(deviceID: device.id, vendorID: device.vendor_id, productID: device.product_id, locationID: 1, transport: .usb, change: change, observedAt: Date())) }
        let sleepingFrames = await writer.frames()
        XCTAssertEqual(sleepingFrames, before)
        power.setAsleep(false)
        _ = try await backend.listDevices()
        let wakeReads = await probes.readCount()
        try await Self.waitUntil { await probes.readCount() >= wakeReads + 4 }
        let after = await writer.frames()
        XCTAssertEqual(Array(after.dropFirst(before.count)), Array(before.suffix(1)), "A reconnected device needs the same frame once even when its ID and color do not change")
        _ = await backend.stopAllSoftwareLighting()
    }

    private func makeBackend(engine: SoftwareLightingEngine, operations: DisplaySleepLightingOperations) -> LocalBridgeBackend {
        LocalBridgeBackend(client: BridgeClient(startHIDMonitoring: false), softwareLightingEngine: engine, softwareLightingUSBHeartbeatInterval: 0.03, softwareLightingUSBHeartbeatRead: { _ in await operations.read() }, softwareLightingOnboardProfileAccess: operations)
    }

    private static func waitUntil(_ condition: @escaping @Sendable () async throws -> Bool) async throws {
        let deadline = Date().addingTimeInterval(1)
        while Date() < deadline {
            if try await condition() { return }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTFail("Timed out waiting for lighting operation")
    }
}

/// Supplies a manually advanced monotonic clock for phase assertions.
private final class LightingTestUptime: @unchecked Sendable {
    private let lock = NSLock()
    private var value: TimeInterval = 100

    func now() -> TimeInterval {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func advance(_ interval: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        value += interval
    }
}

/// Records frame writes and simulates an unavailable device without a bridge exchange.
private actor DisplaySleepFrameWriter: SoftwareLightingFrameWriting {
    private var recordedFrames: [USBLightingFramePatch] = []
    private var unavailable = false

    func writeSoftwareLightingFrame(device _: MouseDevice, frame: USBLightingFramePatch) async throws {
        if unavailable { throw SoftwareLightingFrameWriteFailure.deviceUnavailable("Device not available") }
        recordedFrames.append(frame)
    }

    func setUnavailable(_ value: Bool) { unavailable = value }
    func frames() -> [USBLightingFramePatch] { recordedFrames }
}

/// Identifies the hardware boundaries at which a display transition can occur.
private enum LightingRestorePhase { case refresh, read, update, activate }

/// Supplies a genuine operation error, not a sleep-related early return.
private enum LightingRestoreFailure: LocalizedError {
    case commandRejected

    var errorDescription: String? { "Injected onboard restore failure" }
}

/// Simulates profile hardware while retaining the backend's real restoration orchestration.
private actor DisplaySleepLightingOperations: SoftwareLightingOnboardProfileAccess {
    private var reads = 0
    private var phases: [LightingRestorePhase] = []
    private var mutation: OnboardProfileMutation?
    private let power: DisplaySleepState?
    private let sleepAfter: LightingRestorePhase?
    private let failureAt: LightingRestorePhase?
    private let snapshot = OnboardProfileSnapshot(profileID: 2, metadata: OnboardProfileMetadata(name: "Onboard"), brightnessByLEDID: [4: 96], staticColorByLEDID: [4: RGBPatch(r: 12, g: 34, b: 56)])

    init(power: DisplaySleepState? = nil, sleepAfter: LightingRestorePhase? = nil, failureAt: LightingRestorePhase? = nil) {
        self.power = power
        self.sleepAfter = sleepAfter
        self.failureAt = failureAt
    }

    func refreshActiveOnboardProfile(device: MouseDevice) throws -> MouseState {
        try record(.refresh)
        return state(device: device)
    }

    func readOnboardProfileCore(device _: MouseDevice, profileID: Int) throws -> OnboardProfileSnapshot {
        XCTAssertEqual(profileID, 2)
        try record(.read)
        return snapshot
    }

    func updateOnboardProfile(device _: MouseDevice, profileID: Int, mutation: OnboardProfileMutation) throws -> OnboardProfileSnapshot {
        XCTAssertEqual(profileID, 2)
        try record(.update)
        self.mutation = mutation
        return snapshot
    }

    func activateOnboardProfile(device: MouseDevice, profileID: Int) throws -> MouseState {
        XCTAssertEqual(profileID, 2)
        try record(.activate)
        return state(device: device)
    }

    private func record(_ phase: LightingRestorePhase) throws {
        phases.append(phase)
        if phase == sleepAfter { power?.setAsleep(true) }
        if phase == failureAt { throw LightingRestoreFailure.commandRejected }
    }

    private func state(device: MouseDevice) -> MouseState {
        MouseState(
            device: DeviceSummary(id: device.id, product_name: device.product_name, serial: device.serial, transport: device.transport, firmware: device.firmware), connection: "usb", battery_percent: nil, charging: nil, dpi: nil, dpi_stages: DpiStages(active_stage: nil, values: nil), poll_rate: nil,
            device_mode: nil, active_onboard_profile: 2, onboard_profile_count: 5, led_value: 96, capabilities: Capabilities(dpi_stages: true, poll_rate: true, button_remap: true, lighting: true))
    }

    func read() -> USBControlAvailability {
        reads += 1
        return .receiverPresentMouseReachable
    }

    func readCount() -> Int { reads }
    func restoreCount() -> Int { phases.filter { $0 == .activate }.count }
    func restorePhases() -> [LightingRestorePhase] { phases }
    func restoredMutation() -> OnboardProfileMutation? { mutation }
}

private func displaySleepLightingDevice(id: String = "display-sleep-lighting", transport: DeviceTransportKind = .usb) -> MouseDevice {
    MouseDevice(id: id, vendor_id: 0x1532, product_id: 0x00AB, product_name: "Basilisk V3 Pro", transport: transport, path_b64: "", serial: id, firmware: "1.0", location_id: 1, profile_id: .basiliskV3Pro, supports_advanced_lighting_effects: true, onboard_profile_count: 5)
}
