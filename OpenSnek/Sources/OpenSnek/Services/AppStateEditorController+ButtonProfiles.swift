import Foundation
import OpenSnekAppSupport
import OpenSnekCore

/// Adds button profiles behavior to `AppStateEditorController`.
@MainActor extension AppStateEditorController {
    func hydrateButtonBindingsIfNeeded(device: MouseDevice) async {
        guard !isTearingDown else { return }
        guard !(device.transport == .bluetooth && supportsOnboardProfileCRUD(device: device)) else { return }
        let source = buttonProfileSource(for: device)
        if case .openSnekProfile = source {
            hydrateOpenSnekProfileBindings(device: device)
            return
        }
        await hydrateMouseSlotButtonBindingsIfNeeded(device: device, source: source)
    }

    private func hydrateOpenSnekProfileBindings(device: MouseDevice) {
        let bindings = currentSourceBindings(for: device)
        hydrateOpenSnekEditableBindings(device: device, bindings: bindings)
        ensureDefaultOpenSnekLiveBindingSource(for: device)
    }

    private func hydrateOpenSnekEditableBindings(device: MouseDevice, bindings: [Int: ButtonBindingDraft]) {
        guard !shouldPreserveLocalButtonWorkspace(device: device) else { return }
        guard hydratedButtonBindingsKey == nil || !bindingsEqual(editorStore.editableButtonBindings, bindings, device: device) else { return }
        editorStore.editableButtonBindings = bindings
    }

    private func ensureDefaultOpenSnekLiveBindingSource(for device: MouseDevice) {
        guard buttonProfileLiveBindingsByDeviceID[device.id] == nil else { return }
        setDefaultLiveButtonProfileSource(for: device)
    }

    private func setDefaultLiveButtonProfileSource(for device: MouseDevice) {
        let defaultSlot = defaultMouseButtonProfileSource(for: device)
        setLiveButtonProfileSource(.mouseSlot(defaultSlot), bindings: cachedButtonBindings(device: device, profile: defaultSlot), for: device)
    }

    private func hydrateMouseSlotButtonBindingsIfNeeded(device: MouseDevice, source: ButtonProfileSource) async {
        let profile = editorStore.editableUSBButtonProfile
        let hydrationKey = buttonBindingsHydrationKey(device: device, profile: profile)
        await refreshUSBButtonBindingsIfNeeded(device: device, hydrationKey: hydrationKey, profile: profile)
        guard buttonProfileSource(for: device) == source, editorStore.editableUSBButtonProfile == profile else { return }
        let cached = cachedButtonBindings(device: device, profile: profile)
        if device.transport != .usb || buttonBindingsCacheByHydrationKey[hydrationKey] != nil { buttonBindingsCacheByHydrationKey[hydrationKey] = cached }
        bumpUSBButtonProfilesRevision()

        if shouldHydrateEditableButtonBindings(device: device, hydrationKey: hydrationKey, cached: cached) {
            editorStore.editableButtonBindings = cached
            hydratedButtonBindingsKey = hydrationKey
        }

        if buttonProfileLiveBindingsByDeviceID[device.id] == nil, liveButtonProfileSource(for: device) == .mouseSlot(profile) { setLiveButtonProfileSource(.mouseSlot(profile), bindings: cached, for: device) }

        if let target = device.bluetoothActiveButtonReadTarget {
            await refreshActiveBluetoothButtonBindings(device: device, profile: profile, target: target)
            return
        }
        if device.transport != .usb {
            AppLog.debug("AppState", "hydrated button bindings from persisted cache id=\(device.id) profile=\(profile) slots=\(cached.keys.sorted())")
            return
        }

        guard buttonBindingsCacheByHydrationKey[hydrationKey] != nil else {
            AppLog.debug("AppState", "usb button hydration has no device snapshot id=\(device.id) profile=\(profile)")
            return
        }
    }

