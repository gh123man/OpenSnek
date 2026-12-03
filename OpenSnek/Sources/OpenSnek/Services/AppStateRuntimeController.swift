import AppKit
import Foundation
import OpenSnekAppSupport
import OpenSnekCore

/// Coordinates app state runtime behavior.
@MainActor final class AppStateRuntimeController {
    /// Defines power state values.
    private enum PowerState {
        case active
        case sleeping
    }

    private static let serviceIdleFallbackFastDpiInterval: TimeInterval = 1.0

    private let environment: AppEnvironment
    private let deviceStore: DeviceStore
    private let runtimeStore: RuntimeStore
    @WeakBound("AppStateRuntimeController", dependency: "deviceController") private var deviceController: AppStateDeviceController

    private var runtimeTask: Task<Void, Never>?
    private var runtimeWaitTask: Task<Void, Never>?
    private var runtimeWaitInterrupted = false
    var openEditorWindow: (() -> Void)?
    private let editorWindows = NSHashTable<NSWindow>.weakObjects()
    private var editorReopenTimeout: Task<Void, Never>?
    private var canReopenViaService = false
    private var editorWindowClosed = false
    private var didStartRuntime = false
    private var compactMenuPresented = false
    private var compactInteractionUntil: Date?
    private var lastRefreshStatePollAt: Date = .distantPast
    private var lastDevicePresencePollAt: Date = .distantPast
    private var lastFastDpiPollAt: Date = .distantPast
    private var transientStatusUntil: Date?
    private(set) var isBackendReady = false
    var isInstallingUpdate: Bool { deviceStore.isInstallingUpdate }
    private var releaseCheckID = UUID()
    private var backendStateUpdatesBootstrapTask: Task<Void, Never>?
    private var backendStateUpdatesTask: Task<Void, Never>?
    private var remoteClientPresenceByProcessID: [Int32: RemoteClientPresenceState] = [:]
    private var serviceLocalSelectionOverrideDeviceID: String?
    private var pendingRemoteClientSelectionDeviceID: String?
    private var pendingRemoteClientSelectionRequestID: UUID?
    private var acknowledgedSelections: [Int32: UUID] = [:]
    private var lastRemoteClientPresencePingAt: Date = .distantPast
    private var statusItemTransientDpiResetTask: Task<Void, Never>?
    private var powerState: PowerState = .active
    private var wakePermissionTask: Task<Void, Never>?
    private var sleepGeneration = 0
    private var pendingWakePollAt: Date?
    var displaySleepState: DisplaySleepState { environment.displaySleepState }
    var isDisplayAsleep: Bool { displaySleepState.snapshot().isAsleep }
    var isHardwarePollingSuspended: Bool { isTearingDown || powerState == .sleeping || displaySleepState.snapshot().hardwareAccessPaused }
    private var systemWillSleepObserver: NSObjectProtocol?
    private var systemDidWakeObserver: NSObjectProtocol?
    private var screensDidSleepObserver: NSObjectProtocol?
    private var screensDidWakeObserver: NSObjectProtocol?
    private var launchAtStartupObserver: NSObjectProtocol?
    private var isTearingDown = false

    init(environment: AppEnvironment, deviceStore: DeviceStore, runtimeStore: RuntimeStore) {
        self.environment = environment
        self.deviceStore = deviceStore
        self.runtimeStore = runtimeStore
        launchAtStartupObserver = environment.serviceCoordinator.addLaunchAtStartupObserver { [weak self] in self?.syncLaunchAtStartupPreference() }
    }

