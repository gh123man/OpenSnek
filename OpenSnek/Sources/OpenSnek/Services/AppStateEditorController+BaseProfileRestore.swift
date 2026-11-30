import Foundation
import OpenSnekAppSupport
import OpenSnekCore

/// Keeps the reconnect backup independent of the profile library, which also syncs reads from the mouse.
@MainActor extension AppStateEditorController {
    func updateBaseProfileConnectBehavior(_ behavior: DeviceConnectBehavior, device: MouseDevice) async {
        guard behavior != connectBehavior(for: device) else { return }
        applyController.cancelPendingPersistedSettingsRestore(for: device)
        if behavior == .useMouseSettings {
            preferenceStore.setBaseProfileRestoreSnapshot(nil, device: device)
        } else {
            let operation = editorStore.beginOnboardProfileLoad(statusText: "Saving base profile...")
            defer { editorStore.endOnboardProfileLoad(operation) }
            do {
                let snapshot = try await environment.backend.readOnboardProfile(device: device, profileID: 1)
                guard !isTearingDown, deviceStore.selectedDeviceID == device.id, selectedOnboardProfileID() == 1 else { return }
                let saved = snapshotPreservingExistingLocalProfileDPI(snapshot, device: device, expectedDPIReadback: nil)
                preferenceStore.setBaseProfileRestoreSnapshot(saved, device: device)
                if preferenceStore.baseProfileRestoreSnapshot(device: device) == nil { deviceStore.errorMessage = "Enable settings storage to save the base profile." }
            } catch { if deviceStore.selectedDeviceID == device.id { deviceStore.errorMessage = "Failed to save the base profile: \(error.localizedDescription)" } }
        }
        bumpConnectBehaviorRevision()
    }

    func rememberBaseProfileEdit(_ snapshot: OnboardProfileSnapshot, mutation: OnboardProfileMutation, device: MouseDevice) {
        guard snapshot.profileID == 1, let saved = preferenceStore.baseProfileRestoreSnapshot(device: device) else { return }
        let updated = OnboardProfileSnapshot(
            profileID: 1, metadata: mutation.metadata == nil ? saved.metadata : snapshot.metadata, dpi: mutation.dpi ?? saved.dpi, buttonBindings: saved.buttonBindings.merging(mutation.buttonBindings ?? [:]) { _, new in new },
            brightnessByLEDID: saved.brightnessByLEDID.merging(mutation.brightnessByLEDID ?? [:]) { _, new in new }, staticColorByLEDID: saved.staticColorByLEDID.merging(mutation.staticColorByLEDID ?? [:]) { _, new in new }, scrollMode: mutation.scrollMode ?? saved.scrollMode,
            scrollAcceleration: mutation.scrollAcceleration ?? saved.scrollAcceleration, scrollSmartReel: mutation.scrollSmartReel ?? saved.scrollSmartReel)
        preferenceStore.setBaseProfileRestoreSnapshot(updated, device: device)
    }

    func restoreBaseProfile(_ saved: OnboardProfileSnapshot, device: MouseDevice, liveStage: Int?, stillCurrent: () -> Bool) async throws {
        let current = try await environment.backend.readOnboardProfile(device: device, profileID: 1)
        guard stillCurrent(), preferenceStore.baseProfileRestoreSnapshot(device: device) == saved else { return }
        let currentLogical = snapshotPreservingExistingLocalProfileDPI(current, device: device, expectedDPIReadback: saved.dpi)
        let mutation = saved.baseProfileRestoreMutation(comparedTo: currentLogical, device: device, liveStage: liveStage)
        guard !mutation.isEmpty else { return }
        let result = try await environment.backend.updateOnboardProfile(device: device, profileID: 1, mutation: mutation)
        guard stillCurrent(), deviceStore.selectedDeviceID == device.id, selectedOnboardProfileID() == 1 else { return }
        cancelActiveOnboardProfileLoad(deviceID: device.id)
        cancelOnboardProfileButtonHydration(deviceID: device.id)
        let stored = storeCurrentOnboardProfileSnapshot(result, device: device, source: "restoreBaseProfile", projectMetadataForRefresh: mutation.metadata != nil, expectedDPIReadback: saved.dpi)
        hydrateEditable(from: stored, device: device)
        bumpOnboardProfilesRevision()
    }
}

/// Computes only the slot-addressable fields that changed since the user saved the base profile.
private extension OnboardProfileSnapshot {
    func baseProfileRestoreMutation(comparedTo current: Self, device: MouseDevice, liveStage: Int?) -> OnboardProfileMutation {
        let bindings = buttonBindings.filter { slot, draft in current.buttonBindings[slot] != draft && (draft.kind != .default || ButtonBindingSupport.supportsDefaultRestore(for: slot, profileID: device.profile_id)) }
        let profile = DeviceProfiles.resolve(vendorID: device.vendor_id, productID: device.product_id, transport: device.transport)
        let ledIDs = Set((profile?.lightingLEDIDs() ?? []).map(Int.init))
        let brightness = brightnessByLEDID.filter { ledIDs.contains($0.key) && current.brightnessByLEDID[$0.key] != $0.value }
        let colors = staticColorByLEDID.filter { ledIDs.contains($0.key) && current.staticColorByLEDID[$0.key] != $0.value }
        let placeholder = OnboardProfileMetadata.placeholderIdentifier(deviceKey: DevicePersistenceKeys.key(for: device), profileID: 1)
        return OnboardProfileMutation(
            metadata: metadata.identifier == placeholder || metadata == current.metadata ? nil : metadata, dpi: restoreDPI(comparedTo: current.dpi, liveStage: liveStage), buttonBindings: bindings.isEmpty ? nil : bindings, brightnessByLEDID: brightness.isEmpty ? nil : brightness,
            staticColorByLEDID: colors.isEmpty ? nil : colors, scrollMode: device.supportsScrollModeControls && scrollMode != current.scrollMode ? scrollMode : nil, scrollAcceleration: device.supportsScrollModeControls && scrollAcceleration != current.scrollAcceleration ? scrollAcceleration : nil,
            scrollSmartReel: device.supportsScrollModeControls && scrollSmartReel != current.scrollSmartReel ? scrollSmartReel : nil)
    }

    private func restoreDPI(comparedTo current: OnboardDPIProfileSnapshot?, liveStage: Int?) -> OnboardDPIProfileSnapshot? {
        guard let dpi, !dpi.pairs.isEmpty, let current, current.pairs != dpi.pairs else { return nil }
        let active = max(0, min(dpi.pairs.count - 1, liveStage ?? current.activeStage ?? 0))
        return OnboardDPIProfileSnapshot(scalar: dpi.pairs[active], activeStage: active, pairs: dpi.pairs, stageIDs: current.stageIDs, marker: current.marker)
    }
}