    private func refreshActiveBluetoothButtonBindings(device: MouseDevice, profile: Int, target: Int) async {
        guard deviceStore.selectedDeviceID == device.id, bluetoothActiveButtonReadTokens[device.id] == nil, !shouldPreserveLocalButtonWorkspace(device: device) else { return }
        let token = UUID()
        bluetoothActiveButtonReadTokens[device.id] = token
        let revision = buttonWorkspaceEditRevision
        do {
            try checkButtonReadAllowed()
            let readback = try await environment.backend.readOnboardProfileButtonBindings(device: device, profileID: target)
            try checkButtonReadAllowed()
            guard bluetoothActiveButtonReadTokens[device.id] == token else { return }
            guard !readback.isEmpty, deviceStore.selectedDeviceID == device.id, buttonProfileSource(for: device) == .mouseSlot(profile), buttonWorkspaceEditRevision == revision, !shouldPreserveLocalButtonWorkspace(device: device) else {
                bluetoothActiveButtonReadTokens.removeValue(forKey: device.id)
                return
            }
            var bindings = cachedButtonBindings(device: device, profile: profile)
            bindings.merge(readback) { _, current in current }
            saveCachedButtonBindings(device: device, bindings: bindings, profile: profile)
        } catch { if bluetoothActiveButtonReadTokens[device.id] == token { bluetoothActiveButtonReadTokens.removeValue(forKey: device.id) } }
    }

    private func refreshUSBButtonBindingsIfNeeded(device: MouseDevice, hydrationKey: String, profile: Int) async {
        guard device.transport == .usb else { return }
        guard buttonBindingsCacheByHydrationKey[hydrationKey] == nil else { return }
        guard !buttonBindingsReadbackAttemptedKeys.contains(hydrationKey), !buttonBindingsReadbackInFlightKeys.contains(hydrationKey) else { return }
        buttonBindingsReadbackAttemptedKeys.insert(hydrationKey)
        buttonBindingsReadbackInFlightKeys.insert(hydrationKey)
        bumpUSBButtonProfilesRevision()
        await refreshUSBButtonBindingsFromDevice(device: device, hydrationKey: hydrationKey, profile: profile)
    }

    private func shouldHydrateEditableButtonBindings(device: MouseDevice, hydrationKey: String, cached: [Int: ButtonBindingDraft]) -> Bool {
        guard !shouldPreserveLocalButtonWorkspace(device: device) else { return false }
        return hydratedButtonBindingsKey != hydrationKey || !bindingsEqual(editorStore.editableButtonBindings, cached, device: device)
    }

    func refreshUSBButtonBindingsFromDevice(device: MouseDevice, hydrationKey: String, profile: Int) async {
        defer {
            buttonBindingsReadbackInFlightKeys.remove(hydrationKey)
            bumpUSBButtonProfilesRevision()
        }
        guard !isTearingDown else { return }
        let workspaceEditRevisionAtStart = buttonWorkspaceEditRevision

        let readback: [Int: ButtonBindingDraft]?
        do { readback = try await loadUSBButtonBindingsFromDevice(device: device, profile: profile) } catch {
            buttonBindingsReadbackAttemptedKeys.remove(hydrationKey)
            return
        }
        guard let fromDevice = readback else {
            let cached = buttonBindingsCacheByHydrationKey[hydrationKey] ?? [:]
            AppLog.debug("AppState", "usb button hydration read unavailable id=\(device.id) profile=\(profile) cachedSlots=\(cached.keys.sorted())")
            return
        }
        guard !Task.isCancelled else { return }

        let selectedDeviceMatches = deviceStore.selectedDevice?.id == device.id
        let isCurrentEditableProfile = selectedDeviceMatches && hydratedButtonBindingsKey == hydrationKey
        let workspaceChangedDuringReadback = buttonWorkspaceEditRevision != workspaceEditRevisionAtStart
        if isCurrentEditableProfile && workspaceChangedDuringReadback {
            AppLog.debug("AppState", "skipped stale USB button readback id=\(device.id) profile=\(profile) dueToLocalEdits=true")
            return
        }

        var hydrated = buttonBindingsCacheByHydrationKey[hydrationKey] ?? [:]
        hydrated.merge(fromDevice) { _, readback in readback }
        buttonBindingsCacheByHydrationKey[hydrationKey] = hydrated
        savePersistedButtonBindings(device: device, bindings: hydrated, profile: profile)

        if hydratedButtonBindingsKey == hydrationKey { editorStore.editableButtonBindings = hydrated }
        if liveButtonProfileSource(for: device) == .mouseSlot(profile) { setLiveButtonProfileSource(.mouseSlot(profile), bindings: hydrated, for: device) }

        AppLog.debug("AppState", "hydrated button bindings from USB readback id=\(device.id) profile=\(profile) slots=\(fromDevice.keys.sorted())")
    }

