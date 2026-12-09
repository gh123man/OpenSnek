import Foundation
import Network
import OpenSnekCore
import OpenSnekHardware

/// Provides the hardware operations for restoring onboard lighting after a software effect.
protocol SoftwareLightingOnboardProfileAccess: Sendable {
    func refreshActiveOnboardProfile(device: MouseDevice) async throws -> MouseState
    func readOnboardProfileCore(device: MouseDevice, profileID: Int) async throws -> OnboardProfileSnapshot
    func updateOnboardProfile(device: MouseDevice, profileID: Int, mutation: OnboardProfileMutation) async throws -> OnboardProfileSnapshot
    func activateOnboardProfile(device: MouseDevice, profileID: Int) async throws -> MouseState
}

/// Uses the bridge's normal profile transactions for lighting restoration.
extension BridgeClient: SoftwareLightingOnboardProfileAccess {}

/// Serializes local bridge backend state and operations.
final actor LocalBridgeBackend: HIDAccessRefreshControllingBackend, ApplyOptionsSupportingBackend, DisplaySleepStateReceivingBackend {
    static let shared = LocalBridgeBackend()
    private static let usbDisconnectDebounceInterval: TimeInterval = 0.75
    private static let softwareLightingUSBReachabilityProbeInterval: TimeInterval = 1.0
    private let softwareLightingUSBHeartbeatInterval: TimeInterval
    private let softwareLightingUSBHeartbeatRead: @Sendable (MouseDevice) async throws -> USBControlAvailability
    private let softwareLightingOnboardProfileAccess: any SoftwareLightingOnboardProfileAccess
    private var displaySleepState: DisplaySleepState?

    private let client: BridgeClient
    private var lastPublishedHIDAccessStatus: HIDAccessStatus?
    private let discoverDevices: @Sendable () async throws -> [MouseDevice]
    private let presenceRefreshDelay: @Sendable () async throws -> Void
    private let prepareBluetoothControlConnection: @Sendable (String?) async -> Bool
    private var launchProfile = ServiceProfilePreparation()
    private var profileMutationCount = 0
    private let softwareLightingEngine: SoftwareLightingEngine
    private let softwareLightingBatterySampler = SoftwareLightingBatterySampler()
    private var batteryConnectionGenerationByDeviceID: [String: UInt64] = [:]
    private var batteryRuntimeEstimator = BatteryRuntimeEstimator()
    private var lastChargingReportByDeviceID: [String: PassiveChargingEvent] = [:]
    private var cachedDevices: [MouseDevice] = []
    private var cachedDevicesAt: Date?
    private var cachedStateByDeviceID: [String: MouseState] = [:]
    private var cachedStateAtByDeviceID: [String: Date] = [:]
    private var softwareLightingStatusByDeviceID: [String: SoftwareLightingEngineStatus] = [:]
    private var usbControlAvailabilityByDeviceID: [String: USBControlAvailability] = [:]
    private var cachedFastByDeviceID: [String: DpiFastSnapshot] = [:]
    private var cachedFastAtByDeviceID: [String: Date] = [:]
    private var softwareLightingUSBReachabilityProbeAtByDeviceID: [String: Date] = [:]
    private var softwareLightingUSBHeartbeatTasksByDeviceID: [String: Task<Void, Never>] = [:]
    private var softwareLightingUSBHeartbeatTokensByDeviceID: [String: UUID] = [:]
    private var reconnectSeedStateByDeviceID: [String: MouseState] = [:]
    private var bluetoothControlReadyDeviceIDs: Set<String> = []
    private let stateUpdatesStream = BroadcastStream<BackendStateUpdate>()
    private var devicePresenceRefreshTask: Task<Void, Never>?
    private var pendingUSBDisconnectRefreshTasks: [String: Task<Void, Never>] = [:]
    private var activeBluetoothWarmupTokensByKey: [String: UUID] = [:]
    private var bluetoothWarmupTasksByKey: [String: Task<Void, Never>] = [:]
    // Reconcile through fresh discovery on wake; never replay a stale connect event directly.
    private var needsPresenceRefresh = false
    var hasDeferredPresenceWork: Bool { needsPresenceRefresh || !deferredBluetoothWarmupDeviceIDs.isEmpty }
    private var deferredBluetoothWarmupDeviceIDs: Set<String> = []
    private var activeApplyCount = 0
    private var maxConcurrentApplyCount = 0
    private var serviceSelectedDeviceID: String?
    private var acknowledgedSelections: [Int32: UUID] = [:]

    nonisolated var usesRemoteServiceTransport: Bool { false }

    init(
        client: BridgeClient = BridgeClient(), softwareLightingEngine: SoftwareLightingEngine? = nil, softwareLightingUSBHeartbeatInterval: TimeInterval = 2.0, softwareLightingUSBHeartbeatRead: (@Sendable (MouseDevice) async throws -> USBControlAvailability)? = nil,
        softwareLightingOnboardProfileAccess: (any SoftwareLightingOnboardProfileAccess)? = nil, discoverDevices: (@Sendable () async throws -> [MouseDevice])? = nil, prepareBluetoothControlConnection: (@Sendable (String?) async -> Bool)? = nil,
        presenceRefreshDelay: @escaping @Sendable () async throws -> Void = { try await Task.sleep(for: .milliseconds(200)) }
    ) {
        self.client = client
        self.presenceRefreshDelay = presenceRefreshDelay
        self.discoverDevices = discoverDevices ?? { try await client.listDevices() }
        self.prepareBluetoothControlConnection = prepareBluetoothControlConnection ?? { await client.prepareBluetoothControlConnection(preferredPeripheralName: $0) }
        self.softwareLightingOnboardProfileAccess = softwareLightingOnboardProfileAccess ?? client
        self.softwareLightingUSBHeartbeatInterval = softwareLightingUSBHeartbeatInterval
        self.softwareLightingUSBHeartbeatRead = softwareLightingUSBHeartbeatRead ?? { try await client.usbControlAvailability(device: $0) }
        self.softwareLightingEngine = softwareLightingEngine ?? SoftwareLightingEngine(frameWriter: BridgeSoftwareLightingFrameWriter(client: client))
        Task { [weak self] in
            guard let self else { return }
            let stream = await self.client.passiveDpiEventStream()
            for await event in stream { await self.handlePassiveDpiEvent(event) }
        }
        Task { [weak self] in
            guard let self else { return }
            let stream = await self.client.passiveDpiHeartbeatStream()
            for await event in stream { await self.handlePassiveDpiHeartbeat(event) }
        }
        Task { [weak self] in
            guard let self else { return }
            let stream = await self.client.passiveProfileSwitchEventStream()
            for await event in stream { await self.handlePassiveProfileSwitch(event) }
        }
        let chargingEvents = client.passiveChargingEvents.makeStream()
        Task { [weak self] in for await event in chargingEvents { await self?.handleChargingReport(event) } }
        Task { [weak self] in
            guard let self else { return }
            let stream = await self.client.devicePresenceEventStream()
            for await event in stream { await self.handleDevicePresenceEvent(event) }
        }
        Task { [weak self] in
            guard let self else { return }
            let stream = await self.softwareLightingEngine.updates()
            for await status in stream { await self.handleSoftwareLightingStatus(status) }
        }
    }

    func setDisplaySleepState(_ state: DisplaySleepState) async {
        displaySleepState = state
        await softwareLightingEngine.setDisplaySleepState(state)
    }

    private var isHardwareAccessPaused: Bool { displaySleepState?.snapshot().hardwareAccessPaused == true }

    func listDevices() async throws -> [MouseDevice] {
        guard !isHardwareAccessPaused else { return cachedDevices }
        let startedAt = Date()
        if !hasDeferredPresenceWork, let cachedDevicesAt, Date().timeIntervalSince(cachedDevicesAt) < 1.0, !cachedDevices.isEmpty {
            #if DEBUG
                OpenSnekUITestSupport.recordListDevices(cachedDevices, elapsed: Date().timeIntervalSince(startedAt), source: "local-cache")
            #endif
            return cachedDevices
        }
        // Wake discovery supersedes callbacks for the deferred event, including delayed refreshes.
        if hasDeferredPresenceWork { devicePresenceRefreshTask?.cancel() }
        do {
            let previousIDs = Set(cachedDevices.map(\.id))
            let devices = try await discoverDevices()
            let deferredIDs = deferredBluetoothWarmupDeviceIDs
            deferredBluetoothWarmupDeviceIDs.removeAll()
            needsPresenceRefresh = false
            for device in devices where deferredIDs.contains(device.id) { invalidateCachedTelemetry(for: device.id) }
            updateCachedDevices(devices, updatedAt: Date(), publishUpdate: false)
            scheduleBluetoothWarmups(for: devices.filter { device in device.transport == .bluetooth && (!previousIDs.contains(device.id) || deferredIDs.contains(device.id)) })
            publishSnapshotIfService()
            #if DEBUG
                OpenSnekUITestSupport.recordListDevices(devices, elapsed: Date().timeIntervalSince(startedAt), source: "local")
            #endif
            return devices
        } catch {
            #if DEBUG
                OpenSnekUITestSupport.recordListDevicesError(error, elapsed: Date().timeIntervalSince(startedAt), source: "local")
            #endif
            throw error
        }
    }

    func readState(device: MouseDevice) async throws -> MouseState {
        let readStartedAt = Date()
        let cachedStateBeforeRead = cachedStateByDeviceID[device.id]
        if let cached = try await softwareLightingCachedReadState(device: device, cachedState: cachedStateBeforeRead, readStartedAt: readStartedAt) { return cached }
        let shouldUseFastPolling = device.transport == .bluetooth ? await client.shouldUseFastDPIPolling(device: device) : true
        if let cached = reusableCachedReadState(device: device, readStartedAt: readStartedAt, shouldUseFastPolling: shouldUseFastPolling) { return cached }
        let generation = batteryConnectionGenerationByDeviceID[device.id, default: 0]
        let read = try await freshReadState(device: device)
        let state = Self.preservingNewerChargingReport(in: read, readStartedAt: readStartedAt, report: lastChargingReportByDeviceID[device.id])
        if generation == batteryConnectionGenerationByDeviceID[device.id, default: 0] { observeBattery(device, state: state, readStartedAt: readStartedAt) }
        return finalizeReadState(device: device, state: state, cachedStateBeforeRead: cachedStateBeforeRead, readStartedAt: readStartedAt, shouldUseFastPolling: shouldUseFastPolling)
    }

    private func observeBattery(_ device: MouseDevice, state: MouseState, readStartedAt: Date) {
        if let report = lastChargingReportByDeviceID[device.id], report.observedAt > readStartedAt { return }
        batteryRuntimeEstimator.observe(device, percent: state.battery_percent, charging: state.charging, at: readStartedAt)
    }

    private func softwareLightingCachedReadState(device: MouseDevice, cachedState: MouseState?, readStartedAt: Date) async throws -> MouseState? {
        guard shouldServeCachedTelemetryDuringSoftwareLighting(deviceID: device.id), let cached = cachedState else { return nil }
        try await verifyUSBReachabilityDuringSoftwareLightingIfNeeded(device: device, now: readStartedAt)
        try await refreshSoftwareLightingBattery(device: device, now: readStartedAt)
        let resolved = cachedStateByDeviceID[device.id] ?? cached
        let cachedAt = cachedStateAtByDeviceID[device.id]?.timeIntervalSince1970.description ?? "nil"
        AppLog.debug("Backend", "readState software-lighting-cache device=\(device.id) battery=\(resolved.battery_percent.map(String.init) ?? "nil") cachedAt=\(cachedAt)")
        #if DEBUG
            OpenSnekUITestSupport.recordReadState(device: device, state: resolved, elapsed: Date().timeIntervalSince(readStartedAt), source: "local-software-lighting-cache")
        #endif
        return resolved
    }

    private func refreshSoftwareLightingBattery(device: MouseDevice, now: Date) async throws {
        guard device.transport == .usb, DeviceProfiles.resolve(vendorID: device.vendor_id, productID: device.product_id, transport: device.transport)?.supportsPowerManagementControls == true else { return }
        let generation = batteryConnectionGenerationByDeviceID[device.id, default: 0]
        let battery = try await softwareLightingBatterySampler.sample(device: device, connectionGeneration: generation, now: now) { [client] device in try await client.readUSBBattery(device: device) }
        guard let battery, batteryConnectionGenerationByDeviceID[device.id, default: 0] == generation, let latest = cachedStateByDeviceID[device.id] else { return }
        // Preserve changes received while awaiting the battery read, especially live DPI.
        let updated = Self.preservingNewerChargingReport(in: battery.applying(to: latest), readStartedAt: now, report: lastChargingReportByDeviceID[device.id])
        observeBattery(device, state: updated, readStartedAt: now)
        storeReadState(updated, deviceID: device.id)
        if device.usesDockChargingLightingOverride, let charging = battery.charging { await softwareLightingEngine.updateWirelessCharging(device: device, charging: charging, observedAt: now, fromInputReport: false) }
    }

    private func handleChargingReport(_ event: PassiveChargingEvent) async {
        guard let device = cachedDevices.first(where: { $0.id == event.deviceID }), device.hasRechargeableBattery else { return }
        if let previous = lastChargingReportByDeviceID[device.id], previous.observedAt > event.observedAt { return }
        if event.charging || lastChargingReportByDeviceID[device.id]?.charging == true { batteryRuntimeEstimator.interrupt(deviceID: device.id) }
        lastChargingReportByDeviceID[device.id] = event
        if var state = cachedStateByDeviceID[device.id], state.charging != event.charging {
            state.charging = event.charging
            let updatedAt = Date()
            storeReadState(state, deviceID: device.id, updatedAt: updatedAt)
            publishStateUpdate(.chargingChanged(deviceID: device.id, charging: event.charging, updatedAt: updatedAt))
        }
        switch device.transport {
        case .bluetooth: await client.recordBluetoothCharging(event.charging, deviceID: device.id, observedAt: event.observedAt)
        case .usb: await softwareLightingEngine.updateWirelessCharging(device: device, charging: event.charging, observedAt: event.observedAt, fromInputReport: true)
        }
    }

    private func reusableCachedReadState(device: MouseDevice, readStartedAt: Date, shouldUseFastPolling: Bool) -> MouseState? {
        guard let cachedAt = cachedStateAtByDeviceID[device.id], let cached = cachedStateByDeviceID[device.id] else { return nil }
        guard Self.shouldReuseCachedStateForRead(device: device, cachedAt: cachedAt, now: readStartedAt, shouldUseFastDPIPolling: shouldUseFastPolling) else { return nil }
        guard !(device.transport == .usb && usbControlAvailabilityByDeviceID[device.id]?.blocksUSBControlInteraction == true) else { return nil }
        #if DEBUG
            OpenSnekUITestSupport.recordReadState(device: device, state: cached, elapsed: Date().timeIntervalSince(readStartedAt), source: "local-cache")
        #endif
        return cached
    }

    private func freshReadState(device: MouseDevice) async throws -> MouseState {
        do { return try await client.readState(device: device) } catch {
            recordUSBControlAvailability(for: device, error: error)
            throw error
        }
    }

    private func recordUSBControlAvailability(for device: MouseDevice, error: Error) {
        guard device.transport == .usb else { return }
        let availability: USBControlAvailability
        if BridgeClient.isUSBNoControlInterfaceError(error) {
            availability = .noControlInterface
        } else if BridgeClient.isUSBTelemetryUnavailableError(error) {
            availability = .receiverPresentMouseUnavailable
        } else if Self.isDeviceNotAvailableError(error) {
            availability = .receiverAbsent
        } else {
            availability = usbControlAvailabilityByDeviceID[device.id] ?? .unknown
        }
        if availability != .unknown { recordUSBControlAvailability(availability, for: device.id, updatedAt: Date(), publishSnapshot: true) }
    }

    private func finalizeReadState(device: MouseDevice, state: MouseState, cachedStateBeforeRead: MouseState?, readStartedAt: Date, shouldUseFastPolling: Bool) -> MouseState {
        if device.transport == .usb { recordUSBControlAvailability(.receiverPresentMouseReachable, for: device.id, updatedAt: Date(), publishSnapshot: false) }
        if Self.completedReadWasSuperseded(startedAt: readStartedAt, latestCachedAt: cachedStateAtByDeviceID[device.id]), let cached = cachedStateByDeviceID[device.id] {
            if cached.differsOnlyInDynamicDpiState(from: cachedStateBeforeRead) {
                let merged = cached.mergedWithStableReadTelemetry(from: state)
                storeReadState(merged, deviceID: device.id)
                #if DEBUG
                    OpenSnekUITestSupport.recordReadState(device: device, state: merged, elapsed: Date().timeIntervalSince(readStartedAt), source: "local-merged")
                #endif
                return merged
            }
            AppLog.debug("Backend", "readState stale-result masked device=\(device.id) startedAt=\(readStartedAt.timeIntervalSince1970) " + "cachedAt=\(cachedStateAtByDeviceID[device.id]?.timeIntervalSince1970 ?? 0)")
            #if DEBUG
                OpenSnekUITestSupport.recordReadState(device: device, state: cached, elapsed: Date().timeIntervalSince(readStartedAt), source: "local-stale-mask")
            #endif
            return cached
        }
        if device.transport == .bluetooth, !shouldUseFastPolling, let cached = cachedStateByDeviceID[device.id] {
            let merged = cached.mergedWithStableReadTelemetry(from: state)
            storeReadState(merged, deviceID: device.id)
            AppLog.debug("Backend", "readState preserved passive BT DPI device=\(device.id) " + "cachedActive=\(cached.dpi_stages.active_stage.map(String.init) ?? "nil") " + "readActive=\(state.dpi_stages.active_stage.map(String.init) ?? "nil")")
            #if DEBUG
                OpenSnekUITestSupport.recordReadState(device: device, state: merged, elapsed: Date().timeIntervalSince(readStartedAt), source: "local-merged")
            #endif
            return merged
        }
        storeReadState(state, deviceID: device.id)
        #if DEBUG
            OpenSnekUITestSupport.recordReadState(device: device, state: state, elapsed: Date().timeIntervalSince(readStartedAt), source: "local")
        #endif
        return state
    }

    private func storeReadState(_ state: MouseState, deviceID: String, updatedAt: Date = Date()) {
        cachedStateByDeviceID[deviceID] = state
        cachedStateAtByDeviceID[deviceID] = updatedAt
        reconnectSeedStateByDeviceID[deviceID] = state
        updateSoftwareLightingBatteryPercent(deviceID: deviceID, from: state)
        publishSnapshotIfService()
    }

    func readDpiStagesFast(device: MouseDevice) async throws -> DpiFastSnapshot? {
        let readStartedAt = Date()
        if shouldServeCachedTelemetryDuringSoftwareLighting(deviceID: device.id) {
            try await verifyUSBReachabilityDuringSoftwareLightingIfNeeded(device: device, now: readStartedAt)
            if let cached = cachedFastByDeviceID[device.id] { return cached }
            if let cachedState = cachedStateByDeviceID[device.id], let active = cachedState.dpi_stages.active_stage, let values = cachedState.dpi_stages.values { return DpiFastSnapshot(active: active, values: values) }
        }
        let shouldUseFastPolling = await client.shouldUseFastDPIPolling(device: device)
        if let cachedAt = cachedFastAtByDeviceID[device.id], let cached = cachedFastByDeviceID[device.id], Self.shouldReuseCachedFastSnapshot(device: device, cachedAt: cachedAt, now: readStartedAt, shouldUseFastDPIPolling: shouldUseFastPolling),
            !(device.transport == .usb && usbControlAvailabilityByDeviceID[device.id]?.blocksUSBControlInteraction == true)
        {
            return cached
        }
        let snapshot: (active: Int, values: [Int])?
        do { snapshot = try await client.readDpiStagesFast(device: device) } catch {
            if device.transport == .usb {
                if BridgeClient.isUSBTelemetryUnavailableError(error) {
                    recordUSBControlAvailability(.receiverPresentMouseUnavailable, for: device.id, updatedAt: Date(), publishSnapshot: true)
                } else if Self.isDeviceNotAvailableError(error) {
                    recordUSBControlAvailability(.receiverAbsent, for: device.id, updatedAt: Date(), publishSnapshot: true)
                }
            }
            throw error
        }
        guard let snapshot else { return nil }
        if device.transport == .usb { recordUSBControlAvailability(.receiverPresentMouseReachable, for: device.id, updatedAt: Date(), publishSnapshot: false) }
        if Self.completedReadWasSuperseded(startedAt: readStartedAt, latestCachedAt: cachedFastAtByDeviceID[device.id]), let cached = cachedFastByDeviceID[device.id] {
            AppLog.debug("Backend", "readDpiFast stale-result masked device=\(device.id) startedAt=\(readStartedAt.timeIntervalSince1970) " + "cachedAt=\(cachedFastAtByDeviceID[device.id]?.timeIntervalSince1970 ?? 0)")
            return cached
        }
        let fast = DpiFastSnapshot(active: snapshot.active, values: snapshot.values)
        cachedFastByDeviceID[device.id] = fast
        cachedFastAtByDeviceID[device.id] = Date()
        if updateCachedStateFromFastSnapshot(fast, for: device.id) != nil { publishSnapshotIfService() }
        return fast
    }

    func shouldUseFastDPIPolling(device: MouseDevice) async -> Bool { await client.shouldUseFastDPIPolling(device: device) }

    func usbControlAvailability(device: MouseDevice) async throws -> USBControlAvailability {
        guard device.transport == .usb else { return .unknown }
        let availability = try await client.usbControlAvailability(device: device)
        recordUSBControlAvailability(availability, for: device.id, updatedAt: Date(), publishSnapshot: true)
        return availability
    }

    func dpiUpdateTransportStatus(device: MouseDevice) async -> DpiUpdateTransportStatus { await client.dpiUpdateTransportStatus(device: device) }

    func hidAccessStatus() async -> HIDAccessStatus { await hidAccessStatus(forceRefresh: true) }

    func hidAccessStatus(forceRefresh: Bool) async -> HIDAccessStatus {
        let status = await client.hidAccessStatus(forceRefresh: forceRefresh)
        publishHIDAccessStatusIfChanged(status)
        #if DEBUG
            OpenSnekUITestSupport.recordHIDAccessStatus(status, source: "local")
        #endif
        return status
    }

    @discardableResult func publishHIDAccessStatusIfChanged(_ status: HIDAccessStatus) -> Bool {
        guard lastPublishedHIDAccessStatus != status else { return false }
        lastPublishedHIDAccessStatus = status
        publishStateUpdate(.hidAccessStatus(status))
        return true
    }

    func stateUpdates() async -> AsyncStream<BackendStateUpdate> { stateUpdatesStream.makeStream() }

    func apply(device: MouseDevice, patch: DevicePatch, options: ApplyOptions) async throws -> MouseState {
        // Running software lighting owns the lighting surface; drop onboard lighting writes so a
        // queued onboard apply cannot clobber the engine's frames.
        let patch = softwareLightingStatusByDeviceID[device.id]?.state == .running ? patch.withoutOnboardLightingWrites : patch
        let startedAt = Date()
        activeApplyCount += 1
        maxConcurrentApplyCount = max(maxConcurrentApplyCount, activeApplyCount)
        #if DEBUG
            OpenSnekUITestSupport.recordApplyStart(UITestApplyEvent(device: device, patch: patch, state: nil, activeApplyCount: activeApplyCount, maxConcurrentApplyCount: maxConcurrentApplyCount, elapsed: nil, readbackPolicy: options.readbackPolicy.rawValue, error: nil))
            if activeApplyCount > 1 { OpenSnekUITestSupport.recordOverlapDetected(device: device, patch: patch, activeApplyCount: activeApplyCount, maxConcurrentApplyCount: maxConcurrentApplyCount) }
        #endif
        defer { activeApplyCount -= 1 }

        let state: MouseState
        do { state = try await withProfileMutation(device) { try await client.apply(device: device, patch: patch, options: options) } } catch {
            #if DEBUG
                OpenSnekUITestSupport.recordApplyError(
                    UITestApplyEvent(device: device, patch: patch, state: nil, activeApplyCount: activeApplyCount, maxConcurrentApplyCount: maxConcurrentApplyCount, elapsed: Date().timeIntervalSince(startedAt), readbackPolicy: options.readbackPolicy.rawValue, error: error))
            #endif
            throw error
        }
        let current = Self.preservingNewerChargingReport(in: state, readStartedAt: startedAt, report: lastChargingReportByDeviceID[device.id])
        let merged = Self.mergedApplyState(current, previous: cachedStateByDeviceID[device.id] ?? reconnectSeedStateByDeviceID[device.id])
        let now = Date()
        cachedStateByDeviceID[device.id] = merged
        cachedStateAtByDeviceID[device.id] = now
        reconnectSeedStateByDeviceID[device.id] = merged
        updateSoftwareLightingBatteryPercent(deviceID: device.id, from: merged)
        if let values = merged.dpi_stages.values, let active = merged.dpi_stages.active_stage {
            let fast = DpiFastSnapshot(active: active, values: values)
            cachedFastByDeviceID[device.id] = fast
            cachedFastAtByDeviceID[device.id] = now
        }
        publishSnapshotIfService()
        #if DEBUG
            OpenSnekUITestSupport.recordApplyEnd(
                UITestApplyEvent(device: device, patch: patch, state: merged, activeApplyCount: activeApplyCount, maxConcurrentApplyCount: maxConcurrentApplyCount, elapsed: Date().timeIntervalSince(startedAt), readbackPolicy: options.readbackPolicy.rawValue, error: nil))
        #endif
        return merged
    }

    func listOnboardProfiles(device: MouseDevice) async throws -> OnboardProfileInventory { try await client.listOnboardProfiles(device: device) }

    func readOnboardProfile(device: MouseDevice, profileID: Int) async throws -> OnboardProfileSnapshot {
        let snapshot = try await client.readOnboardProfile(device: device, profileID: profileID)
        await cacheActiveOnboardProfileSnapshotIfCurrent(snapshot, device: device, source: "readOnboardProfile")
        return snapshot
    }

    func readOnboardProfileCore(device: MouseDevice, profileID: Int) async throws -> OnboardProfileSnapshot {
        let snapshot = try await client.readOnboardProfileCore(device: device, profileID: profileID)
        await cacheActiveOnboardProfileSnapshotIfCurrent(snapshot, device: device, source: "readOnboardProfileCore")
        return snapshot
    }

    func readOnboardProfileMetadata(device: MouseDevice, profileID: Int) async throws -> OnboardProfileMetadata { try await client.readOnboardProfileMetadata(device: device, profileID: profileID) }

    func readOnboardProfileButtonBindings(device: MouseDevice, profileID: Int) async throws -> [Int: ButtonBindingDraft] { try await client.readOnboardProfileButtonBindings(device: device, profileID: profileID, displaySleepState: displaySleepState) }

    func createOnboardProfile(device: MouseDevice, mutation: OnboardProfileMutation, targetProfileID: Int?, replaceAssignedProfile: Bool) async throws -> OnboardProfileSnapshot {
        return try await withProfileMutation(device) { try await client.createOnboardProfile(device: device, mutation: mutation, targetProfileID: targetProfileID, replaceAssignedProfile: replaceAssignedProfile) }
    }

    func renameOnboardProfile(device: MouseDevice, profileID: Int, name: String) async throws -> OnboardProfileSnapshot { return try await withProfileMutation(device) { try await client.renameOnboardProfile(device: device, profileID: profileID, name: name) } }

    func updateOnboardProfile(device: MouseDevice, profileID: Int, mutation: OnboardProfileMutation) async throws -> OnboardProfileSnapshot { return try await withProfileMutation(device) { try await client.updateOnboardProfile(device: device, profileID: profileID, mutation: mutation) } }

    func projectOnboardProfileDPIToActiveLayer(device: MouseDevice, profileID: Int, dpi: OnboardDPIProfileSnapshot) async throws -> Bool { try await client.projectOnboardProfileDPIToActiveLayer(device: device, profileID: profileID, dpi: dpi) }

    func deleteOnboardProfile(device: MouseDevice, profileID: Int) async throws -> OnboardProfileInventory { return try await withProfileMutation(device) { try await client.deleteOnboardProfile(device: device, profileID: profileID) } }

    func activateOnboardProfile(device: MouseDevice, profileID: Int) async throws -> MouseState {
        let state = try await withProfileMutation(device) { try await client.activateOnboardProfile(device: device, profileID: profileID) }
        let merged = cacheAndPublishState(state, for: device.id, updatedAt: Date())
        return merged
    }

    func refreshActiveOnboardProfile(device: MouseDevice) async throws -> MouseState {
        let state = try await client.refreshActiveOnboardProfile(device: device)
        cacheAndPublishState(state, for: device.id, updatedAt: Date())
        return state
    }

    private func cacheActiveOnboardProfileSnapshotIfCurrent(_ snapshot: OnboardProfileSnapshot, device: MouseDevice, source: String) async {
        guard snapshot.profileID > 0, let active = cachedStateByDeviceID[device.id]?.active_onboard_profile ?? reconnectSeedStateByDeviceID[device.id]?.active_onboard_profile, active == snapshot.profileID else { return }

        do {
            let profile = try await client.mappedOnboardProfileSupport(for: device)
            let state = await client.storeProjectedActiveOnboardProfileState(device: device, profile: profile, activeProfileID: active, snapshot: snapshot)
            cacheAndPublishState(state, for: device.id, updatedAt: Date())
            AppLog.debug("Backend", "cached active onboard profile snapshot source=\(source) device=\(device.id) " + "profile=\(snapshot.profileID) dpiCount=\(snapshot.dpi?.stageCount ?? 0) " + "dpiValues=\(snapshot.dpi?.values.map(String.init).joined(separator: ",") ?? "<none>")")
        } catch { AppLog.debug("Backend", "active onboard profile snapshot cache skipped source=\(source) device=\(device.id) " + "profile=\(snapshot.profileID): \(error.localizedDescription)") }
    }

    private func restoreOnDeviceLightingAfterSoftwareLightingStop(device: MouseDevice) async {
        // Sleep prevents starting a restore, but cannot abandon one already in flight.
        guard !isHardwareAccessPaused else {
            AppLog.info("Backend", "software lighting stopped while displays are asleep; skipping onboard restore device=\(device.id)")
            return
        }
        let cachedState = cachedStateByDeviceID[device.id] ?? reconnectSeedStateByDeviceID[device.id]
        let cachedProfileID = cachedState?.active_onboard_profile
        let onboardProfileCount = max(1, cachedState?.onboard_profile_count ?? device.onboard_profile_count)
        let activeProfileID: Int

        if let cachedProfileID {
            activeProfileID = cachedProfileID
        } else {
            do {
                let state = try await softwareLightingOnboardProfileAccess.refreshActiveOnboardProfile(device: device)
                cacheAndPublishState(state, for: device.id, updatedAt: Date())
                guard let refreshedProfileID = state.active_onboard_profile else {
                    AppLog.debug("Backend", "software lighting stop skipped onboard restore: no active profile for device=\(device.id)")
                    return
                }
                activeProfileID = refreshedProfileID
            } catch {
                AppLog.warning("Backend", "software lighting stop active-profile refresh failed device=\(device.id): \(error.localizedDescription)")
                return
            }
        }

        guard activeProfileID >= 1, activeProfileID <= onboardProfileCount else {
            AppLog.debug("Backend", "software lighting stop skipped onboard restore: active profile \(activeProfileID) outside 1...\(onboardProfileCount) for device=\(device.id)")
            return
        }

        do {
            let snapshot = try await softwareLightingOnboardProfileAccess.readOnboardProfileCore(device: device, profileID: activeProfileID)
            let mutation = OnboardProfileMutation(brightnessByLEDID: snapshot.brightnessByLEDID.isEmpty ? nil : snapshot.brightnessByLEDID, staticColorByLEDID: snapshot.staticColorByLEDID.isEmpty ? nil : snapshot.staticColorByLEDID)
            if !mutation.isEmpty { _ = try await softwareLightingOnboardProfileAccess.updateOnboardProfile(device: device, profileID: activeProfileID, mutation: mutation) }
            let state = try await softwareLightingOnboardProfileAccess.activateOnboardProfile(device: device, profileID: activeProfileID)
            cacheAndPublishState(state, for: device.id, updatedAt: Date())
        } catch { AppLog.warning("Backend", "software lighting stop onboard restore failed device=\(device.id) profile=\(activeProfileID): \(error.localizedDescription)") }
    }

    func readLightingColor(device: MouseDevice) async throws -> RGBPatch? { try await client.readLightingColor(device: device) }

    func startSoftwareLighting(device: MouseDevice, request: SoftwareLightingEffectRequest) async throws -> SoftwareLightingEngineStatus {
        let status = try await softwareLightingEngine.start(device: device, request: request, batteryPercent: softwareLightingBatteryPercent(for: device, sourceDeviceID: request.batterySourceDeviceID))
        handleSoftwareLightingStatus(status)
        return status
    }

    func stopSoftwareLighting(deviceID: String) async -> SoftwareLightingEngineStatus? {
        let status = await softwareLightingEngine.stop(deviceID: deviceID)
        if let status { handleSoftwareLightingStatus(status) }
        return status
    }

    func stopSoftwareLighting(device: MouseDevice) async -> SoftwareLightingEngineStatus? {
        let status = await softwareLightingEngine.stop(deviceID: device.id)
        if let status { handleSoftwareLightingStatus(status) }
        await restoreOnDeviceLightingAfterSoftwareLightingStop(device: device)
        return status
    }

    func stopAllSoftwareLighting() async -> [SoftwareLightingEngineStatus] {
        let statuses = await softwareLightingEngine.stopAll()
        for status in statuses { handleSoftwareLightingStatus(status) }
        return statuses
    }

    func softwareLightingStatus(deviceID: String) async -> SoftwareLightingEngineStatus? { await softwareLightingEngine.status(deviceID: deviceID) }

    func debugUSBReadButtonBinding(device: MouseDevice, slot: Int, profile: Int) async throws -> [UInt8]? { try await client.debugUSBReadButtonBinding(device: device, slot: slot, profile: profile) }

    func handleDevicePresenceEvent(_ event: HIDDevicePresenceEvent) {
        launchProfile.invalidate(deviceID: event.deviceID)
        if event.change == .disconnected {
            deferredBluetoothWarmupDeviceIDs.remove(event.deviceID)
            activeBluetoothWarmupTokensByKey.removeValue(forKey: event.deviceID)
        }
        // A same-ID replug can be invisible to discovery. Invalidate reachability even
        // while asleep so the next successful heartbeat reapplies the active frame.
        if event.transport == .usb, event.change == .connected {
            pendingUSBDisconnectRefreshTasks.removeValue(forKey: event.deviceID)?.cancel()
            invalidateCachedTelemetry(for: event.deviceID)
            recordUSBControlAvailability(.unknown, for: event.deviceID, updatedAt: event.observedAt, publishSnapshot: !isHardwareAccessPaused)
        }
        if isHardwareAccessPaused {
            needsPresenceRefresh = true
            if event.change == .disconnected { invalidateCachedTelemetry(for: event.deviceID) } else if event.transport == .bluetooth { deferredBluetoothWarmupDeviceIDs.insert(event.deviceID) }
            return
        }
        if event.transport == .usb {
            if event.change == .connected {
                devicePresenceRefreshTask?.cancel()
                devicePresenceRefreshTask = Task { [weak self] in
                    guard let self, !Task.isCancelled else { return }
                    await self.refreshCachedDevicesAfterPresenceChange(observedAt: event.observedAt, event: event)
                }
            } else {
                scheduleUSBDisconnectRefresh(for: event)
            }
            return
        }

        invalidateCachedTelemetry(for: event.deviceID)
        scheduleBluetoothWarmup(for: event)
        devicePresenceRefreshTask?.cancel()
        devicePresenceRefreshTask = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            let firstScan = await self.refreshCachedDevicesAfterPresenceChange(observedAt: event.observedAt, event: event)

            guard event.change == .connected, !Task.isCancelled else { return }
            if firstScan == nil, await self.isHardwareAccessPaused { return }

            do { try await self.presenceRefreshDelay() } catch { return }

            guard !Task.isCancelled else { return }
            await self.refreshCachedDevicesAfterPresenceChange(observedAt: Date(), event: event, confirming: firstScan)
        }
    }

    /// Waits for the current callback chain without cancelling or starting operations.
    func waitForPresenceWork() async {
        let disconnectTasks = Array(pendingUSBDisconnectRefreshTasks.values)
        for task in disconnectTasks { await task.value }
        let refreshTask = devicePresenceRefreshTask
        await refreshTask?.value
        await waitForPresenceWarmups()
    }

    func waitForPresenceWarmups() async {
        let warmupTasks = Array(bluetoothWarmupTasksByKey.values)
        for task in warmupTasks { await task.value }
    }

    private func scheduleUSBDisconnectRefresh(for event: HIDDevicePresenceEvent) {
        pendingUSBDisconnectRefreshTasks.removeValue(forKey: event.deviceID)?.cancel()
        pendingUSBDisconnectRefreshTasks[event.deviceID] = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: UInt64(Self.usbDisconnectDebounceInterval * 1_000_000_000)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            await self.finishUSBDisconnectRefresh(for: event)
        }
    }

    private func finishUSBDisconnectRefresh(for event: HIDDevicePresenceEvent) async {
        guard pendingUSBDisconnectRefreshTasks[event.deviceID] != nil else { return }
        pendingUSBDisconnectRefreshTasks[event.deviceID] = nil
        devicePresenceRefreshTask?.cancel()
        devicePresenceRefreshTask = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            await self.refreshCachedDevicesAfterPresenceChange(observedAt: Date(), event: event)
        }
    }

    private func scheduleBluetoothWarmup(for event: HIDDevicePresenceEvent) {
        guard event.transport == .bluetooth, event.change == .connected else { return }
        guard let preferredPeripheralName = BridgeClient.preferredBluetoothControlWarmupName(vendorID: event.vendorID, productID: event.productID, transport: event.transport) else { return }
        scheduleBluetoothWarmup(deviceID: event.deviceID, preferredPeripheralName: preferredPeripheralName)
    }

    private func scheduleBluetoothWarmups(for devices: [MouseDevice]) { for device in devices where device.transport == .bluetooth { scheduleBluetoothWarmup(deviceID: device.id, preferredPeripheralName: device.product_name) } }

    private func scheduleBluetoothWarmup(deviceID: String? = nil, preferredPeripheralName: String?) {
        let normalizedKey = deviceID ?? preferredPeripheralName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? "*"
        guard activeBluetoothWarmupTokensByKey[normalizedKey] == nil else { return }
        let token = UUID()
        activeBluetoothWarmupTokensByKey[normalizedKey] = token

        bluetoothWarmupTasksByKey[normalizedKey] = Task { [deviceID, preferredPeripheralName, normalizedKey] in
            defer { if self.activeBluetoothWarmupTokensByKey[normalizedKey] == nil { self.bluetoothWarmupTasksByKey.removeValue(forKey: normalizedKey) } }
            guard self.activeBluetoothWarmupTokensByKey[normalizedKey] == token else { return }
            guard !self.isHardwareAccessPaused else {
                self.activeBluetoothWarmupTokensByKey.removeValue(forKey: normalizedKey)
                self.needsPresenceRefresh = true
                if let deviceID { self.deferredBluetoothWarmupDeviceIDs.insert(deviceID) }
                return
            }
            if let deviceID { self.deferredBluetoothWarmupDeviceIDs.remove(deviceID) }
            let warmed = await self.prepareBluetoothControlConnection(preferredPeripheralName)
            self.finishBluetoothWarmup(key: normalizedKey, token: token, deviceID: deviceID, warmed: warmed)
        }
    }

    private func finishBluetoothWarmup(key: String, token: UUID, deviceID: String?, warmed: Bool) {
        guard activeBluetoothWarmupTokensByKey[key] == token else { return }
        activeBluetoothWarmupTokensByKey.removeValue(forKey: key)
        guard warmed, let deviceID else { return }
        bluetoothControlReadyDeviceIDs.insert(deviceID)
        promoteReconnectSeedIfAvailable(deviceID: deviceID)
    }

    private func promoteReconnectSeedIfAvailable(deviceID: String, updatedAt: Date = Date()) {
        guard bluetoothControlReadyDeviceIDs.contains(deviceID) else { return }
        guard cachedDevices.contains(where: { $0.id == deviceID }) else { return }
        guard let seed = reconnectSeedStateByDeviceID[deviceID] else { return }

        cachedStateByDeviceID[deviceID] = seed
        cachedStateAtByDeviceID[deviceID] = updatedAt
        bluetoothControlReadyDeviceIDs.remove(deviceID)
        publishStateUpdate(.deviceState(deviceID: deviceID, state: seed, updatedAt: updatedAt))
        publishSnapshotIfService()
    }

    @discardableResult private func updateCachedStateFromFastSnapshot(_ snapshot: DpiFastSnapshot, for deviceID: String) -> MouseState? {
        guard let previous = cachedStateByDeviceID[deviceID], !snapshot.values.isEmpty else { return nil }
        let active = max(0, min(snapshot.values.count - 1, snapshot.active))
        let currentStagePairs = BridgeClient.resolveDpiStagePairs(values: snapshot.values, pairs: nil, fallbackPairs: previous.dpi_stages.pairs)
        let currentDpi = currentStagePairs?[active] ?? DpiPair(x: snapshot.values[active], y: snapshot.values[active])
        let updated = MouseState(
            device: previous.device, connection: previous.connection, battery_percent: previous.battery_percent, charging: previous.charging, dpi: currentDpi, dpi_stages: DpiStages(active_stage: active, values: snapshot.values, pairs: currentStagePairs), poll_rate: previous.poll_rate,
            sleep_timeout: previous.sleep_timeout, device_mode: previous.device_mode, low_battery_threshold_raw: previous.low_battery_threshold_raw, scroll_mode: previous.scroll_mode, scroll_acceleration: previous.scroll_acceleration, scroll_smart_reel: previous.scroll_smart_reel,
            active_onboard_profile: previous.active_onboard_profile, onboard_profile_count: previous.onboard_profile_count, led_value: previous.led_value, capabilities: previous.capabilities)
        guard updated != previous else { return nil }
        cachedStateByDeviceID[deviceID] = updated
        reconnectSeedStateByDeviceID[deviceID] = updated
        return updated
    }

    private func handlePassiveDpiEvent(_ event: PassiveDPIEvent) async {
        let previousState: MouseState?
        if let cached = cachedStateByDeviceID[event.deviceID] {
            previousState = cached
        } else if let reconnectSeed = reconnectSeedStateByDeviceID[event.deviceID] {
            previousState = reconnectSeed
        } else if let device = cachedDevices.first(where: { $0.id == event.deviceID }) {
            previousState = Self.seededStateForPassiveDpiEvent(device: device, event: event, fastSnapshot: cachedFastByDeviceID[event.deviceID])
        } else {
            previousState = nil
        }

        guard let updated = mergedStateFromPassiveDpiEvent(previous: previousState, event: event) else {
            AppLog.warning("DPITrace", "backend passiveDpi ignored device=\(event.deviceID) dpi=\(event.dpiX)x\(event.dpiY) previous={\(AppStateEditorController.diagnosticDPIState(previousState))}")
            return
        }
        AppLog.warning("DPITrace", "backend passiveDpi merged device=\(event.deviceID) dpi=\(event.dpiX)x\(event.dpiY) previous={\(AppStateEditorController.diagnosticDPIState(previousState))} updated={\(AppStateEditorController.diagnosticDPIState(updated))}")

        cachedStateByDeviceID[event.deviceID] = updated
        cachedStateAtByDeviceID[event.deviceID] = event.observedAt
        reconnectSeedStateByDeviceID[event.deviceID] = updated
        if cachedDevices.first(where: { $0.id == event.deviceID })?.transport == .usb { recordUSBControlAvailability(.receiverPresentMouseReachable, for: event.deviceID, updatedAt: event.observedAt, publishSnapshot: false) }
        let needsDirectActiveRead = Self.passiveDpiEventHasAmbiguousStageMatch(previous: previousState, event: event)
        let fastActive = updated.dpi_stages.active_stage ?? cachedFastByDeviceID[event.deviceID]?.active ?? 0
        if let values = updated.dpi_stages.values {
            if needsDirectActiveRead {
                cachedFastByDeviceID.removeValue(forKey: event.deviceID)
                cachedFastAtByDeviceID.removeValue(forKey: event.deviceID)
            } else {
                cachedFastByDeviceID[event.deviceID] = DpiFastSnapshot(active: fastActive, values: values)
                cachedFastAtByDeviceID[event.deviceID] = event.observedAt
            }
        }

        if needsDirectActiveRead, let device = cachedDevices.first(where: { $0.id == event.deviceID }) {
            do {
                if let snapshot = try await client.readDpiStagesFast(device: device) {
                    let fast = DpiFastSnapshot(active: snapshot.active, values: snapshot.values)
                    let readAt = Date()
                    cachedFastByDeviceID[event.deviceID] = fast
                    cachedFastAtByDeviceID[event.deviceID] = readAt
                    if device.transport == .usb { recordUSBControlAvailability(.receiverPresentMouseReachable, for: event.deviceID, updatedAt: readAt, publishSnapshot: false) }
                    if let precise = updateCachedStateFromFastSnapshot(fast, for: event.deviceID) {
                        AppLog.warning("DPITrace", "backend passiveDpi precise-read device=\(event.deviceID) fastActive=\(fast.active + 1) fastValues=\(fast.values.map(String.init).joined(separator: ",")) precise={\(AppStateEditorController.diagnosticDPIState(precise))}")
                        publishStateUpdate(.deviceState(deviceID: event.deviceID, state: precise, updatedAt: readAt))
                        publishSnapshotIfService()
                        return
                    }
                }
            } catch { AppLog.debug("Backend", "passive DPI ambiguous active-stage read failed device=\(event.deviceID): \(error.localizedDescription)") }
        }

        publishStateUpdate(.deviceState(deviceID: event.deviceID, state: updated, updatedAt: event.observedAt))
        publishSnapshotIfService()
    }

    private func handlePassiveDpiHeartbeat(_ event: PassiveDPIHeartbeatEvent) {
        if cachedDevices.first(where: { $0.id == event.deviceID })?.transport == .usb { recordUSBControlAvailability(.receiverPresentMouseReachable, for: event.deviceID, updatedAt: event.observedAt, publishSnapshot: false) }
        publishStateUpdate(.dpiTransportStatus(deviceID: event.deviceID, status: .streamActive, updatedAt: event.observedAt))
    }

    private func handlePassiveProfileSwitch(_ event: PassiveProfileSwitchEvent) async {
        launchProfile.invalidate(deviceID: event.deviceID)
        guard let device = cachedDevices.first(where: { $0.id == event.deviceID }) else { return }
        do {
            AppLog.warning("DPITrace", "backend passiveProfileSwitch refresh start device=\(event.deviceID)")
            let state = try await client.refreshActiveOnboardProfile(device: device)
            AppLog.warning("DPITrace", "backend passiveProfileSwitch refresh read device=\(event.deviceID) state={\(AppStateEditorController.diagnosticDPIState(state))}")
            let merged = cacheAndPublishState(state, for: event.deviceID, updatedAt: event.observedAt)
            AppLog.warning("DPITrace", "backend passiveProfileSwitch published device=\(event.deviceID) merged={\(AppStateEditorController.diagnosticDPIState(merged))}")
        } catch { AppLog.warning("Backend", "passive profile switch refresh failed device=\(event.deviceID): \(error.localizedDescription)") }
    }

    private func handleSoftwareLightingStatus(_ status: SoftwareLightingEngineStatus) {
        softwareLightingStatusByDeviceID[status.deviceID] = status
        publishStateUpdate(.softwareLightingStatus(deviceID: status.deviceID, status: status, updatedAt: status.updatedAt))
        updateSoftwareLightingUSBHeartbeat(for: status)
        publishSnapshotIfService()
    }

    private func shouldServeCachedTelemetryDuringSoftwareLighting(deviceID: String) -> Bool { softwareLightingStatusByDeviceID[deviceID]?.state == .running }

    private func verifyUSBReachabilityDuringSoftwareLightingIfNeeded(device: MouseDevice, now: Date) async throws {
        guard !isHardwareAccessPaused else { return }
        guard device.transport == .usb else { return }
        if let lastProbeAt = softwareLightingUSBReachabilityProbeAtByDeviceID[device.id], now.timeIntervalSince(lastProbeAt) < Self.softwareLightingUSBReachabilityProbeInterval, usbControlAvailabilityByDeviceID[device.id] == .receiverPresentMouseReachable { return }

        let availability = try await client.usbControlAvailability(device: device)
        softwareLightingUSBReachabilityProbeAtByDeviceID[device.id] = now
        recordUSBControlAvailability(availability, for: device.id, updatedAt: now, publishSnapshot: true)

        switch availability {
        case .receiverPresentMouseReachable, .unknown: return
        case .receiverPresentMouseUnavailable: throw BridgeError.usbMouseUnavailable
        case .receiverAbsent: throw BridgeError.commandFailed("Device not available")
        case .noControlInterface: throw BridgeError.usbNoControlInterface
        }
    }

    private func updateSoftwareLightingUSBHeartbeat(for status: SoftwareLightingEngineStatus) {
        switch status.state {
        case .running, .suspended: ensureSoftwareLightingUSBHeartbeat(for: status.deviceID)
        case .stopped, .failed: cancelSoftwareLightingUSBHeartbeat(for: status.deviceID)
        }
    }

    private func ensureSoftwareLightingUSBHeartbeat(for deviceID: String) {
        guard softwareLightingUSBHeartbeatTasksByDeviceID[deviceID] == nil else { return }
        guard cachedDevices.first(where: { $0.id == deviceID })?.transport == .usb else { return }
        let token = UUID()
        softwareLightingUSBHeartbeatTokensByDeviceID[deviceID] = token
        softwareLightingUSBHeartbeatTasksByDeviceID[deviceID] = Task { [weak self] in await self?.runSoftwareLightingUSBHeartbeat(deviceID: deviceID, token: token) }
    }

    private func cancelSoftwareLightingUSBHeartbeat(for deviceID: String) {
        softwareLightingUSBHeartbeatTokensByDeviceID.removeValue(forKey: deviceID)
        softwareLightingUSBHeartbeatTasksByDeviceID.removeValue(forKey: deviceID)?.cancel()
    }

    private func runSoftwareLightingUSBHeartbeat(deviceID: String, token: UUID) async {
        defer { finishSoftwareLightingUSBHeartbeat(deviceID: deviceID, token: token) }
        while !Task.isCancelled {
            do { try await Task.sleep(nanoseconds: UInt64(softwareLightingUSBHeartbeatInterval * 1_000_000_000)) } catch { return }
            guard shouldContinueSoftwareLightingUSBHeartbeat(deviceID: deviceID, token: token) else { return }
            guard let device = cachedDevices.first(where: { $0.id == deviceID }), device.transport == .usb else { return }
            await probeSoftwareLightingUSBHeartbeat(device: device)
        }
    }

    private func finishSoftwareLightingUSBHeartbeat(deviceID: String, token: UUID) {
        guard softwareLightingUSBHeartbeatTokensByDeviceID[deviceID] == token else { return }
        softwareLightingUSBHeartbeatTokensByDeviceID.removeValue(forKey: deviceID)
        softwareLightingUSBHeartbeatTasksByDeviceID.removeValue(forKey: deviceID)
    }

    private func shouldContinueSoftwareLightingUSBHeartbeat(deviceID: String, token: UUID) -> Bool {
        guard softwareLightingUSBHeartbeatTokensByDeviceID[deviceID] == token else { return false }
        guard let status = softwareLightingStatusByDeviceID[deviceID] else { return false }
        return status.state == .running || status.state == .suspended
    }

    func readSoftwareLightingUSBHeartbeatAvailability(_ read: () async throws -> USBControlAvailability) async throws -> USBControlAvailability? {
        guard !(await client.inputMonitoringDenied), !isHardwareAccessPaused else { return nil }
        do { return try await read() } catch {
            if error.localizedDescription.contains(PermissionSupport.hidAccessDeniedMessage) { return nil }
            throw error
        }
    }

    private func probeSoftwareLightingUSBHeartbeat(device: MouseDevice) async {
        let observedAt = Date()
        do {
            guard let availability = try await readSoftwareLightingUSBHeartbeatAvailability({ try await self.softwareLightingUSBHeartbeatRead(device) }) else { return }
            softwareLightingUSBReachabilityProbeAtByDeviceID[device.id] = observedAt
            recordUSBControlAvailability(availability, for: device.id, updatedAt: observedAt, publishSnapshot: true)
            if availability.blocksUSBControlInteraction { await suspendSoftwareLightingForUSBHeartbeat(deviceID: device.id, availability: availability) }
        } catch {
            recordUSBControlAvailability(for: device, error: error)
            if usbControlAvailabilityByDeviceID[device.id]?.blocksUSBControlInteraction == true {
                await suspendSoftwareLightingForUSBHeartbeat(deviceID: device.id, availability: usbControlAvailabilityByDeviceID[device.id] ?? .unknown)
            } else {
                AppLog.debug("Backend", "software lighting USB heartbeat failed device=\(device.id): \(error.localizedDescription)")
            }
        }
    }

    private func suspendSoftwareLightingForUSBHeartbeat(deviceID: String, availability: USBControlAvailability) async {
        guard softwareLightingStatusByDeviceID[deviceID]?.state == .running else { return }
        let message = availability == .receiverAbsent ? "Device not available" : BridgeError.usbMouseUnavailable.localizedDescription
        if let status = await softwareLightingEngine.suspend(deviceID: deviceID, message: message) { handleSoftwareLightingStatus(status) }
    }

    @discardableResult private func cacheAndPublishState(_ state: MouseState, for deviceID: String, updatedAt: Date) -> MouseState {
        let current = Self.preservingNewerChargingReport(in: state, readStartedAt: updatedAt, report: lastChargingReportByDeviceID[deviceID])
        let merged = Self.mergedApplyState(current, previous: cachedStateByDeviceID[deviceID] ?? reconnectSeedStateByDeviceID[deviceID])
        cachedStateByDeviceID[deviceID] = merged
        cachedStateAtByDeviceID[deviceID] = updatedAt
        reconnectSeedStateByDeviceID[deviceID] = merged
        updateSoftwareLightingBatteryPercent(deviceID: deviceID, from: merged)
        if merged.device.transport == .usb { recordUSBControlAvailability(.receiverPresentMouseReachable, for: deviceID, updatedAt: updatedAt, publishSnapshot: false) }
        if let values = merged.dpi_stages.values, let active = merged.dpi_stages.active_stage {
            cachedFastByDeviceID[deviceID] = DpiFastSnapshot(active: active, values: values)
            cachedFastAtByDeviceID[deviceID] = updatedAt
        }
        publishStateUpdate(.deviceState(deviceID: deviceID, state: merged, updatedAt: updatedAt))
        publishSnapshotIfService()
        return merged
    }

    private func updateSoftwareLightingBatteryPercent(deviceID: String, from state: MouseState) {
        let configuredSourceID = softwareLightingStatusByDeviceID[deviceID]?.request?.batterySourceDeviceID
        let resolvedPercent = state.battery_percent ?? softwareLightingBatteryPercent(for: cachedDevices.first(where: { $0.id == deviceID }), sourceDeviceID: configuredSourceID)
        let batteryFollowerIDs =
            state.battery_percent == nil
            ? []
            : cachedDevices.filter { device in
                guard device.id != deviceID, Self.isBatteryFollowAccessory(device) else { return false }
                guard let followerSourceID = softwareLightingStatusByDeviceID[device.id]?.request?.batterySourceDeviceID else { return true }
                return followerSourceID == deviceID
            }.map(\.id)
        Task { [softwareLightingEngine, batteryPercent = resolvedPercent, followerPercent = state.battery_percent, batteryFollowerIDs] in
            await softwareLightingEngine.updateBatteryPercent(deviceID: deviceID, batteryPercent: batteryPercent)
            if let followerPercent { for followerID in batteryFollowerIDs { await softwareLightingEngine.updateBatteryPercent(deviceID: followerID, batteryPercent: followerPercent) } }
        }
    }

    /// Resolves the battery percent that drives a device's battery-meter lighting. Battery-less
    /// accessories, such as the Mouse Dock, follow the configured source device when one is set,
    /// otherwise the first connected device that reports battery.
    private func softwareLightingBatteryPercent(for device: MouseDevice?, sourceDeviceID: String? = nil) -> Int? {
        let unreachableDeviceIDs = Set(usbControlAvailabilityByDeviceID.filter { $0.value.blocksUSBControlInteraction }.keys)
        return Self.resolveSoftwareLightingBatteryPercent(
            SoftwareLightingBatteryResolutionInput(device: device, sourceDeviceID: sourceDeviceID, cachedDevices: cachedDevices, cachedStateByDeviceID: cachedStateByDeviceID, reconnectSeedStateByDeviceID: reconnectSeedStateByDeviceID, unreachableDeviceIDs: unreachableDeviceIDs))
    }

    /// Inputs for resolving the battery percent that drives a device's battery-meter lighting.
    struct SoftwareLightingBatteryResolutionInput {
        let device: MouseDevice?
        var sourceDeviceID: String?
        let cachedDevices: [MouseDevice]
        let cachedStateByDeviceID: [String: MouseState]
        var reconnectSeedStateByDeviceID: [String: MouseState] = [:]
        var unreachableDeviceIDs: Set<String> = []
    }

    /// Battery resolution rule shared by the lighting engine and its tests.
    ///
    /// The device's own battery wins, falling back to its last known value while it reconnects. An
    /// explicitly selected source is honored even while offline, using only its current reading: a
    /// source that is no longer seen or reachable reports unavailable instead of its last value and
    /// is never replaced by another device's battery. Automatic selection (no explicit source) uses
    /// the lowest device ID that currently reports a battery and is reachable.
    static func resolveSoftwareLightingBatteryPercent(_ input: SoftwareLightingBatteryResolutionInput) -> Int? {
        guard let device = input.device else { return nil }
        if let own = input.cachedStateByDeviceID[device.id]?.battery_percent ?? input.reconnectSeedStateByDeviceID[device.id]?.battery_percent { return own }
        guard isBatteryFollowAccessory(device) else { return nil }
        if let sourceDeviceID = input.sourceDeviceID {
            guard !input.unreachableDeviceIDs.contains(sourceDeviceID) else { return nil }
            return input.cachedStateByDeviceID[sourceDeviceID]?.battery_percent
        }
        return input.cachedDevices.filter { $0.id != device.id && !input.unreachableDeviceIDs.contains($0.id) }.sorted { $0.id < $1.id }.compactMap { input.cachedStateByDeviceID[$0.id]?.battery_percent }.first
    }

    static func isBatteryFollowAccessory(_ device: MouseDevice) -> Bool { DeviceProfiles.resolve(vendorID: device.vendor_id, productID: device.product_id, transport: device.transport)?.formFactor == .accessory }

    private func recordUSBControlAvailability(_ availability: USBControlAvailability, for deviceID: String, updatedAt: Date, publishSnapshot: Bool) {
        let previousAvailability = usbControlAvailabilityByDeviceID[deviceID]
        guard usbControlAvailabilityByDeviceID[deviceID] != availability else {
            if publishSnapshot { publishSnapshotIfService() }
            return
        }
        launchProfile.invalidate(deviceID: deviceID)
        usbControlAvailabilityByDeviceID[deviceID] = availability
        if availability.blocksUSBControlInteraction { batteryRuntimeEstimator.interrupt(deviceID: deviceID) }
        batteryConnectionGenerationByDeviceID[deviceID, default: 0] &+= 1
        AppLog.debug("Backend", "usbControlAvailability device=\(deviceID) availability=\(availability.rawValue)")
        publishStateUpdate(.usbControlAvailability(deviceID: deviceID, availability: availability, updatedAt: updatedAt))
        refreshSoftwareLightingBatteryPercents()
        if previousAvailability != .receiverPresentMouseReachable, availability == .receiverPresentMouseReachable { scheduleSoftwareLightingUSBRecovery(for: deviceID) }
        if publishSnapshot { publishSnapshotIfService() }
    }

    private func scheduleSoftwareLightingUSBRecovery(for deviceID: String) {
        guard let status = softwareLightingStatusByDeviceID[deviceID], status.state == .running || status.state == .suspended else { return }
        Task { [weak self] in await self?.recoverSoftwareLightingAfterUSBReachable(deviceID: deviceID) }
    }

    private func recoverSoftwareLightingAfterUSBReachable(deviceID: String) async {
        guard let device = cachedDevices.first(where: { $0.id == deviceID }), device.transport == .usb else { return }
        let batteryPercent = softwareLightingBatteryPercent(for: device, sourceDeviceID: softwareLightingStatusByDeviceID[deviceID]?.request?.batterySourceDeviceID)

        do {
            let resumedStatus = try await softwareLightingEngine.resumeIfNeeded(device: device, batteryPercent: batteryPercent)
            let status: SoftwareLightingEngineStatus?
            if let resumedStatus { status = resumedStatus } else { status = try await softwareLightingEngine.reassertIfRunning(device: device, batteryPercent: batteryPercent) }
            if let status { handleSoftwareLightingStatus(status) }
        } catch { AppLog.warning("Backend", "software lighting USB recovery failed device=\(deviceID): \(error.localizedDescription)") }
    }

    private func publishStateUpdate(_ update: BackendStateUpdate) { stateUpdatesStream.yield(update) }

    @discardableResult private func refreshCachedDevicesAfterPresenceChange(observedAt: Date, event: HIDDevicePresenceEvent, confirming firstScan: [MouseDevice]? = nil) async -> [MouseDevice]? {
        guard !isHardwareAccessPaused else {
            needsPresenceRefresh = true
            return nil
        }
        do {
            let previousIDs = Set(cachedDevices.map(\.id))
            let devices = try await discoverDevices()
            guard !Task.isCancelled else { return nil }
            // A poll can change the cache between these scans. Publish if either view needs updating.
            let inventory = Set(devices)
            let publishList = firstScan.map { Set($0) != inventory || Set(cachedDevices) != inventory } ?? true
            let newBluetoothConnection = event.transport == .bluetooth && event.change == .connected && firstScan?.contains(where: { $0.id == event.deviceID }) != true
            // Only the initial connect notification can signal a replug with the same visible ID.
            // Devices appearing on the follow-up are restored through ordinary list additions.
            let reconnectedIDs: Set<String> = event.change == .connected && firstScan == nil ? [event.deviceID] : []
            updateCachedDevices(devices, updatedAt: observedAt, publishUpdate: publishList, reconnectedDeviceIDs: event.transport == .bluetooth ? reconnectedIDs : nil)
            let bluetoothDevicesToWarm = devices.filter { $0.transport == .bluetooth && (!previousIDs.contains($0.id) || (newBluetoothConnection && $0.id == event.deviceID)) }
            scheduleBluetoothWarmups(for: bluetoothDevicesToWarm)
            for device in bluetoothDevicesToWarm { promoteReconnectSeedIfAvailable(deviceID: device.id, updatedAt: observedAt) }
            publishSnapshotIfService()
            return devices
        } catch {
            AppLog.warning("Backend", "device presence refresh failed: \(error.localizedDescription)")
            return nil
        }
    }

    func updateCachedDevices(_ devices: [MouseDevice], updatedAt: Date, publishUpdate: Bool, reconnectedDeviceIDs: Set<String>? = nil) {
        let previousIDs = Set(cachedDevices.map(\.id))
        let nextIDs = Set(devices.map(\.id))
        purgeCaches(forRemovedDeviceIDs: previousIDs.subtracting(nextIDs))
        cachedDevices = devices
        cachedDevicesAt = updatedAt
        refreshSoftwareLightingBatteryPercents()
        if publishUpdate { publishStateUpdate(.deviceList(devices, updatedAt: updatedAt, reconnectedDeviceIDs: reconnectedDeviceIDs)) }
        resumeSuspendedSoftwareLighting(for: devices)
    }

    private func invalidateCachedTelemetry(for deviceID: String) {
        lastChargingReportByDeviceID.removeValue(forKey: deviceID)
        batteryRuntimeEstimator.interrupt(deviceID: deviceID)
        batteryConnectionGenerationByDeviceID[deviceID, default: 0] &+= 1
        if let cached = cachedStateByDeviceID[deviceID] { reconnectSeedStateByDeviceID[deviceID] = cached }
        cachedDevicesAt = nil
        cachedStateByDeviceID.removeValue(forKey: deviceID)
        cachedStateAtByDeviceID.removeValue(forKey: deviceID)
        cachedFastByDeviceID.removeValue(forKey: deviceID)
        cachedFastAtByDeviceID.removeValue(forKey: deviceID)
        softwareLightingUSBReachabilityProbeAtByDeviceID.removeValue(forKey: deviceID)
        bluetoothControlReadyDeviceIDs.remove(deviceID)
        refreshSoftwareLightingBatteryPercents()
    }

    /// Re-pushes the resolved battery percent to every running battery-meter accessory after a
    /// device list or telemetry change, so a meter follows a source that is currently seen instead
    /// of retaining the value of a device that disappeared.
    private func refreshSoftwareLightingBatteryPercents() {
        let updates = cachedDevices.compactMap { device -> (deviceID: String, percent: Int?)? in
            guard Self.isBatteryFollowAccessory(device), let status = softwareLightingStatusByDeviceID[device.id], status.state != .stopped else { return nil }
            return (device.id, softwareLightingBatteryPercent(for: device, sourceDeviceID: status.request?.batterySourceDeviceID))
        }
        guard !updates.isEmpty else { return }
        Task { [softwareLightingEngine] in for update in updates { await softwareLightingEngine.updateBatteryPercent(deviceID: update.deviceID, batteryPercent: update.percent) } }
    }

    private func purgeCaches(forRemovedDeviceIDs removedDeviceIDs: Set<String>) {
        guard !removedDeviceIDs.isEmpty else { return }
        for deviceID in removedDeviceIDs {
            lastChargingReportByDeviceID.removeValue(forKey: deviceID)
            batteryRuntimeEstimator.interrupt(deviceID: deviceID)
            launchProfile.invalidate(deviceID: deviceID)
            batteryConnectionGenerationByDeviceID[deviceID, default: 0] &+= 1
            cachedStateByDeviceID.removeValue(forKey: deviceID)
            cachedStateAtByDeviceID.removeValue(forKey: deviceID)
            cachedFastByDeviceID.removeValue(forKey: deviceID)
            cachedFastAtByDeviceID.removeValue(forKey: deviceID)
            softwareLightingUSBReachabilityProbeAtByDeviceID.removeValue(forKey: deviceID)
            cancelSoftwareLightingUSBHeartbeat(for: deviceID)
            usbControlAvailabilityByDeviceID.removeValue(forKey: deviceID)
            Task { [softwareLightingEngine] in _ = await softwareLightingEngine.suspend(deviceID: deviceID, message: "Device disconnected") }
        }
    }

    private func resumeSuspendedSoftwareLighting(for devices: [MouseDevice]) {
        guard !devices.isEmpty else { return }
        let recoveryInputs = devices.map { device in (device: device, batteryPercent: softwareLightingBatteryPercent(for: device, sourceDeviceID: softwareLightingStatusByDeviceID[device.id]?.request?.batterySourceDeviceID)) }
        Task { [softwareLightingEngine] in for input in recoveryInputs { _ = try? await softwareLightingEngine.resumeIfNeeded(device: input.device, batteryPercent: input.batteryPercent) } }
    }

    private func withProfileMutation<T: Sendable>(_ device: MouseDevice, operation: () async throws -> T) async rethrows -> T {
        launchProfile.invalidate(deviceID: device.id)
        profileMutationCount += 1
        defer { profileMutationCount -= 1 }
        return try await operation()
    }

    func clearLaunchProfile() { launchProfile = ServiceProfilePreparation() }

    func prepareLaunchProfile(device: MouseDevice, profileID: Int, retryFailed: Bool = false) {
        guard profileMutationCount == 0, let token = launchProfile.begin(device: device, profileID: profileID, retryFailed: retryFailed) else { return }
        Task { [client] in
            defer { launchProfile.end(token: token) }
            do {
                let inventory = try await client.listOnboardProfiles(device: device)
                guard inventory.activeProfileID == profileID, launchProfile.token == token else { return }
                let profile = try await client.readOnboardProfile(device: device, profileID: profileID)
                guard launchProfile.token == token else { return }
                let named = await inventory.fillingMissingNames { slot in
                    if slot == profileID { return profile.metadata }
                    return try await client.readOnboardProfileMetadata(device: device, profileID: slot)
                }
                launchProfile.finish(token: token, inventory: named, profile: profile)
            } catch { AppLog.debug("Service", "Launch profile unavailable device=\(device.id) error=\(error.localizedDescription)") }
        }
    }

    func preparedLaunchProfile() -> ServiceProfilePreparation { launchProfile }

    func updateServiceSelectedDeviceID(_ deviceID: String?, acknowledgedSelections: [Int32: UUID]) async {
        guard OpenSnekProcessRole.current.isService else { return }
        guard serviceSelectedDeviceID != deviceID || self.acknowledgedSelections != acknowledgedSelections else { return }
        serviceSelectedDeviceID = deviceID
        self.acknowledgedSelections = acknowledgedSelections
        publishSnapshotIfService()
    }

    func publishSnapshotIfService() {
        guard OpenSnekProcessRole.current.isService else { return }
        let liveIDs = Set(cachedDevices.map(\.id))
        publishStateUpdate(
            .snapshot(
                SharedServiceSnapshot(
                    devices: cachedDevices, stateByDeviceID: cachedStateByDeviceID.filter { liveIDs.contains($0.key) }, lastUpdatedByDeviceID: cachedStateAtByDeviceID.filter { liveIDs.contains($0.key) }, observedAtByDeviceID: latestObservedAtByDeviceID(liveIDs: liveIDs),
                    softwareLightingStatusByDeviceID: softwareLightingStatusByDeviceID.filter { liveIDs.contains($0.key) }, usbControlAvailabilityByDeviceID: usbControlAvailabilityByDeviceID.filter { liveIDs.contains($0.key) }, selectedDeviceID: serviceSelectedDeviceID,
                    acknowledgedSelections: acknowledgedSelections)))
    }

    private func latestObservedAtByDeviceID(liveIDs: Set<String>) -> [String: Date] {
        var observedAtByDeviceID = cachedStateAtByDeviceID.filter { liveIDs.contains($0.key) }
        for (deviceID, fastAt) in cachedFastAtByDeviceID where liveIDs.contains(deviceID) { if let existing = observedAtByDeviceID[deviceID] { observedAtByDeviceID[deviceID] = max(existing, fastAt) } else { observedAtByDeviceID[deviceID] = fastAt } }
        return observedAtByDeviceID
    }
}