    func tearDown() {
        isTearingDown = true
        editorReopenTimeout?.cancel()
        wakePermissionTask?.cancel()
        runtimeTask?.cancel()
        runtimeWaitTask?.cancel()
        runtimeWaitTask = nil
        runtimeWaitInterrupted = false
        backendStateUpdatesBootstrapTask?.cancel()
        backendStateUpdatesTask?.cancel()
        statusItemTransientDpiResetTask?.cancel()
        if let systemWillSleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(systemWillSleepObserver) }
        systemWillSleepObserver = nil
        if let systemDidWakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(systemDidWakeObserver) }
        systemDidWakeObserver = nil
        if let screensDidSleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(screensDidSleepObserver) }
        screensDidSleepObserver = nil
        if let screensDidWakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(screensDidWakeObserver) }
        screensDidWakeObserver = nil
        if let launchAtStartupObserver { environment.serviceCoordinator.removePreferencesObserver(launchAtStartupObserver) }
        launchAtStartupObserver = nil
    }

    func bind(deviceController: AppStateDeviceController) { _deviceController.bind(deviceController) }

    var compactStatusMessage: String? {
        guard let serviceStatusMessage = runtimeStore.serviceStatusMessage, let transientStatusUntil, Date() < transientStatusUntil else { return nil }
        return serviceStatusMessage
    }

    func setBackendReady(_ ready: Bool) { isBackendReady = ready }

    func refreshHIDAccessStatus(forceRefresh: Bool = false) async {
        let generation = sleepGeneration
        let status = await readHIDAccessStatus(forceRefresh: forceRefresh)
        guard generation == sleepGeneration, !isTearingDown else { return }
        applyHIDAccessStatus(status)
    }

    private func readHIDAccessStatus(forceRefresh: Bool) async -> HIDAccessStatus {
        if let backend = environment.backend as? any HIDAccessRefreshControllingBackend { return await backend.hidAccessStatus(forceRefresh: forceRefresh) }
        return await environment.backend.hidAccessStatus()
    }

    @discardableResult func applyHIDAccessStatus(_ status: HIDAccessStatus) -> Bool {
        let previous = runtimeStore.hidAccessStatus
        if previous.isDenied, status.authorization != .granted, !status.isDenied { return false }
        let changed = previous != status
        if changed { runtimeStore.hidAccessStatus = status }
        if status.isDenied {
            displaySleepState.setPermissionCheckBlocksHardware(true)
            if changed { deviceStore.errorMessage = PermissionSupport.hidAccessDeniedMessage }
        }
        guard status.authorization == .granted else { return changed }
        if previous.isDenied, deviceStore.errorMessage == PermissionSupport.hidAccessDeniedMessage { deviceStore.errorMessage = nil }
        guard powerState == .active, !isDisplayAsleep, wakePermissionTask == nil else { return changed }
        displaySleepState.setPermissionCheckBlocksHardware(false)
        if let now = pendingWakePollAt {
            pendingWakePollAt = nil
            resumeRuntimePolling(now: now)
        } else if previous.isDenied {
            lastDevicePresencePollAt = .distantPast
            lastRefreshStatePollAt = .distantPast
            lastFastDpiPollAt = .distantPast
            signalRuntimeWake()
            requestImmediateRuntimePoll(resetPollingDeadlines: false)
        }
        return changed
    }

    @discardableResult func recordHIDAccessDenial(_ error: Error) -> Bool {
        guard error.localizedDescription.contains(PermissionSupport.hidAccessDeniedMessage) else { return false }
        let status = HIDAccessStatus(authorization: .denied, hostLabel: runtimeStore.hidAccessStatus.hostLabel, bundleIdentifier: runtimeStore.hidAccessStatus.bundleIdentifier, detail: PermissionSupport.hidAccessDeniedMessage)
        if applyHIDAccessStatus(status) { Task { [weak self] in await self?.refreshHIDAccessStatus(forceRefresh: false) } }
        return true
    }

    func resetAllPermissions() async {
        guard !runtimeStore.isResettingPermissions else { return }

        runtimeStore.isResettingPermissions = true
        defer { runtimeStore.isResettingPermissions = false }

        do {
            let result = try PermissionSupport.resetAllPermissions(bundleIdentifier: runtimeStore.hidAccessStatus.bundleIdentifier)
            runtimeStore.permissionStatusMessage = "Permissions reset for \(result.bundleIdentifier). Re-enable Input Monitoring, then relaunch OpenSnek."
            PermissionSupport.openInputMonitoringSettings()
        } catch { runtimeStore.permissionStatusMessage = "Permission reset failed: \(error.localizedDescription)" }

        await refreshHIDAccessStatus(forceRefresh: true)
    }

    func resetAllLocalStorage() async -> Bool {
        guard !runtimeStore.isResettingLocalStorage else { return false }

        runtimeStore.isResettingLocalStorage = true
        defer { runtimeStore.isResettingLocalStorage = false }

        do {
            try AppLocalStorageResetter(backgroundServiceCoordinator: environment.serviceCoordinator).reset()

            environment.backend = LocalBridgeBackend.shared
            await restartBackendStateUpdates()
            isBackendReady = true
            await refreshHIDAccessStatus(forceRefresh: false)
            await deviceController.refreshDevices()

            runtimeStore.backgroundServiceEnabled = false
            runtimeStore.launchAtStartupEnabled = false
            runtimeStore.permissionStatusMessage = nil
            runtimeStore.serviceStatusMessage = nil
            runtimeStore.localStorageResetMessage = "Local storage cleared. Relaunch OpenSnek before reconnecting devices."
            transientStatusUntil = nil
            deviceStore.errorMessage = nil
            return true
        } catch {
            runtimeStore.localStorageResetMessage = "Local storage reset failed: \(error.localizedDescription)"
            return false
        }
    }

    func setCompactInteraction(until date: Date?) { compactInteractionUntil = date }

    func setTransientStatus(until date: Date?) { transientStatusUntil = date }

    func clearStatusItemTransientDpi(cancelTask: Bool = true) {
        if cancelTask { statusItemTransientDpiResetTask?.cancel() }
        statusItemTransientDpiResetTask = nil
        runtimeStore.statusItemTransientDpi = nil
    }

    func updateStatusItemTransientDpi(previous: MouseState?, next: MouseState, deviceID: String) {
        guard !isTearingDown else { return }
        guard environment.launchRole.isService else { return }
        guard deviceStore.selectedDeviceID == deviceID else { return }
        guard let previousDpi = resolvedDpi(from: previous), let nextDpi = resolvedDpi(from: next), previousDpi != nextDpi else { return }

        noteServiceDpiActivity()
        presentStatusItemTransientDpi(nextDpi)
    }

    var currentPollingProfile: PollingProfile { pollingProfile(at: Date()) }

    func effectiveFastDpiInterval(at now: Date) -> TimeInterval? {
        guard DeveloperRuntimeOptions.pollingEnabled() else { return nil }
        let activeFastPollingDeviceIDs = activeFastPollingDeviceIDs(at: now)
        guard !activeFastPollingDeviceIDs.isEmpty else { return nil }

        let profile = pollingProfile(at: now)
        if let fastInterval = profile.fastDpiInterval { return fastInterval }

        guard profile == .serviceIdle else { return nil }
        return Self.serviceIdleFallbackFastDpiInterval
    }

    func pollingProfile(at now: Date) -> PollingProfile {
        if !environment.launchRole.isService { return .foreground }
        if compactMenuPresented { return .serviceInteractive }
        if hasActiveRemoteClients(at: now) { return .serviceInteractive }
        if let compactInteractionUntil, now < compactInteractionUntil { return .serviceInteractive }
        return .serviceIdle
    }

    func activeFastPollingDeviceIDs(at now: Date) -> [String] {
        let liveIDs = Set(deviceStore.devices.map(\.id))
        var ordered: [String] = []
        var seen: Set<String> = []
        let remoteSelectedDeviceIDs = activeRemoteSelectedDeviceIDs(at: now)

        for deviceID in localFastPollingDeviceIDs(at: now) {
            guard liveIDs.contains(deviceID) else { continue }
            guard seen.insert(deviceID).inserted else { continue }
            ordered.append(deviceID)
        }

        for deviceID in remoteSelectedDeviceIDs {
            guard liveIDs.contains(deviceID) else { continue }
            guard let device = deviceStore.devices.first(where: { $0.id == deviceID }) else { continue }
            guard shouldFastPollSelectedDevice(device) else { continue }
            guard seen.insert(deviceID).inserted else { continue }
            ordered.append(deviceID)
        }

        return ordered
    }

    func serviceInteractivePriorityDeviceIDs(at now: Date = Date()) -> [String] {
        guard environment.launchRole.isService else { return [] }
        guard pollingProfile(at: now) == .serviceInteractive else { return [] }

        let liveIDs = Set(deviceStore.devices.map(\.id))
        if let serviceLocalSelectionOverrideDeviceID, liveIDs.contains(serviceLocalSelectionOverrideDeviceID) { return [serviceLocalSelectionOverrideDeviceID] }
        let remoteSelectedDeviceIDs = uniqueDeviceIDs(activeRemoteSelectedDeviceIDs(at: now))
        if !remoteSelectedDeviceIDs.isEmpty { return remoteSelectedDeviceIDs.filter { liveIDs.contains($0) } }

        if let selectedDeviceID = deviceStore.selectedDeviceID, liveIDs.contains(selectedDeviceID) { return [selectedDeviceID] }

        return Array(deviceStore.devices.prefix(1)).map(\.id)
    }

    /// Device IDs whose battery telemetry drives a running Battery Meter accessory. They are
    /// refreshed alongside the selected device so a meter notices its source going unreachable even
    /// while that source is not selected.
    func softwareLightingBatterySourceDeviceIDs() -> [String] { Self.softwareLightingBatterySourceDeviceIDs(statuses: deviceStore.softwareLightingStatusByDeviceID, devices: deviceStore.devices, stateByDeviceID: deviceStore.stateByDeviceID) }

    nonisolated static func softwareLightingBatterySourceDeviceIDs(statuses: [String: SoftwareLightingEngineStatus], devices: [MouseDevice], stateByDeviceID: [String: MouseState]) -> [String] {
        let runningMeters = statuses.values.filter { $0.state == .running }.compactMap(\.request).filter { $0.presetID == .batteryMeter }
        guard !runningMeters.isEmpty else { return [] }
        let liveIDs = Set(devices.map(\.id))
        var sourceIDs = Set(runningMeters.compactMap(\.batterySourceDeviceID))
        // Automatic selection can follow any connected device with a battery reading.
        if runningMeters.contains(where: { $0.batterySourceDeviceID == nil }) { sourceIDs.formUnion(devices.filter { stateByDeviceID[$0.id]?.battery_percent != nil }.map(\.id)) }
        return sourceIDs.intersection(liveIDs).sorted()
    }

    func preferredServiceSelectedDeviceID(availableDeviceIDs: Set<String>, currentSelectedDeviceID: String?, now: Date = Date()) -> String? {
        guard environment.launchRole.isService else { return nil }

        if let serviceLocalSelectionOverrideDeviceID, serviceLocalSelectionOverrideDeviceID == currentSelectedDeviceID, availableDeviceIDs.contains(serviceLocalSelectionOverrideDeviceID) { return currentSelectedDeviceID }

        let remoteSelectedDeviceIDs = uniqueDeviceIDs(activeRemoteSelectedDeviceIDs(at: now))
        guard !remoteSelectedDeviceIDs.isEmpty else { return nil }

        if let currentSelectedDeviceID, remoteSelectedDeviceIDs.contains(currentSelectedDeviceID) { return currentSelectedDeviceID }

        if let firstLiveRemoteSelection = remoteSelectedDeviceIDs.first(where: availableDeviceIDs.contains) { return firstLiveRemoteSelection }

        return remoteSelectedDeviceIDs.first
    }

    func shouldAllowServiceSelectionFocusOnActivity(deviceID: String, now: Date = Date()) -> Bool {
        guard environment.launchRole.isService else { return true }
        let remoteSelectedDeviceIDs = Set(activeRemoteSelectedDeviceIDs(at: now))
        guard !remoteSelectedDeviceIDs.isEmpty else { return true }
        return remoteSelectedDeviceIDs.contains(deviceID)
    }

    /// Records an explicit device pick made from the service menu bar. The pick outranks remote
    /// client presence for selection and fast polling until a remote client changes its own
    /// selection.
    func noteServiceLocalSelection(deviceID: String?) {
        guard environment.launchRole.isService else { return }
        serviceLocalSelectionOverrideDeviceID = deviceID
    }

    /// Publishes the service's selected device so a newly launched app window can open on the
    /// same device the menu bar is showing.
    func publishServiceSelectedDevice() {
        guard environment.launchRole.isService else { return }
        let selectedDeviceID = deviceStore.selectedDeviceID
        let acknowledgments = acknowledgedSelections
        Task { await environment.backend.updateServiceSelectedDeviceID(selectedDeviceID, acknowledgedSelections: acknowledgments) }
    }

    /// Records a device pick made in a remote client window. The pick must survive snapshots the
    /// service published before it processed the pick.
    func noteRemoteClientSelection(deviceID: String) {
        guard environment.usesRemoteServiceTransport else { return }
        pendingRemoteClientSelectionDeviceID = deviceID
        pendingRemoteClientSelectionRequestID = UUID()
    }

    /// Resolves the selected device advertised by a service snapshot. Returns nil when the
    /// snapshot predates the client's own pick and must not override it.
    func preferredClientSelectedDeviceID(snapshot: SharedServiceSnapshot, availableDeviceIDs: Set<String>) -> String? {
        guard environment.usesRemoteServiceTransport else { return nil }
        guard let snapshotSelectedDeviceID = snapshot.selectedDeviceID, availableDeviceIDs.contains(snapshotSelectedDeviceID) else { return nil }
        if let pendingSelection = pendingRemoteClientSelectionDeviceID, availableDeviceIDs.contains(pendingSelection) {
            if let acknowledgments = snapshot.acknowledgedSelections {
                let processID = Int32(ProcessInfo.processInfo.processIdentifier)
                guard let requestID = pendingRemoteClientSelectionRequestID, acknowledgments[processID] == requestID else { return nil }
            } else {
                // Older services cannot acknowledge individual picks; retain the local selection until echoed.
                guard pendingSelection == snapshotSelectedDeviceID else { return nil }
            }
        }
        pendingRemoteClientSelectionDeviceID = nil
        pendingRemoteClientSelectionRequestID = nil
        return snapshotSelectedDeviceID
    }

    func recordRemoteClientPresence(_ presence: CrossProcessClientPresence, now: Date = Date()) {
        guard environment.launchRole.isService else { return }
        guard presence.sourceProcessID > 0 else { return }
        let hadActiveRemoteClients = hasActiveRemoteClients(at: now)
        pruneExpiredRemoteClientPresence(now: now)
        let previous = remoteClientPresenceByProcessID[presence.sourceProcessID]
        remoteClientPresenceByProcessID[presence.sourceProcessID] = RemoteClientPresenceState(expiresAt: now.addingTimeInterval(2.5), selectedDeviceID: presence.selectedDeviceID)
        let selectedDeviceChanged = previous?.selectedDeviceID != presence.selectedDeviceID
        // A remote client deliberately picking a device hands selection authority back. A client
        // booting up and announcing its default (or no) selection is not a pick.
        // A pending user pick also travels with heartbeats so reconnecting can finish its
        // acknowledgment without turning ordinary presence updates into new selections.
        let hasPendingSelection = presence.selectionRequestID.map { acknowledgedSelections[presence.sourceProcessID] != $0 } ?? false
        if presence.isExplicitSelection || hasPendingSelection {
            serviceLocalSelectionOverrideDeviceID = nil
            if let requestID = presence.selectionRequestID { acknowledgedSelections[presence.sourceProcessID] = requestID }
            // Resolve the pick before publishing its acknowledgment, even if A -> B -> A leaves
            // the service on A. Device identity alone cannot acknowledge a particular user pick.
            _ = deviceController.applyDeviceList(deviceStore.devices, source: "clientSelection")
            publishServiceSelectedDevice()
        }
        if !hadActiveRemoteClients || selectedDeviceChanged { requestImmediateRuntimePoll(resetPollingDeadlines: true) }
    }

    func clearRemoteClientPresence(processID: Int32, now: Date = Date()) {
        guard environment.launchRole.isService else { return }
        guard remoteClientPresenceByProcessID.removeValue(forKey: processID) != nil else { return }
        acknowledgedSelections.removeValue(forKey: processID)
        pruneExpiredRemoteClientPresence(now: now)
        requestImmediateRuntimePoll(resetPollingDeadlines: true)
    }

    func installPowerObservers(displaysAreAsleep: () -> Bool = DisplaySleepState.allOnlineDisplaysAreAsleep) {
        guard screensDidWakeObserver == nil else { return }
        let notificationCenter = NSWorkspace.shared.notificationCenter

        systemWillSleepObserver = notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in Task { @MainActor [weak self] in self?.handleSystemWillSleep() } }

        systemDidWakeObserver = notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in Task { @MainActor [weak self] in self?.handleSystemDidWake() } }

        screensDidSleepObserver = notificationCenter.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in Task { @MainActor [weak self] in self?.handleDisplayDidSleep() } }

        screensDidWakeObserver = notificationCenter.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in Task { @MainActor [weak self] in self?.handleDisplayDidWake() } }
        displaySleepState.setAsleep(displaysAreAsleep())
    }

    func restartBackendStateUpdates() async {
        guard !isTearingDown else { return }
        backendStateUpdatesTask?.cancel()
        let backend = environment.backend
        if let sleepAwareBackend = backend as? any DisplaySleepStateReceivingBackend { await sleepAwareBackend.setDisplaySleepState(displaySleepState) }
        let stream = await backend.stateUpdates()
        canReopenViaService = await (backend as? IPCDeviceBackend)?.supportsWindowReopen == true
        backendStateUpdatesTask = Task { [weak self] in
            for await update in stream {
                guard !Task.isCancelled else { break }
                guard let self, !self.isTearingDown else { break }
                await self.handleBackendStateUpdate(update)
            }
            guard !Task.isCancelled, let self, environment.backend === backend else { return }
            canReopenViaService = false
            if editorWindowClosed { NSApp.terminate(nil) }
        }
    }

    func scheduleBackendStateUpdatesBootstrap() {
        guard !isTearingDown, backendStateUpdatesBootstrapTask == nil else { return }
        backendStateUpdatesBootstrapTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { backendStateUpdatesBootstrapTask = nil }
            await restartBackendStateUpdates()
        }
    }

    func ensureBackendStateUpdatesStarted() async { if let backendStateUpdatesBootstrapTask { await backendStateUpdatesBootstrapTask.value } }

    private func handleBackendStateUpdate(_ update: BackendStateUpdate) async {
        guard !isTearingDown, isBackendReady else { return }
        switch update {
        case .deviceList(let devices, let updatedAt, let reconnectedDeviceIDs): await deviceController.handleBackendDeviceListUpdate(devices, updatedAt: updatedAt, reconnectedDeviceIDs: reconnectedDeviceIDs)
        case .snapshot(let snapshot):
            guard environment.usesRemoteServiceTransport else { return }
            deviceController.applyRemoteServiceSnapshot(snapshot)
        case .dpiTransportStatus(let deviceID, let status, let updatedAt): deviceController.applyBackendDpiTransportStatusUpdate(deviceID: deviceID, status: status, updatedAt: updatedAt)
        case .softwareLightingStatus(let deviceID, let status, let updatedAt): deviceController.applyBackendSoftwareLightingStatusUpdate(deviceID: deviceID, status: status, updatedAt: updatedAt)
        case .usbControlAvailability(let deviceID, let availability, let updatedAt): deviceController.applyBackendUSBControlAvailabilityUpdate(deviceID: deviceID, availability: availability, updatedAt: updatedAt)
        case .deviceState(let deviceID, let updatedState, let updatedAt): deviceController.applyBackendDeviceStateUpdate(deviceID: deviceID, state: updatedState, updatedAt: updatedAt)
        case .chargingChanged(let deviceID, let charging, let updatedAt): deviceController.applyChargingUpdate(deviceID: deviceID, charging: charging, updatedAt: updatedAt)
        case .hidAccessStatus(let status): applyHIDAccessStatus(status)
        case .openMainWindowRequested: _ = reopenEditorIfClosed()
        case .openSettingsRequested:
            guard environment.usesRemoteServiceTransport else { return }
            requestSettingsInEditor()
        }
    }

    private func resolvedDpi(from state: MouseState?) -> Int? {
        guard let state else { return nil }

        if let liveDpi = state.dpi?.x, liveDpi > 0 { return liveDpi }

        guard let values = state.dpi_stages.values, !values.isEmpty else { return nil }
        let active = max(0, min(values.count - 1, state.dpi_stages.active_stage ?? 0))
        return values[active]
    }

    private func presentStatusItemTransientDpi(_ dpi: Int) {
        guard dpi > 0 else { return }

        runtimeStore.statusItemTransientDpi = dpi
        statusItemTransientDpiResetTask?.cancel()
        let durationNanos = UInt64(max(0, runtimeStore.statusItemDpiDisplayDuration) * 1_000_000_000)
        statusItemTransientDpiResetTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(nanoseconds: durationNanos) } catch { return }

            self?.clearStatusItemTransientDpi(cancelTask: false)
        }
    }

    func start() async {
        guard !didStartRuntime else { return }
        didStartRuntime = true
        installPowerObservers()
        await ensureBackendStateUpdatesStarted()

        #if DEBUG
            let shouldSynchronizeLaunchAgent = !OpenSnekUITestSupport.forcesLocalBackend
        #else
            let shouldSynchronizeLaunchAgent = true
        #endif
        if shouldSynchronizeLaunchAgent { do { try environment.serviceCoordinator.synchronizeLaunchAgentIfNeeded() } catch { AppLog.warning("Service", "launch agent sync failed: \(error.localizedDescription)") } }

        if environment.launchRole.isService {
            environment.serviceCoordinator.launchPresentationProvider = { [weak self] in
                guard let self, powerState == .active else { return nil }
                let prepared = await (environment.backend as? LocalBridgeBackend)?.preparedLaunchProfile() ?? ServiceProfilePreparation()
                return deviceController.makeLaunchPresentation(prepared: prepared, hidAccess: runtimeStore.hidAccessStatus)
            }
            do {
                try await environment.serviceCoordinator.registerServiceHostIfNeeded(
                    backend: LocalBridgeBackend.shared, remoteClientPresenceHandler: { [weak self] presence in await MainActor.run { self?.recordRemoteClientPresence(presence) } },
                    remoteClientDisconnectHandler: { [weak self] processID in await MainActor.run { self?.clearRemoteClientPresence(processID: processID) } })
            } catch { runtimeStore.serviceStatusMessage = "Service host failed: \(error.localizedDescription)" }
            isBackendReady = true
        } else if let backend = environment.backend as? IPCDeviceBackend, await backend.ping() {
            // The menu handoff already attached the live subscription before the window appeared.
            isBackendReady = true
        } else {
            await configureBackendForCurrentPreferences()
        }

        await refreshHIDAccessStatus(forceRefresh: false)

        if environment.usesRemoteServiceTransport {
            await bootstrapRemoteStateIfNeeded()
            sendRemoteClientPresence()
        } else {
            await deviceController.refreshDevices()
        }
        if !environment.launchRole.isService { await checkForUpdates(now: Date()) }

        startRuntimePolling()
    }

    private func startRuntimePolling() {
        guard !editorWindowClosed, runtimeTask == nil else { return }
        runtimeTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                await self.pollRuntimeOnce()
                guard !Task.isCancelled else { break }
                let sleepInterval = self.runtimeSleepInterval(after: Date())
                await self.waitForNextRuntimePoll(interval: sleepInterval)
            }
        }
    }

    func setCompactMenuPresented(_ isPresented: Bool) {
        let presentationChanged = compactMenuPresented != isPresented
        compactMenuPresented = isPresented
        if isPresented {
            compactInteractionUntil = Date().addingTimeInterval(3.0)
            if presentationChanged {
                requestImmediateRuntimePoll(resetPollingDeadlines: true)
                Task { await prepareMenuLaunchProfile(retryFailed: true) }
            }
        }
    }

    func setBackgroundServiceEnabled(_ enabled: Bool) async {
        guard !isInstallingUpdate else { return }
        runtimeStore.backgroundServiceEnabled = enabled
        environment.serviceCoordinator.setBackgroundServiceEnabled(enabled)
        if !enabled, runtimeStore.launchAtStartupEnabled { setLaunchAtStartupEnabled(false) }

        if enabled {
            do {
                await replaceBackend(try await environment.serviceCoordinator.connectOrLaunchService())
                await restartBackendStateUpdates()
                isBackendReady = true
                await refreshHIDAccessStatus(forceRefresh: false)
                runtimeStore.serviceStatusMessage = "Menu bar service connected"
                transientStatusUntil = Date().addingTimeInterval(3.0)
                deviceStore.errorMessage = nil
            } catch {
                await replaceBackend(LocalBridgeBackend.shared)
                await restartBackendStateUpdates()
                isBackendReady = true
                await refreshHIDAccessStatus(forceRefresh: false)
                runtimeStore.backgroundServiceEnabled = false
                environment.serviceCoordinator.setBackgroundServiceEnabled(false)
                deviceStore.errorMessage = "Background service unavailable: \(error.localizedDescription)"
            }
        } else {
            await replaceBackend(LocalBridgeBackend.shared)
            await restartBackendStateUpdates()
            isBackendReady = true
            await refreshHIDAccessStatus(forceRefresh: false)
            if environment.launchRole.isService {
                environment.serviceCoordinator.stopCurrentServiceHostIfNeeded()
                NSApp.terminate(nil)
                return
            } else {
                environment.serviceCoordinator.stopServiceProcess()
            }
            runtimeStore.serviceStatusMessage = "Menu bar service stopped"
            transientStatusUntil = Date().addingTimeInterval(3.0)
        }

        if environment.usesRemoteServiceTransport {
            await bootstrapRemoteStateIfNeeded()
            sendRemoteClientPresence()
        } else {
            await deviceController.refreshDevices()
        }
    }

    func setLaunchAtStartupEnabled(_ enabled: Bool) {
        do {
            try environment.serviceCoordinator.setLaunchAtStartupEnabled(enabled)
            runtimeStore.launchAtStartupEnabled = enabled
        } catch {
            deviceStore.errorMessage = "Launch at startup failed: \(error.localizedDescription)"
            runtimeStore.launchAtStartupEnabled = environment.serviceCoordinator.launchAtStartupEnabled
        }
    }

    private func prepareMenuLaunchProfile(retryFailed: Bool = false) async {
        guard environment.launchRole.isService, !isHardwarePollingSuspended, !hasActiveRemoteClients(at: Date()), let backend = environment.backend as? LocalBridgeBackend, let device = deviceStore.selectedDevice, deviceController.connectionState(for: device) == .connected,
            deviceController.editorController.supportsOnboardProfileCRUD(device: device), let active = deviceStore.state?.active_onboard_profile
        else { return }
        await backend.prepareLaunchProfile(device: device, profileID: active, retryFailed: retryFailed)
    }

    func keepEditorForReopen() -> Bool {
        guard canReopenViaService, openEditorWindow != nil, environment.usesRemoteServiceTransport, runtimeStore.backgroundServiceEnabled, !isInstallingUpdate else { return false }
        editorReopenTimeout?.cancel()
        editorReopenTimeout = nil
        editorWindowClosed = true
        runtimeTask?.cancel()
        runtimeTask = nil
        runtimeWaitTask?.cancel()
        runtimeWaitTask = nil
        runtimeWaitInterrupted = false
        AppLog.debug("App", "Closed editor window, keeping live service subscription")
        NSApp?.setActivationPolicy(.accessory)
        return true
    }

    func editorWindowDidAttach(_ window: NSWindow) {
        editorWindows.add(window)
        guard editorWindowClosed, !isTearingDown else { return }
        editorReopenTimeout?.cancel()
        editorReopenTimeout = nil
        editorWindowClosed = false
        NSApp?.setActivationPolicy(.regular)
        startRuntimePolling()
        sendRemoteClientPresence()
    }

    func editorWindowDidDetach(_ window: NSWindow) { editorWindows.remove(window) }

    @discardableResult func reopenEditorIfClosed() -> Bool {
        guard editorWindowClosed, let openEditorWindow else { return false }
        guard editorReopenTimeout == nil else { return true }
        AppLog.debug("App", "Reopening resident editor window")
        NSApp?.setActivationPolicy(.regular)
        // SwiftUI can attach the new window during openWindow or on a later turn.
        editorReopenTimeout = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            guard !Task.isCancelled, let self else { return }
            editorReopenTimeout = nil
            AppLog.warning("App", "Reopened editor window did not attach; allowing retry")
            NSApp?.setActivationPolicy(.accessory)
        }
        openEditorWindow()
        NSApp?.activate(ignoringOtherApps: true)
        return true
    }

    func requestSettingsInEditor() {
        runtimeStore.settingsRequested = true
        if reopenEditorIfClosed() { return }
        if let window = NSApp?.orderedWindows.first(where: editorWindows.contains) ?? editorWindows.anyObject {
            NSApp?.unhide(nil)
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        } else if let openEditorWindow {
            NSApp?.setActivationPolicy(.regular)
            openEditorWindow()
        } else {
            return
        }
        NSApp?.activate(ignoringOtherApps: true)
    }

    func openFullAppFromService() async { await environment.serviceCoordinator.launchFullAppProcess() }

    func openSettingsFromService() async {
        if environment.launchRole.isService, await environment.serviceCoordinator.requestOpenSettingsForConnectedClients() {
            await environment.serviceCoordinator.launchFullAppProcess()
            return
        }
        await environment.serviceCoordinator.launchFullAppProcess(arguments: ["--open-settings"])
    }

    func prepareForCurrentServiceProcessTermination() { environment.serviceCoordinator.stopCurrentServiceHostIfNeeded() }

    func terminateServiceProcess() {
        environment.serviceCoordinator.terminateOtherRunningApplicationInstances()
        prepareForCurrentServiceProcessTermination()
        NSApp.terminate(nil)
    }

    func remoteClientPresence(explicit: Bool = false) -> CrossProcessClientPresence {
        CrossProcessClientPresence(sourceProcessID: Int32(ProcessInfo.processInfo.processIdentifier), selectedDeviceID: deviceStore.selectedDeviceID, isExplicitSelection: explicit, selectionRequestID: pendingRemoteClientSelectionRequestID)
    }

    func sendRemoteClientPresence(explicit: Bool = false) {
        guard environment.usesRemoteServiceTransport, !editorWindowClosed else { return }
        lastRemoteClientPresencePingAt = Date()
        let presence = remoteClientPresence(explicit: explicit)
        Task { await environment.backend.updateRemoteClientPresence(presence) }
    }

    func handleSystemWillSleep(now: Date = Date()) {
        guard powerState != .sleeping else { return }
        suspendForSleep()
        powerState = .sleeping
        if environment.launchRole.isService, let backend = environment.backend as? LocalBridgeBackend { Task { await backend.clearLaunchProfile() } }
        compactMenuPresented = false
        compactInteractionUntil = nil
        remoteClientPresenceByProcessID.removeAll()
        clearStatusItemTransientDpi()
        lastDevicePresencePollAt = now
        lastRefreshStatePollAt = now
        lastFastDpiPollAt = now
        lastRemoteClientPresencePingAt = now
        AppLog.info("Power", "system sleep detected; suspending runtime polling")
    }

    func handleSystemDidWake(now: Date = Date()) {
        guard powerState == .sleeping else { return }
        powerState = .active
        pruneExpiredRemoteClientPresence(now: now)
        if !isDisplayAsleep { checkPermissionOnWake(now: now) }
    }

    func handleDisplayDidSleep() {
        guard !isDisplayAsleep else { return }
        displaySleepState.setAsleep(true)
        suspendForSleep()
        AppLog.info("Power", "display sleep detected; suspending runtime polling")
    }

    func handleDisplayDidWake(now: Date = Date()) {
        guard isDisplayAsleep else { return }
        // Displays may already have been asleep when observers were installed.
        displaySleepState.setPermissionCheckBlocksHardware(true)
        displaySleepState.setAsleep(false)
        if powerState == .active { checkPermissionOnWake(now: now) }
    }

    private func suspendForSleep() {
        sleepGeneration += 1
        wakePermissionTask?.cancel()
        wakePermissionTask = nil
        pendingWakePollAt = nil
        displaySleepState.setPermissionCheckBlocksHardware(true)
    }

    private func checkPermissionOnWake(now: Date) {
        sleepGeneration += 1
        pendingWakePollAt = now
        wakePermissionTask = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            let status = await readHIDAccessStatus(forceRefresh: false)
            guard !Task.isCancelled else { return }
            wakePermissionTask = nil
            applyHIDAccessStatus(status)
        }
    }

    private func resumeRuntimePolling(now: Date) {
        lastDevicePresencePollAt = .distantPast
        lastRefreshStatePollAt = .distantPast
        lastFastDpiPollAt = .distantPast
        lastRemoteClientPresencePingAt = .distantPast
        signalRuntimeWake()

        Task { @MainActor [weak self] in
            guard let self else { return }
            guard !isHardwarePollingSuspended else { return }
            if !DeveloperRuntimeOptions.pollingEnabled(), let backend = environment.backend as? LocalBridgeBackend, await backend.hasDeferredPresenceWork, !isHardwarePollingSuspended { await deviceController.pollDevicePresence() }
            await self.pollRuntimeOnce(now: now)
        }
    }

    private func configureBackendForCurrentPreferences() async {
        #if DEBUG
            if OpenSnekUITestSupport.forcesLocalBackend {
                await replaceBackend(LocalBridgeBackend.shared)
                await restartBackendStateUpdates()
                isBackendReady = true
                await refreshHIDAccessStatus(forceRefresh: false)
                return
            }
        #endif
        do {
            await replaceBackend(try await environment.serviceCoordinator.makeBackendForCurrentMode())
            await restartBackendStateUpdates()
            isBackendReady = true
            await refreshHIDAccessStatus(forceRefresh: false)
            if runtimeStore.backgroundServiceEnabled {
                runtimeStore.serviceStatusMessage = "Menu bar service connected"
                transientStatusUntil = Date().addingTimeInterval(2.0)
            }
        } catch {
            await replaceBackend(LocalBridgeBackend.shared)
            await restartBackendStateUpdates()
            isBackendReady = true
            await refreshHIDAccessStatus(forceRefresh: false)
            deviceStore.errorMessage = "Background service unavailable: \(error.localizedDescription)"
        }
    }

    private func replaceBackend(_ backend: any DeviceBackend) async {
        let previousBackend = environment.backend
        if previousBackend.usesRemoteServiceTransport != backend.usesRemoteServiceTransport {
            let stoppedStatuses = await previousBackend.stopAllSoftwareLighting()
            for status in stoppedStatuses { deviceStore.softwareLightingStatusByDeviceID[status.deviceID] = status }
        }
        environment.backend = backend
    }

    func checkForUpdates(now: Date = Date(), userInitiated: Bool = false) async {
        guard !environment.launchRole.isService, !isInstallingUpdate, deviceStore.updateCheckState != .checking else { return }
        guard userInitiated || ReleaseUpdateChecker.isPeriodicCheckDue(lastCheckedAt: environment.lastReleaseUpdateCheckAt, now: now) else { return }
        environment.lastReleaseUpdateCheckAt = now

        let usesDryRun = Self.usesReleaseUpdateDryRun()
        let channel = ReleaseChannel.selected(currentVersion: environment.currentAppVersion, preference: UserDefaults.standard.string(forKey: ReleaseChannel.defaultsKey))
        guard userInitiated || environment.shouldCheckForReleaseUpdates || usesDryRun || channel != .stable else { return }

        guard let currentVersion = environment.currentAppVersion, usesDryRun || ReleaseVersion.parse(currentVersion) != nil else {
            deviceStore.updateCheckState = .failed("The installed OpenSnek version is unavailable.")
            return
        }
        let checkMode: ReleaseUpdateCheckMode = usesDryRun ? .latestReleaseDryRun : .channel(channel)
        let checkID = releaseCheckID
        deviceStore.updateCheckState = .checking
        if case .failed = deviceStore.updateInstallState { deviceStore.resetUpdateInstallState() }

        do {
            let release = try await environment.releaseUpdateChecker.checkForUpdate(currentVersion: currentVersion, mode: checkMode)
            guard checkID == releaseCheckID else { return }
            deviceStore.availableUpdate = release
            deviceStore.updateCheckState = release == nil ? .upToDate : .idle
            if let release { AppLog.event("AppState", "update available current=\(currentVersion) latest=\(release.latestVersion)") }
        } catch {
            guard checkID == releaseCheckID else { return }
            deviceStore.updateCheckState = .failed(error.localizedDescription)
            AppLog.debug("AppState", "checkForUpdates failed: \(error.localizedDescription)")
        }
    }

    func installAvailableUpdate() async {
        guard let release = deviceStore.availableUpdate, deviceStore.updateCheckState != .checking, !isInstallingUpdate else { return }
        deviceStore.isInstallingUpdate = true
        defer { deviceStore.isInstallingUpdate = false }
        let shouldReconnectService = environment.usesRemoteServiceTransport
        do {
            deviceStore.updateInstallState = .checking
            try await environment.softwareUpdateInstaller.installLatestRelease(release) { [weak self] state in self?.deviceStore.updateInstallState = state }
            deviceStore.updateInstallState = .idle
        } catch { deviceStore.updateInstallState = .failed(error.localizedDescription) }
        if shouldReconnectService {
            // A canceled or failed update may have stopped the service. Rebuild the
            // backend and subscription using the newly published endpoint.
            await configureBackendForCurrentPreferences()
            await bootstrapRemoteStateIfNeeded(force: true)
        }
    }

    private static func usesReleaseUpdateDryRun() -> Bool { ReleaseUpdateChecker.currentBuildChannel() == .dev && DeveloperRuntimeOptions.releaseUpdateDryRunEnabled() }

    private func bootstrapRemoteStateIfNeeded(force: Bool = false) async {
        guard environment.usesRemoteServiceTransport else { return }
        if !force, !deviceStore.devices.isEmpty, deviceStore.state != nil { return }
        await deviceController.refreshDevices()
    }

    func waitForNextRuntimePoll(interval: TimeInterval) async {
        guard !isTearingDown, !Task.isCancelled else { return }
        if runtimeWaitInterrupted {
            runtimeWaitInterrupted = false
            return
        }
        guard interval > 0 else { return }
        let sleepNanos = UInt64((interval * 1_000_000_000).rounded())
        guard sleepNanos > 0 else { return }
        let sleeper = Task<Void, Never> { try? await Task.sleep(nanoseconds: sleepNanos) }
        runtimeWaitTask = sleeper
        defer { if runtimeWaitTask == sleeper { runtimeWaitTask = nil } }
        await sleeper.value
    }

    func signalRuntimeWake() {
        guard !isTearingDown else { return }
        if let runtimeWaitTask { runtimeWaitTask.cancel() } else { runtimeWaitInterrupted = true }
    }

    func runtimeSleepInterval(after now: Date) -> TimeInterval {
        if isHardwarePollingSuspended { return RuntimeWakeSchedule.suspendedForSleepInterval }
        let profile = pollingProfile(at: now)
        return RuntimeWakeSchedule.nextSleepInterval(
            RuntimeWakeSchedule.Context(
                now: now, profile: profile, refreshStateIntervalOverride: effectiveRefreshStateInterval(at: now, profile: profile), devicePresenceIntervalOverride: effectiveDevicePresenceInterval(at: now, profile: profile), fastDpiInterval: effectiveFastDpiInterval(at: now),
                usesRemoteServiceTransport: environment.usesRemoteServiceTransport, lastDevicePresencePollAt: lastDevicePresencePollAt, lastRefreshStatePollAt: lastRefreshStatePollAt, lastFastDpiPollAt: lastFastDpiPollAt, lastRemoteClientPresencePingAt: lastRemoteClientPresencePingAt,
                transientStatusUntil: transientStatusUntil, nextRemoteClientPresenceExpiry: remoteClientPresenceByProcessID.values.map(\.expiresAt).filter { $0 > now }.min()))
    }

    func pollRuntimeOnce(now: Date = Date()) async {
        guard !isInstallingUpdate else { return }
        guard !isTearingDown else { return }
        guard !isHardwarePollingSuspended, !editorWindowClosed else { return }
        let profile = pollingProfile(at: now)
        let effectiveDevicePresenceInterval = effectiveDevicePresenceInterval(at: now, profile: profile)
        let effectiveRefreshStateInterval = effectiveRefreshStateInterval(at: now, profile: profile)
        pruneExpiredRemoteClientPresence(now: now)
        if !environment.launchRole.isService { await checkForUpdates(now: now) }
        guard !isHardwarePollingSuspended else { return }

        if environment.usesRemoteServiceTransport {
            if now.timeIntervalSince(lastRemoteClientPresencePingAt) >= 1.0 {
                lastRemoteClientPresencePingAt = now
                await environment.backend.updateRemoteClientPresence(remoteClientPresence())
            }
            clearTransientStatusIfExpired(now: now)
            return
        }

        if DeveloperRuntimeOptions.pollingEnabled() {
            if now.timeIntervalSince(lastDevicePresencePollAt) >= effectiveDevicePresenceInterval {
                lastDevicePresencePollAt = now
                await deviceController.pollDevicePresence()
            }
            guard !isHardwarePollingSuspended else { return }

            if now.timeIntervalSince(lastRefreshStatePollAt) >= effectiveRefreshStateInterval {
                lastRefreshStatePollAt = now
                let batterySourceDeviceIDs = softwareLightingBatterySourceDeviceIDs()
                if environment.launchRole.isService {
                    if profile == .serviceInteractive {
                        let priorityDeviceIDs = uniqueDeviceIDs(serviceInteractivePriorityDeviceIDs(at: now) + batterySourceDeviceIDs)
                        if !priorityDeviceIDs.isEmpty { await deviceController.refreshDeviceStates(deviceIDs: priorityDeviceIDs) }
                    } else {
                        await deviceController.refreshAllDeviceStates()
                    }
                } else if batterySourceDeviceIDs.isEmpty {
                    await deviceController.refreshState()
                } else {
                    await deviceController.refreshDeviceStates(deviceIDs: uniqueDeviceIDs([deviceStore.selectedDeviceID].compactMap { $0 } + batterySourceDeviceIDs))
                }
            }

            guard !isHardwarePollingSuspended else { return }
            await deviceController.probeUnavailableUSBReceivers(now: now)
            guard !isHardwarePollingSuspended else { return }

            if let fastInterval = effectiveFastDpiInterval(at: now), now.timeIntervalSince(lastFastDpiPollAt) >= fastInterval {
                lastFastDpiPollAt = now
                await deviceController.refreshDpiFast()
            }
        }

        await prepareMenuLaunchProfile()
        clearTransientStatusIfExpired(now: now)
    }

    func effectiveRefreshStateInterval(at now: Date, profile: PollingProfile) -> TimeInterval {
        guard profile == .serviceIdle, shouldPrioritizeSelectedDeviceRecovery(at: now) else { return profile.refreshStateInterval }
        return PollingProfile.serviceInteractive.refreshStateInterval
    }

    func effectiveDevicePresenceInterval(at now: Date, profile: PollingProfile) -> TimeInterval {
        guard profile == .serviceIdle, shouldPrioritizeSelectedDeviceRecovery(at: now) else { return profile.devicePresenceInterval }
        return PollingProfile.serviceInteractive.devicePresenceInterval
    }

    private func shouldPrioritizeSelectedDeviceRecovery(at now: Date) -> Bool {
        guard !environment.usesRemoteServiceTransport else { return false }
        guard let selectedDevice = deviceStore.selectedDevice else { return false }
        let connectionState = deviceController.connectionState(for: selectedDevice)
        if connectionState != .connected { return true }
        guard deviceStore.state != nil else { return true }
        guard let lastUpdated = deviceController.lastUpdatedTimestamp(for: selectedDevice) else { return true }
        return now.timeIntervalSince(lastUpdated) > PollingProfile.serviceInteractive.refreshStateInterval
    }

    func developerTransportSettingsDidChange() async {
        if environment.usesRemoteServiceTransport {
            await deviceController.refreshDevices()
            sendRemoteClientPresence()
        } else {
            await deviceController.refreshDevices()
        }
        requestImmediateRuntimePoll(resetPollingDeadlines: true)
    }

    func updatePreferencesDidChange() async {
        // A pending result from the previous release channel must not become installable.
        releaseCheckID = UUID()
        deviceStore.availableUpdate = nil
        deviceStore.updateCheckState = .idle
        environment.lastReleaseUpdateCheckAt = nil
        await checkForUpdates()
    }

    private func clearTransientStatusIfExpired(now: Date) {
        if let transientStatusUntil, now >= transientStatusUntil {
            self.transientStatusUntil = nil
            if compactStatusMessage == nil { runtimeStore.serviceStatusMessage = nil }
        }
    }

    private func requestImmediateRuntimePoll(resetPollingDeadlines: Bool) {
        guard didStartRuntime else { return }
        if resetPollingDeadlines {
            lastDevicePresencePollAt = .distantPast
            lastRefreshStatePollAt = .distantPast
            lastFastDpiPollAt = .distantPast
        }
        Task { [weak self] in await self?.pollRuntimeOnce() }
    }

    private func noteServiceDpiActivity() {
        guard environment.launchRole.isService else { return }
        compactInteractionUntil = Date().addingTimeInterval(3.0)
        requestImmediateRuntimePoll(resetPollingDeadlines: false)
    }

    private func syncLaunchAtStartupPreference() { runtimeStore.launchAtStartupEnabled = environment.serviceCoordinator.launchAtStartupEnabled }

    private func hasActiveRemoteClients(at now: Date) -> Bool { remoteClientPresenceByProcessID.values.contains { $0.expiresAt > now } }

    private func activeRemoteSelectedDeviceIDs(at now: Date) -> [String] { remoteClientPresenceByProcessID.values.filter { $0.expiresAt > now }.compactMap(\.selectedDeviceID) }

    private func orderedLocalFastPollingDevices() -> [MouseDevice] {
        var ordered: [MouseDevice] = []
        var seen: Set<String> = []

        if let selectedDeviceID = deviceStore.selectedDeviceID, let selectedDevice = deviceStore.devices.first(where: { $0.id == selectedDeviceID }), seen.insert(selectedDeviceID).inserted { ordered.append(selectedDevice) }

        for device in deviceStore.devices where seen.insert(device.id).inserted { ordered.append(device) }

        return ordered
    }

    private func localFastPollingDeviceIDs(at now: Date) -> [String] {
        let orderedDevices = orderedLocalFastPollingDevices()
        guard !orderedDevices.isEmpty else { return [] }
        if environment.launchRole.isService {
            if pollingProfile(at: now) == .serviceInteractive {
                let priorityDeviceIDs = Set(serviceInteractivePriorityDeviceIDs(at: now))
                return orderedDevices.compactMap { device in
                    guard priorityDeviceIDs.contains(device.id) else { return nil }
                    return shouldFastPollSelectedDevice(device) ? device.id : nil
                }
            }

            return orderedDevices.compactMap { device in
                guard deviceController.allowsFastDpiPolling(for: device) else { return nil }
                switch deviceController.dpiUpdateTransportStatus(for: device) {
                case .pollingFallback: return device.id
                case .realTimeHID: return shouldMaintainIdleRealtimeWatchdog(for: device, now: now) ? device.id : nil
                case .unknown, .listening, .streamActive, .unsupported: return nil
                }
            }
        }
        guard !environment.usesRemoteServiceTransport else { return [] }
        if let selectedDeviceID = deviceStore.selectedDeviceID, let selectedDevice = orderedDevices.first(where: { $0.id == selectedDeviceID }) { return shouldFastPollSelectedDevice(selectedDevice) ? [selectedDeviceID] : [] }
        return Array(orderedDevices.prefix(1)).filter { shouldFastPollSelectedDevice($0) }.map(\.id)
    }

    private func shouldFastPollSelectedDevice(_ device: MouseDevice) -> Bool {
        guard deviceController.allowsFastDpiPolling(for: device) else { return false }
        switch deviceController.dpiUpdateTransportStatus(for: device) {
        case .unknown: return true
        case .pollingFallback: return true
        case .realTimeHID: return true
        case .listening, .streamActive, .unsupported: return false
        }
    }

    private func shouldMaintainIdleRealtimeWatchdog(for device: MouseDevice, now: Date) -> Bool {
        if device.transport == .bluetooth, deviceController.isPassiveBluetoothHeartbeatFresh(for: device, now: now) { return false }
        return true
    }

    private func uniqueDeviceIDs(_ deviceIDs: [String]) -> [String] {
        var ordered: [String] = []
        var seen: Set<String> = []
        for deviceID in deviceIDs where seen.insert(deviceID).inserted { ordered.append(deviceID) }
        return ordered
    }

    private func pruneExpiredRemoteClientPresence(now: Date) {
        guard !remoteClientPresenceByProcessID.isEmpty else { return }
        let expiredProcessIDs = remoteClientPresenceByProcessID.compactMap { processID, state in state.expiresAt <= now ? processID : nil }
        guard !expiredProcessIDs.isEmpty else { return }
        for processID in expiredProcessIDs { remoteClientPresenceByProcessID.removeValue(forKey: processID) }
    }
}