    func primeUSBButtonProfileSummariesIfNeeded(device: MouseDevice) {
        guard device.transport == .usb, editorStore.supportsMultipleOnboardProfiles else { return }
        guard !buttonProfileSummaryHydrationInFlightDeviceIDs.contains(device.id) else { return }

        buttonProfileSummaryHydrationInFlightDeviceIDs.insert(device.id)
        Task { @MainActor [weak self] in await self?.primeUSBButtonProfileSummaries(device: device) }
    }

    func primeUSBButtonProfileSummaries(device: MouseDevice) async {
        defer {
            buttonProfileSummaryHydrationInFlightDeviceIDs.remove(device.id)
            bumpUSBButtonProfilesRevision()
        }
        guard !isTearingDown else { return }

        let count = max(1, editorStore.visibleOnboardProfileCount)
        for profile in 1...count where profile != editorStore.editableUSBButtonProfile {
            guard !environment.displaySleepState.snapshot().hardwareAccessPaused else { return }
            let hydrationKey = buttonBindingsHydrationKey(device: device, profile: profile)
            guard !buttonBindingsReadbackAttemptedKeys.contains(hydrationKey), !buttonBindingsReadbackInFlightKeys.contains(hydrationKey) else { continue }

            buttonBindingsReadbackAttemptedKeys.insert(hydrationKey)
            buttonBindingsReadbackInFlightKeys.insert(hydrationKey)
            bumpUSBButtonProfilesRevision()
            await refreshUSBButtonBindingsFromDevice(device: device, hydrationKey: hydrationKey, profile: profile)
        }
    }

    private func checkButtonReadAllowed() throws(CancellationError) { if isTearingDown || Task.isCancelled || environment.displaySleepState.snapshot().hardwareAccessPaused { throw CancellationError() } }

    func loadUSBButtonBindingsFromDevice(device: MouseDevice, profile: Int) async throws(CancellationError) -> [Int: ButtonBindingDraft]? {
        let slots = (device.button_layout?.visibleSlots ?? buttonSlots).map(\.slot).filter { $0 != 6 }
        var bindings: [Int: ButtonBindingDraft] = [:]
        var readAnyBlock = false
        let persistentProfile = max(1, min(editorStore.visibleOnboardProfileCount, profile))
        let shouldReadDirect = !editorStore.supportsMultipleOnboardProfiles || persistentProfile == liveUSBButtonProfile(for: device)

        for slot in slots {
            try checkButtonReadAllowed()
            do {
                let persistentBlock = try await environment.backend.debugUSBReadButtonBinding(device: device, slot: slot, profile: persistentProfile)
                try checkButtonReadAllowed()
                let directBlock = shouldReadDirect ? try await environment.backend.debugUSBReadButtonBinding(device: device, slot: slot, profile: 0x00) : nil
                let block = directBlock ?? persistentBlock
                if let block {
                    readAnyBlock = true
                    if let draft = ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: slot, functionBlock: block, profileID: device.profile_id) { bindings[slot] = draft }
                }
            } catch is CancellationError { throw CancellationError() } catch { AppLog.debug("AppState", "usb button hydration read failed id=\(device.id) slot=\(slot): \(error.localizedDescription)") }
        }

        try checkButtonReadAllowed()
        guard readAnyBlock else { return nil }
        return bindings
    }

    func persistButtonBinding(_ binding: ButtonBindingPatch, device: MouseDevice, profile: Int) {
        guard device.transport != .usb else { return }
        preferenceStore.persistButtonBinding(binding, device: device, profile: profile)
    }

    func cachePersistedButtonBinding(_ binding: ButtonBindingPatch, device: MouseDevice, profile: Int) {
        let hydrationKey = buttonBindingsHydrationKey(device: device, profile: profile)
        let updatedDraft = ButtonBindingSupport.normalizedDefaultRepresentation(
            for: binding.slot,
            draft: ButtonBindingDraft(
                kind: binding.kind, hidKey: binding.kind == .keyboardSimple ? max(4, min(231, binding.hidKey ?? 4)) : 4, hidModifiers: binding.kind == .keyboardSimple ? max(0, min(255, binding.hidModifiers ?? 0)) : 0, turboEnabled: binding.kind.supportsTurbo ? binding.turboEnabled : false,
                turboRate: ButtonBindingSupport.clampTurboRate(binding.turboRate ?? ButtonBindingSupport.defaultTurboRate), clutchDPI: binding.kind == .dpiClutch ? DeviceProfiles.clampDPI(binding.clutchDPI ?? ButtonBindingSupport.defaultBasiliskDPIClutchDPI, device: device) : nil),
            profileID: device.profile_id)
        var merged = buttonBindingsCacheByHydrationKey[hydrationKey] ?? [:]
        merged[binding.slot] = updatedDraft
        buttonBindingsCacheByHydrationKey[hydrationKey] = merged
        if editorStore.editableUSBButtonProfile == profile, hydratedButtonBindingsKey == hydrationKey, deviceStore.selectedDevice?.id == device.id { editorStore.editableButtonBindings[binding.slot] = updatedDraft }
        if liveButtonProfileSource(for: device) == .mouseSlot(profile), binding.writeDirectLayer { setLiveButtonProfileSource(.mouseSlot(profile), bindings: merged, for: device) }
        buttonBindingsReadbackAttemptedKeys.insert(hydrationKey)
        bumpUSBButtonProfilesRevision()
    }

    func savePersistedButtonBindings(device: MouseDevice, bindings: [Int: ButtonBindingDraft], profile: Int) {
        guard device.transport != .usb else { return }
        guard !supportsOnboardProfileCRUD(device: device) else { return }
        preferenceStore.savePersistedButtonBindings(device: device, bindings: bindings, profile: profile)
    }

    func saveCachedButtonBindings(device: MouseDevice, bindings: [Int: ButtonBindingDraft], profile: Int) {
        let hydrationKey = buttonBindingsHydrationKey(device: device, profile: profile)
        buttonBindingsCacheByHydrationKey[hydrationKey] = bindings
        savePersistedButtonBindings(device: device, bindings: bindings, profile: profile)
        buttonBindingsReadbackAttemptedKeys.insert(hydrationKey)
        if editorStore.editableUSBButtonProfile == profile {
            hydratedButtonBindingsKey = hydrationKey
            editorStore.editableButtonBindings = bindings
        }
        if liveButtonProfileSource(for: device) == .mouseSlot(profile) { setLiveButtonProfileSource(.mouseSlot(profile), bindings: bindings, for: device) }
        bumpUSBButtonProfilesRevision()
    }

    func loadPersistedButtonBindings(device: MouseDevice, profile: Int) -> [Int: ButtonBindingDraft] {
        guard device.transport != .usb else { return [:] }
        return preferenceStore.loadPersistedButtonBindings(device: device, profile: profile)
    }

    func cachedButtonBindings(device: MouseDevice, profile: Int) -> [Int: ButtonBindingDraft] {
        let hydrationKey = buttonBindingsHydrationKey(device: device, profile: profile)
        return buttonBindingsCacheByHydrationKey[hydrationKey] ?? loadPersistedButtonBindings(device: device, profile: profile)
    }

    func defaultButtonBinding(for slot: Int, device: MouseDevice) -> ButtonBindingDraft { ButtonBindingSupport.defaultButtonBinding(for: slot, profileID: device.profile_id) }

    func profileHasCustomBindings(device: MouseDevice, profile: Int) -> Bool? {
        let hydrationKey = buttonBindingsHydrationKey(device: device, profile: profile)
        let persisted = loadPersistedButtonBindings(device: device, profile: profile)
        guard let bindings = buttonBindingsCacheByHydrationKey[hydrationKey] ?? (!persisted.isEmpty ? persisted : nil) else { return nil }

        let writableSlots = device.button_layout?.writableSlots ?? buttonSlots.map(\.slot)
        return writableSlots.contains { slot in (bindings[slot] ?? defaultButtonBinding(for: slot, device: device)) != defaultButtonBinding(for: slot, device: device) }
    }

    func savedButtonProfiles() -> [OpenSnekButtonProfile] { preferenceStore.loadOpenSnekButtonProfiles().sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending } }

    func currentButtonProfileSource() -> ButtonProfileSource? {
        guard let device = deviceStore.selectedDevice else { return nil }
        return buttonProfileSource(for: device)
    }

    func liveButtonProfileSource(for device: MouseDevice) -> ButtonProfileSource { buttonProfileLiveSourceByDeviceID[device.id] ?? .mouseSlot(defaultMouseButtonProfileSource(for: device)) }

    func currentButtonProfileDisplayName() -> String {
        guard let device = deviceStore.selectedDevice else { return "Current Buttons" }
        let source = buttonProfileSource(for: device)
        let sourceName = workspaceSourceDisplayName(source)
        return buttonWorkspaceHasUnsavedSourceChanges(device: device) ? "Modified from \(sourceName)" : sourceName
    }

    func liveButtonProfileDisplayName() -> String {
        guard let device = deviceStore.selectedDevice else { return "Current Buttons" }
        let source = liveButtonProfileSource(for: device)
        let sourceName = workspaceSourceDisplayName(source)
        return bindingsEqual(liveBindings(for: device), sourceBindings(for: source, device: device), device: device) ? sourceName : "Modified from \(sourceName)"
    }

    func buttonWorkspaceHasUnsavedSourceChanges(device: MouseDevice) -> Bool { !bindingsEqual(editorStore.editableButtonBindings, currentSourceBindings(for: device), device: device) }

    func onThisMouseButtonSources() -> [ButtonProfileSource] {
        guard deviceStore.selectedDevice != nil else { return [] }
        let count = editorStore.supportsMultipleOnboardProfiles ? editorStore.visibleOnboardProfileCount : 1
        return (1...max(1, count)).map { .mouseSlot($0) }
    }

    func loadableMouseButtonSources() -> [ButtonProfileSource] {
        guard let device = deviceStore.selectedDevice else { return [] }
        return onThisMouseButtonSources().filter { source in
            guard case .mouseSlot(let slot) = source else { return false }
            if slot == 1 { return true }
            return profileHasCustomBindings(device: device, profile: slot) == true
        }
    }

    func storedMouseButtonSources() -> [ButtonProfileSource] {
        onThisMouseButtonSources().filter {
            guard case .mouseSlot(let slot) = $0 else { return false }
            return slot > 1
        }
    }

    func writableMouseButtonSources() -> [ButtonProfileSource] { storedMouseButtonSources() }

    func buttonProfileSourceMatchDescription(_ source: ButtonProfileSource) -> String? {
        guard let device = deviceStore.selectedDevice else { return nil }
        switch source {
        case .openSnekProfile: return nil
        case .mouseSlot(let slot): return savedButtonProfileMatchDescription(for: cachedButtonBindings(device: device, profile: slot), device: device)
        }
    }

    func refreshButtonProfilePresentation() {
        if let device = deviceStore.selectedDevice { primeUSBButtonProfileSummariesIfNeeded(device: device) }
        bumpUSBButtonProfilesRevision()
    }

}
