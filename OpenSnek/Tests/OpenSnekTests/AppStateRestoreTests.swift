import Foundation
import XCTest
import OpenSnekAppSupport
import OpenSnekCore
@testable import OpenSnek

/// Exercises app state restore behavior.
final class AppStateRestoreTests: XCTestCase {
    @MainActor func testHyperSpeedDPIProfilesSurviveTwoBluetoothReceiverRoundTrips() async throws {
        let suite = "OpenSnekTests.restoreDPI.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = DevicePreferenceStore(defaults: defaults)
        let usb = makeRefactorUSBLightingRestoreDevice(id: "receiver", serial: "receiver")
        let bluetooth = makeRefactorTestDevice(id: "bluetooth", transport: .bluetooth, serial: "bluetooth", onboardProfileCount: 1)
        let backend = AppStateRefactorStubBackend(devices: [], stateByDeviceID: [:])
        let app = AppState(launchRole: .app, backend: backend, autoStart: false, preferenceStore: preferences)

        func saveProfile(for device: MouseDevice, values: [Int]) {
            var snapshot = makeRefactorSettingsSnapshot(color: RGBColor(r: 255, g: 255, b: 255))
            snapshot.stageCount = values.count
            snapshot.stageValues = values
            snapshot.stagePairs = values.map { DpiPair(x: $0, y: $0) }
            snapshot.activeStage = 1
            preferences.persistConnectBehavior(.restoreOpenSnekSettings, device: device)
            preferences.persistDeviceSettingsSnapshot(snapshot, device: device)
            let profile = preferences.createOpenSnekLocalProfile(name: device.id, content: app.editorController.localProfileContent(from: snapshot))
            preferences.persistSelectedLocalProfileID(profile.id, device: device)
        }
        saveProfile(for: usb, values: [1400])
        saveProfile(for: bluetooth, values: [800, 1600])

        // The mouse carries the previous transport's live stage table across each switch.
        var liveStages = [1400]
        for device in [usb, bluetooth, usb, bluetooth, usb] {
            let incoming = makeRefactorTestState(device: device, telemetry: RefactorTestStateTelemetry(connection: device.transport.rawValue, batteryPercent: 96, dpiValues: liveStages, activeStage: 0))
            await backend.setState(incoming, forDeviceID: device.id)
            app.deviceController.applyDeviceList([device], source: "refresh")
            XCTAssertEqual(app.deviceStore.selectedDeviceID, device.id)
            let refreshed = await app.deviceController.refreshState(for: device)
            XCTAssertTrue(refreshed, device.id)

            let readback = try await backend.readState(device: device)
            liveStages = try XCTUnwrap(readback.dpi_stages.values)
            let expected = device.transport == .usb ? [1400] : [800, 1600]
            let expectedPairs = expected.map { DpiPair(x: $0, y: $0) }
            XCTAssertEqual(liveStages, expected, device.id)
            XCTAssertEqual(readback.dpi, expectedPairs.first, device.id)
            XCTAssertEqual(preferences.loadPersistedDeviceSettingsSnapshot(device: device)?.stagePairs, expectedPairs, device.id)
            let selectedID = preferences.loadSelectedLocalProfileID(device: device)
            let profile = preferences.loadOpenSnekLocalProfiles().first { $0.id == selectedID }
            XCTAssertEqual(profile?.content.dpi?.pairs, expectedPairs, device.id)
        }
    }

    func testBluetoothPersistedSettingsRestorePreservesLiveActiveDPIStage() async throws {
        let device = makeRefactorTestDevice(id: "bt-lighting-device", transport: .bluetooth, serial: "BT-LIGHT-\(UUID().uuidString)", onboardProfileCount: 1)
        let persistedColor = RGBColor(r: 10, g: 20, b: 30)
        let preferenceStore = DevicePreferenceStore()
        preferenceStore.persistConnectBehavior(.restoreOpenSnekSettings, device: device)
        preferenceStore.persistDeviceSettingsSnapshot(makeRefactorSettingsSnapshot(color: persistedColor, buttonBindings: [5: ButtonBindingDraft(kind: .keyboardSimple, hidKey: 80, turboEnabled: false, turboRate: 0x8E, clutchDPI: nil)]), device: device)
        defer { clearRefactorPreferences(for: device) }

        let backend = AppStateRefactorStubBackend(devices: [device], stateByDeviceID: [device.id: makeRefactorTestState(device: device, telemetry: RefactorTestStateTelemetry(connection: "bluetooth", batteryPercent: 68, dpiValues: [1200, 2400, 3600], activeStage: 1))])
        let appState = await MainActor.run { AppState(launchRole: .app, backend: backend, autoStart: false) }

        await appState.deviceStore.refreshDevices()

        try await waitForRefactorCondition { await backend.applyCount() >= 2 }

        let patches = await backend.recordedPatches()
        let patch = try XCTUnwrap(patches.first)
        let buttonPatch = try XCTUnwrap(patches.first(where: { $0.buttonBinding?.slot == 5 }))
        let editableColor = await MainActor.run { appState.editorStore.editableColor }
        let editableActiveStage = await MainActor.run { appState.editorStore.editableActiveStage }
        let liveActiveStage = await MainActor.run { appState.deviceStore.state?.dpi_stages.active_stage }

        XCTAssertEqual(patch.pollRate, 500)
        XCTAssertEqual(patch.sleepTimeout, 420)
        XCTAssertNil(patch.lowBatteryThresholdRaw)
        XCTAssertNil(patch.scrollMode)
        XCTAssertNil(patch.scrollAcceleration)
        XCTAssertNil(patch.scrollSmartReel)
        XCTAssertEqual(patch.dpiStages, [900, 1800, 3600])
        XCTAssertNil(patch.activeStage)
        XCTAssertEqual(patch.ledRGB?.r, persistedColor.r)
        XCTAssertEqual(patch.ledRGB?.g, persistedColor.g)
        XCTAssertEqual(patch.ledRGB?.b, persistedColor.b)
        XCTAssertEqual(buttonPatch.buttonBinding?.kind, .keyboardSimple)
        XCTAssertEqual(buttonPatch.buttonBinding?.hidKey, 80)
        XCTAssertEqual(editableColor, persistedColor)
        XCTAssertEqual(editableActiveStage, 2)
        XCTAssertEqual(liveActiveStage, 1)
    }

    @MainActor func testV4BluetoothRestoresOnlyAnExplicitThresholdEdit() throws {
        let device = MouseDevice(id: "v4-bt", vendor_id: 0x068E, product_id: 0x00EC, product_name: "BSK V4 HS", transport: .bluetooth, path_b64: "", serial: UUID().uuidString, firmware: nil, profile_id: .basiliskV4Hyperspeed)
        defer { clearRefactorPreferences(for: device) }
        let preferences = DevicePreferenceStore()
        preferences.persistConnectBehavior(.restoreOpenSnekSettings, device: device)
        var legacy = makeRefactorSettingsSnapshot(color: RGBColor(r: 0, g: 0, b: 0))
        legacy.lowBatteryThresholdRaw = 0x26
        preferences.persistDeviceSettingsSnapshot(legacy, device: device)
        let app = AppState(launchRole: .app, backend: AppStateRefactorStubBackend(devices: [], stateByDeviceID: [:]), autoStart: false)
        app.deviceStore.devices = [device]
        app.deviceStore.selectedDeviceID = device.id
        let editor = app.editorController
        func restore() throws -> DevicePatch { try XCTUnwrap(editor.persistedSettingsRestorePlan(device: device)).patch }
        XCTAssertNil(try restore().lowBatteryThresholdRaw)
        // 0x4D on hardware is beyond the slider range. Saving unrelated changes must not persist 0x3F.
        let observed = MouseState(
            device: DeviceSummary(id: device.id, product_name: device.product_name, serial: device.serial, transport: .bluetooth, firmware: nil), connection: "bluetooth", battery_percent: 80, charging: nil, dpi: nil, dpi_stages: DpiStages(active_stage: nil, values: nil), poll_rate: nil,
            device_mode: nil, low_battery_threshold_raw: 0x4D, led_value: nil, capabilities: Capabilities(dpi_stages: true, poll_rate: false, power_management: true, button_remap: true, lighting: true))
        editor.hydrateEditable(from: observed)
        XCTAssertEqual(app.editorStore.editableLowBatteryThresholdRaw, 0x3F)
        editor.persistCurrentSettingsSnapshot(for: device)
        XCTAssertNil(try restore().lowBatteryThresholdRaw)
        editor.persistSuccessfulPatchFieldsInSettingsSnapshot(patch: DevicePatch(lowBatteryThresholdRaw: 0x33), device: device, lightingZoneID: "all")
        editor.persistCurrentSettingsSnapshot(for: device)
        XCTAssertEqual(try restore().lowBatteryThresholdRaw, 0x33)
    }

    func testUSBHyperSpeedPersistedSettingsRestoreOmitsUnsupportedScrollAndBrightnessFields() async throws {
        let device = makeRefactorUSBLightingRestoreDevice(id: "usb-hyperspeed-filter-restore-device", serial: "USB-HS-FILTER-\(UUID().uuidString)")
        let persistedColor = RGBColor(r: 91, g: 102, b: 113)
        let preferenceStore = DevicePreferenceStore()
        preferenceStore.persistConnectBehavior(.restoreOpenSnekSettings, device: device)
        preferenceStore.persistDeviceSettingsSnapshot(makeRefactorSettingsSnapshot(color: persistedColor, zoneID: "scroll_wheel"), device: device)
        defer { clearRefactorPreferences(for: device) }

        let appState = await MainActor.run { AppState(launchRole: .app, backend: AppStateRefactorStubBackend(devices: [], stateByDeviceID: [:]), autoStart: false) }

        let plan = await MainActor.run { appState.editorController.persistedSettingsRestorePlan(device: device) }
        let patch = try XCTUnwrap(plan?.patch)
        XCTAssertNil(patch.scrollMode)
        XCTAssertNil(patch.scrollAcceleration)
        XCTAssertNil(patch.scrollSmartReel)
        XCTAssertNil(patch.ledBrightness)
        XCTAssertEqual(patch.ledRGB, RGBPatch(r: persistedColor.r, g: persistedColor.g, b: persistedColor.b))
    }

    func testBluetoothHyperspeedLightingApplyPersistsSnapshotFromAppliedPatch() async throws {
        let device = makeRefactorTestDevice(id: "bt-hyperspeed-lighting-snapshot", transport: .bluetooth, serial: "BT-HS-LIGHT-\(UUID().uuidString)", onboardProfileCount: 1)
        defer { clearRefactorPreferences(for: device) }

        let backend = AppStateRefactorStubBackend(devices: [device], stateByDeviceID: [device.id: makeRefactorTestState(device: device, telemetry: RefactorTestStateTelemetry(connection: "bluetooth", batteryPercent: 67, dpiValues: [800, 1600, 3200], activeStage: 1))], holdFirstApply: true)
        let appState = await MainActor.run { AppState(launchRole: .app, backend: backend, autoStart: false) }

        await appState.deviceStore.refreshDevices()

        let appliedColor = RGBColor(r: 12, g: 34, b: 56)
        let staleEditorColor = RGBColor(r: 200, g: 210, b: 220)
        await MainActor.run { appState.editorStore.editableColor = appliedColor }

        await MainActor.run { appState.editorStore.scheduleAutoApplyLedColor() }
        await backend.waitForFirstApplyToStart()

        await MainActor.run { appState.editorStore.editableColor = staleEditorColor }
        await backend.releaseFirstApply()

        let preferenceStore = DevicePreferenceStore()
        // The backend counts an apply before the main actor finishes persisting it.
        // Wait for completion so assertions cannot read the intermediate editor snapshot.
        try await waitForRefactorCondition {
            guard await backend.applyCount() == 1 else { return false }
            return await MainActor.run { !appState.deviceStore.isApplying && preferenceStore.loadPersistedDeviceSettingsSnapshot(device: device) != nil }
        }

        let patches = await backend.recordedPatches()
        let patch = try XCTUnwrap(patches.first)
        let snapshot = try XCTUnwrap(preferenceStore.loadPersistedDeviceSettingsSnapshot(device: device))

        XCTAssertEqual(patch.ledRGB?.r, appliedColor.r)
        XCTAssertEqual(patch.ledRGB?.g, appliedColor.g)
        XCTAssertEqual(patch.ledRGB?.b, appliedColor.b)
        XCTAssertEqual(preferenceStore.loadPersistedLightingColor(device: device), appliedColor)
        XCTAssertEqual(snapshot.primaryLightingColor, appliedColor)
    }

    func testUseMouseConnectBehaviorDoesNotAutoRestorePersistedSettingsSnapshot() async throws {
        let device = MouseDevice(
            id: "bt-v3-pro-lighting-zone", vendor_id: 0x068E, product_id: 0x00AC, product_name: "Basilisk V3 Pro", transport: .bluetooth, path_b64: "", serial: "BT-V3PRO-LIGHT-\(UUID().uuidString)", firmware: "1.0.0", location_id: 1, profile_id: .basiliskV3Pro,
            supports_advanced_lighting_effects: false, onboard_profile_count: 3)
        let preferenceStore = DevicePreferenceStore()
        preferenceStore.persistDeviceSettingsSnapshot(makeRefactorSettingsSnapshot(color: RGBColor(r: 10, g: 20, b: 30)), device: device)
        defer { clearRefactorPreferences(for: device) }

        let backend = AppStateRefactorStubBackend(devices: [device], stateByDeviceID: [device.id: makeRefactorTestState(device: device, telemetry: RefactorTestStateTelemetry(connection: "bluetooth", batteryPercent: 68, dpiValues: [1200, 2400, 3600], activeStage: 1))])
        let appState = await MainActor.run { AppState(launchRole: .app, backend: backend, autoStart: false) }

        await appState.deviceStore.refreshDevices()

        let applyCount = await backend.applyCount()
        let editableActiveStage = await MainActor.run { appState.editorStore.editableActiveStage }
        let connectBehavior = await MainActor.run { appState.editorStore.connectBehavior }
        let showsCard = await MainActor.run { appState.editorStore.showsConnectBehaviorCard }
        XCTAssertEqual(applyCount, 0)
        XCTAssertEqual(editableActiveStage, 2)
        XCTAssertEqual(connectBehavior, .useMouseSettings)
        XCTAssertFalse(showsCard)
    }

    func testRestoreInProgressSkipsAdditionalRefreshReadsForSameDevice() async throws {
        let alphaDevice = makeRefactorTestDevice(id: "restore-refresh-selected-device", transport: .usb, serial: "RESTORE-REFRESH-SELECTED-\(UUID().uuidString)", onboardProfileCount: 1)
        let betaDevice = makeRefactorTestDevice(id: "restore-refresh-target-device", transport: .usb, serial: "RESTORE-REFRESH-TARGET-\(UUID().uuidString)", onboardProfileCount: 1)
        let preferenceStore = DevicePreferenceStore()
        preferenceStore.persistConnectBehavior(.restoreOpenSnekSettings, device: betaDevice)
        preferenceStore.persistDeviceSettingsSnapshot(makeRefactorSettingsSnapshot(color: RGBColor(r: 10, g: 20, b: 30)), device: betaDevice)
        defer {
            clearRefactorPreferences(for: alphaDevice)
            clearRefactorPreferences(for: betaDevice)
        }

        let backend = AppStateRefactorStubBackend(
            devices: [alphaDevice, betaDevice],
            stateByDeviceID: [
                alphaDevice.id: makeRefactorTestState(device: alphaDevice, telemetry: RefactorTestStateTelemetry(connection: "usb", batteryPercent: 81, dpiValues: [800, 1600, 3200], activeStage: 0)),
                betaDevice.id: makeRefactorTestState(device: betaDevice, telemetry: RefactorTestStateTelemetry(connection: "usb", batteryPercent: 74, dpiValues: [1000, 2000, 3000], activeStage: 1))
            ], shouldUseFastPolling: true, holdFirstApply: true)
        let appState = await MainActor.run { AppState(launchRole: .app, backend: backend, autoStart: false) }

        let refreshTask = Task { await appState.deviceStore.refreshDevices() }

        await backend.waitForFirstApplyToStart()

        let readCountBefore = await backend.readCount(for: betaDevice.id)
        let fastReadCountBefore = await backend.fastReadCount(for: betaDevice.id)

        let refreshed = await appState.deviceController.refreshState(for: betaDevice)
        await appState.deviceStore.refreshDpiFast()

        let readCountAfter = await backend.readCount(for: betaDevice.id)
        let fastReadCountAfter = await backend.fastReadCount(for: betaDevice.id)

        XCTAssertFalse(refreshed)
        XCTAssertEqual(readCountAfter, readCountBefore)
        XCTAssertEqual(fastReadCountAfter, fastReadCountBefore)

        await backend.releaseFirstApply()
        await refreshTask.value
    }

    func testRestoreButtonReplayDefersIntermediateReadbacksAndVerifiesOnceAtEnd() async throws {
        let device = makeRefactorUSBLightingRestoreDevice(id: "usb-restore-button-readback-device", serial: "USB-RESTORE-BUTTON-READBACK-\(UUID().uuidString)")
        let preferenceStore = DevicePreferenceStore()
        preferenceStore.persistConnectBehavior(.restoreOpenSnekSettings, device: device)
        preferenceStore.persistDeviceSettingsSnapshot(makeRefactorSettingsSnapshot(color: RGBColor(r: 10, g: 20, b: 30), buttonBindings: [4: ButtonBindingDraft(kind: .mouseForward, hidKey: 4, turboEnabled: false, turboRate: 0x8E, clutchDPI: nil)]), device: device)
        defer { clearRefactorPreferences(for: device) }

        let backend = AppStateRefactorStubBackend(devices: [device], stateByDeviceID: [device.id: makeRefactorTestState(device: device, telemetry: RefactorTestStateTelemetry(connection: "usb", batteryPercent: 81, dpiValues: [1200, 2400, 3600], activeStage: 1))])
        let appState = await MainActor.run { AppState(launchRole: .app, backend: backend, autoStart: false) }

        await appState.deviceStore.refreshDevices()

        try await waitForRefactorCondition { await backend.applyCount() >= 2 }

        let readCount = await backend.readCount(for: device.id)
        let policies = await backend.recordedApplyReadbackPolicies()
        XCTAssertEqual(readCount, 2)
        XCTAssertTrue(policies.contains(.skipStateReadback))
        if let first = policies.first, policies.count > 1 {
            XCTAssertEqual(first, .immediateStateReadback)
            XCTAssertTrue(policies.dropFirst().allSatisfy { $0 == .skipStateReadback })
        }
    }

    func testProfiledHyperspeedUsesEditableConnectBehaviorInProfilePicker() async throws {
        let device = makeRefactorTestDevice(id: "bt-hyperspeed-connect-behavior", transport: .bluetooth, serial: "BT-CONNECT-BEHAVIOR-\(UUID().uuidString)", onboardProfileCount: 1)
        defer { clearRefactorPreferences(for: device) }

        let backend = AppStateRefactorStubBackend(devices: [device], stateByDeviceID: [device.id: makeRefactorTestState(device: device, telemetry: RefactorTestStateTelemetry(connection: "bluetooth", batteryPercent: 71, dpiValues: [800, 1600, 3200], activeStage: 1))])
        let appState = await MainActor.run { AppState(launchRole: .app, backend: backend, autoStart: false) }

        await appState.deviceStore.refreshDevices()

        let initialBehavior = await MainActor.run { appState.editorStore.connectBehavior }
        XCTAssertEqual(initialBehavior, .useMouseSettings)

        await appState.editorStore.updateConnectBehavior(.restoreOpenSnekSettings)

        let updatedBehavior = await MainActor.run { appState.editorStore.connectBehavior }
        let showsCard = await MainActor.run { appState.editorStore.showsConnectBehaviorCard }
        XCTAssertEqual(updatedBehavior, .restoreOpenSnekSettings)
        XCTAssertFalse(showsCard)
    }

    @MainActor func testRestoreChoiceIsScopedToTheBaseSlotAcrossTheMappedCatalog() async {
        let backend = AppStateRefactorStubBackend(devices: [], stateByDeviceID: [:])
        let app = AppState(launchRole: .app, backend: backend, autoStart: false)
        let preferences = DevicePreferenceStore()
        for profile in DeviceProfiles.all where profile.supportsMappedOnboardProfileCRUD {
            for product in profile.supportedProducts {
                let device = MouseDevice(
                    id: String(product), vendor_id: profile.transport == .bluetooth ? 0x068E : 0x1532, product_id: product, product_name: profile.productName, transport: profile.transport, path_b64: "", serial: UUID().uuidString, firmware: nil, profile_id: profile.id,
                    onboard_profile_count: profile.onboardProfileCount)
                defer { preferences.setBaseProfileRestoreSnapshot(nil, device: device) }
                app.deviceStore.devices = [device]
                app.deviceStore.selectedDeviceID = device.id
                app.editorController.selectedOnboardProfileIDByDeviceID[device.id] = 2
                await app.editorStore.updateConnectBehavior(.restoreOpenSnekSettings)
                XCTAssertEqual(app.editorStore.connectBehavior, .useMouseSettings, device.product_name)
                app.editorController.selectedOnboardProfileIDByDeviceID[device.id] = 1
                await app.editorStore.updateConnectBehavior(.restoreOpenSnekSettings)
                XCTAssertEqual(preferences.baseProfileRestoreSnapshot(device: device)?.profileID, 1, device.product_name)
                XCTAssertNil(app.editorController.persistedSettingsRestorePlan(device: device), "Multi-slot mice must never replay device-wide patches")
            }
        }
    }

    @MainActor func testBaseProfileRestoreUsesOnlySlotOneAfterReconnect() async throws {
        for transport in [DeviceTransportKind.usb, .bluetooth] {
            let device = makeRefactorTestDevice(id: "base-restore", transport: transport, serial: UUID().uuidString, onboardProfileCount: 5, profileID: .basiliskV3Pro)
            defer { clearRefactorPreferences(for: device) }
            let telemetry = RefactorTestStateTelemetry(connection: transport.rawValue, batteryPercent: 71, dpiValues: [600, 1200], activeStage: 1)
            func state(slot: Int?) -> MouseState { makeRefactorTestState(device: device, telemetry: telemetry, options: RefactorTestStateOptions(activeOnboardProfile: slot, onboardProfileCount: 5)) }
            let backend = AppStateRefactorStubBackend(devices: [device], stateByDeviceID: [device.id: state(slot: 1)])
            let base = makeRefactorOnboardProfileSnapshot(profileID: 1, name: "My base profile")
            await backend.setOnboardSnapshot(base, forDeviceID: device.id)
            let app = AppState(launchRole: .app, backend: backend, autoStart: false)
            await app.deviceStore.refreshDevices()
            await app.editorStore.refreshOnboardProfiles()
            XCTAssertEqual(app.editorStore.connectBehavior, .useMouseSettings)
            XCTAssertEqual(app.editorStore.selectedOnboardProfileName, "Base Profile")
            await app.editorStore.renameSelectedOnboardProfile(name: "Ignored")
            XCTAssertNil(DevicePreferenceStore().baseProfileRestoreSnapshot(device: device))
            await app.editorStore.updateConnectBehavior(.restoreOpenSnekSettings)
            XCTAssertEqual(app.editorStore.connectBehavior, .restoreOpenSnekSettings)
            let button = ButtonBindingDraft(kind: .keyboardSimple, hidKey: 14, turboEnabled: false, turboRate: 0x8E)
            let edit = await app.editorController.applyOnboardProfileMutationForCurrentSelection(OnboardProfileMutation(buttonBindings: [4: button]))
            XCTAssertTrue(edit)
            await app.editorController.renameSelectedOnboardProfile(name: "Edited base")
            XCTAssertEqual(app.editorStore.selectedOnboardProfileName, "Edited base")
            let renames = await backend.recordedOnboardRenames()
            XCTAssertTrue(renames.isEmpty)
            let editCount = await backend.recordedOnboardUpdates().count
            let changed = makeRefactorOnboardProfileSnapshot(profileID: 1, name: "Synapse", dpiValues: [600, 1200])
            await backend.setOnboardSnapshot(changed, forDeviceID: device.id)
            let reconnected = AppState(launchRole: .app, backend: backend, autoStart: false)
            await backend.setState(state(slot: 2), forDeviceID: device.id)
            await reconnected.deviceStore.refreshDevices()
            let inactiveUpdates = await backend.recordedOnboardUpdates()
            XCTAssertEqual(inactiveUpdates.count, editCount)
            await backend.setState(state(slot: 1), forDeviceID: device.id)
            _ = await reconnected.deviceController.refreshState(for: device)
            let afterSwitch = await backend.recordedOnboardUpdates()
            XCTAssertEqual(afterSwitch.count, editCount, "Switching to slot 1 after reconnect must not replay a pending restore")

            _ = reconnected.deviceController.applyDeviceList([], source: "refresh")
            await backend.setState(state(slot: nil), forDeviceID: device.id)
            await reconnected.deviceStore.refreshDevices()
            let unknownUpdates = await backend.recordedOnboardUpdates()
            XCTAssertEqual(unknownUpdates.count, editCount)
            await backend.setState(state(slot: 1), forDeviceID: device.id)
            if transport == .bluetooth {
                reconnected.deviceController.applyBackendDeviceStateUpdate(deviceID: device.id, state: state(slot: 1), updatedAt: Date())
                try await waitForRefactorCondition { await backend.recordedOnboardUpdates().count > editCount }
            } else {
                _ = await reconnected.deviceController.refreshState(for: device)
            }
            let updates = await backend.recordedOnboardUpdates().dropFirst(editCount)
            XCTAssertEqual(updates.map(\.profileID), [1])
            let mutation = try XCTUnwrap(updates.first?.mutation)
            XCTAssertNil(mutation.metadata)
            XCTAssertEqual(reconnected.editorStore.onboardProfileSummaries.first?.displayName, "Edited base")
            XCTAssertEqual(mutation.buttonBindings, [4: button])
            XCTAssertEqual(mutation.dpi?.pairs, base.dpi?.pairs)
            XCTAssertEqual(mutation.dpi?.activeStage, 1)
            let patches = await backend.recordedPatches()
            XCTAssertTrue(patches.isEmpty)
            let activations = await backend.recordedOnboardActivations()
            XCTAssertTrue(activations.isEmpty)

            await reconnected.editorStore.updateConnectBehavior(.useMouseSettings)
            XCTAssertEqual(reconnected.editorStore.connectBehavior, .useMouseSettings)
            XCTAssertEqual(reconnected.editorStore.onboardProfileSummaries.first?.displayName, "Base Profile")
            XCTAssertNil(DevicePreferenceStore().baseProfileRestoreSnapshot(device: device))
        }
    }

    func testUSBHyperspeedUsesProfilePickerInsteadOfOnConnectCard() async throws {
        let device = makeRefactorTestDevice(id: "usb-hyperspeed-connect-behavior", transport: .usb, serial: "USB-CONNECT-BEHAVIOR-\(UUID().uuidString)", onboardProfileCount: 1, profileID: .basiliskV3XHyperspeed)
        defer { clearRefactorPreferences(for: device) }

        let backend = AppStateRefactorStubBackend(devices: [device], stateByDeviceID: [device.id: makeRefactorTestState(device: device, telemetry: RefactorTestStateTelemetry(connection: "usb", batteryPercent: 71, dpiValues: [800, 1600, 3200], activeStage: 1))])
        let appState = await MainActor.run { AppState(launchRole: .app, backend: backend, autoStart: false) }

        await appState.deviceStore.refreshDevices()

        let connectBehavior = await MainActor.run { appState.editorStore.connectBehavior }
        let supportsProfilePicker = await MainActor.run { appState.editorStore.supportsProfilePicker }
        let showsCard = await MainActor.run { appState.editorStore.showsConnectBehaviorCard }
        XCTAssertEqual(connectBehavior, .useMouseSettings)
        XCTAssertTrue(supportsProfilePicker)
        XCTAssertFalse(showsCard)
    }

    func testDisabledSettingStorageKeepsReconnectRehydrationSourceAtLastStoredSnapshot() async throws {
        let device = makeRefactorTestDevice(id: "usb-storage-gated-restore-device", transport: .usb, serial: "USB-STORAGE-GATED-RESTORE-\(UUID().uuidString)", onboardProfileCount: 1, profileID: .basiliskV3Pro)
        let storedSnapshot = makeRefactorSettingsSnapshot(color: RGBColor(r: 20, g: 30, b: 40), zoneID: "scroll_wheel")
        let preferenceStore = DevicePreferenceStore()
        preferenceStore.persistConnectBehavior(.restoreOpenSnekSettings, device: device)
        preferenceStore.persistDeviceSettingsSnapshot(storedSnapshot, device: device)
        UserDefaults.standard.set(false, forKey: DeveloperRuntimeOptions.settingStorageEnabledDefaultsKey)
        defer {
            UserDefaults.standard.removeObject(forKey: DeveloperRuntimeOptions.settingStorageEnabledDefaultsKey)
            clearRefactorPreferences(for: device)
        }

        let backend = AppStateRefactorStubBackend(devices: [device], stateByDeviceID: [device.id: makeRefactorTestState(device: device, telemetry: RefactorTestStateTelemetry(connection: "usb", batteryPercent: 71, dpiValues: [800, 1600, 3200], activeStage: 1))])
        let appState = await MainActor.run { AppState(launchRole: .app, backend: backend, autoStart: false) }

        await MainActor.run {
            appState.deviceStore.devices = [device]
            appState.deviceStore.selectedDeviceID = device.id
            appState.deviceController.syncSelectedDevicePresentation(deviceID: device.id)
        }

        await MainActor.run { appState.editorStore.editableActiveStage = 1 }
        await appState.editorStore.applyDpiStages()
        try await waitForRefactorCondition { await backend.applyCount() >= 1 }

        let snapshotAfterUnstoredEdit = preferenceStore.loadPersistedDeviceSettingsSnapshot(device: device)
        XCTAssertEqual(snapshotAfterUnstoredEdit, storedSnapshot)
        let rehydrationAppState = await MainActor.run { AppState(launchRole: .app, backend: backend, autoStart: false) }
        await MainActor.run {
            rehydrationAppState.deviceStore.devices = [device]
            rehydrationAppState.deviceStore.selectedDeviceID = device.id
            rehydrationAppState.deviceController.syncSelectedDevicePresentation(deviceID: device.id)
        }

        let restoredActiveStage = await MainActor.run { rehydrationAppState.editorStore.editableActiveStage }
        XCTAssertEqual(restoredActiveStage, storedSnapshot.activeStage)
    }

    func testNonLightingApplyDoesNotOverwriteStoredSnapshotLightingFromStaleEditorState() async throws {
        let device = makeRefactorUSBLightingRestoreDevice(id: "usb-stale-lighting-snapshot-device", serial: "USB-STALE-LIGHT-\(UUID().uuidString)")
        let storedSnapshot = makeRefactorSettingsSnapshot(color: RGBColor(r: 255, g: 255, b: 255), zoneID: "scroll_wheel")
        let preferenceStore = DevicePreferenceStore()
        preferenceStore.persistConnectBehavior(.restoreOpenSnekSettings, device: device)
        preferenceStore.persistDeviceSettingsSnapshot(storedSnapshot, device: device)
        defer { clearRefactorPreferences(for: device) }

        let backend = AppStateRefactorStubBackend(devices: [device], stateByDeviceID: [device.id: makeRefactorTestState(device: device, telemetry: RefactorTestStateTelemetry(connection: "usb", batteryPercent: 73, dpiValues: [800, 1600, 3200], activeStage: 1))])
        let appState = await MainActor.run { AppState(launchRole: .app, backend: backend, autoStart: false) }

        await MainActor.run {
            appState.deviceStore.devices = [device]
            appState.deviceStore.selectedDeviceID = device.id
            appState.deviceController.syncSelectedDevicePresentation(deviceID: device.id)
            appState.editorStore.editableColor = RGBColor(r: 0, g: 255, b: 0)
            appState.editorStore.editableUSBLightingZoneID = "logo"
            appState.editorStore.editableActiveStage = 1
        }

        await appState.editorStore.applyDpiStages()
        try await waitForRefactorCondition { await backend.applyCount() >= 1 }

        let snapshotAfterApply = try XCTUnwrap(preferenceStore.loadPersistedDeviceSettingsSnapshot(device: device))
        XCTAssertEqual(snapshotAfterApply.primaryLightingColor, storedSnapshot.primaryLightingColor)
        XCTAssertEqual(snapshotAfterApply.usbLightingZoneID, storedSnapshot.usbLightingZoneID)
        XCTAssertEqual(snapshotAfterApply.lightingEffect, storedSnapshot.lightingEffect)

        let rehydrationAppState = await MainActor.run { AppState(launchRole: .app, backend: backend, autoStart: false) }
        await rehydrationAppState.deviceStore.refreshDevices()
        try await waitForRefactorCondition {
            await backend.recordedPatches().contains(where: { patch in patch.ledRGB?.r == storedSnapshot.primaryLightingColor?.r && patch.ledRGB?.g == storedSnapshot.primaryLightingColor?.g && patch.ledRGB?.b == storedSnapshot.primaryLightingColor?.b && patch.usbLightingZoneLEDIDs == [0x01] })
        }
    }

    func testUSBV3ProUsesRememberedLightingStateWithoutAutoApply() async throws {
        let device = MouseDevice(
            id: "usb-v3-pro-lighting-zone", vendor_id: 0x1532, product_id: 0x00AB, product_name: "Basilisk V3 Pro", transport: .usb, path_b64: "", serial: "USB-V3PRO-LIGHT-\(UUID().uuidString)", firmware: "1.0.0", location_id: 1, profile_id: .basiliskV3Pro, supports_advanced_lighting_effects: false,
            onboard_profile_count: 5)
        let persistedColor = RGBColor(r: 11, g: 22, b: 33)
        let preferenceStore = DevicePreferenceStore()
        preferenceStore.persistLightingColor(persistedColor, device: device, zoneID: "logo")
        preferenceStore.persistLightingZoneID("logo", device: device)
        defer { clearRefactorPreferences(for: device) }

        let backend = AppStateRefactorStubBackend(devices: [device], stateByDeviceID: [device.id: makeRefactorTestState(device: device, telemetry: RefactorTestStateTelemetry(connection: "usb", batteryPercent: 68, dpiValues: [1200, 2400, 3600], activeStage: 1))])
        let appState = await MainActor.run { AppState(launchRole: .app, backend: backend, autoStart: false) }

        await appState.deviceStore.refreshDevices()

        let applyCount = await backend.applyCount()
        let editableColor = await MainActor.run { appState.editorStore.editableColor }
        let editableZone = await MainActor.run { appState.editorStore.editableUSBLightingZoneID }

        XCTAssertEqual(applyCount, 0)
        XCTAssertEqual(editableColor, persistedColor)
        XCTAssertEqual(editableZone, "logo")
    }

    func testUSBPersistedSettingsSnapshotReappliesOnFirstHydrationUsingSavedZone() async throws {
        let device = makeRefactorUSBLightingRestoreDevice(id: "usb-lighting-device", serial: "USB-LIGHT-\(UUID().uuidString)")
        let persistedColor = RGBColor(r: 40, g: 50, b: 60)
        let preferenceStore = DevicePreferenceStore()
        preferenceStore.persistConnectBehavior(.restoreOpenSnekSettings, device: device)
        preferenceStore.persistDeviceSettingsSnapshot(makeRefactorSettingsSnapshot(color: persistedColor, zoneID: "scroll_wheel"), device: device)
        defer { clearRefactorPreferences(for: device) }

        let backend = AppStateRefactorStubBackend(devices: [device], stateByDeviceID: [device.id: makeRefactorTestState(device: device, telemetry: RefactorTestStateTelemetry(connection: "usb", batteryPercent: 73, dpiValues: [800, 1600, 3200], activeStage: 1))])
        let appState = await MainActor.run { AppState(launchRole: .app, backend: backend, autoStart: false) }

        await appState.deviceStore.refreshDevices()

        try await waitForRefactorCondition { await backend.applyCount() >= 1 }

        let patches = await backend.recordedPatches()
        let patch = try XCTUnwrap(patches.first)
        let editableColor = await MainActor.run { appState.editorStore.editableColor }
        let editableZone = await MainActor.run { appState.editorStore.editableUSBLightingZoneID }

        XCTAssertEqual(patch.ledRGB?.r, persistedColor.r)
        XCTAssertEqual(patch.ledRGB?.g, persistedColor.g)
        XCTAssertEqual(patch.ledRGB?.b, persistedColor.b)
        XCTAssertNil(patch.lightingEffect)
        XCTAssertEqual(patch.usbLightingZoneLEDIDs, [0x01])
        XCTAssertEqual(editableColor, persistedColor)
        XCTAssertEqual(editableZone, "scroll_wheel")
    }

    func testSelectedDevicePresentationHydratesPersistedSettingsSnapshotBeforeStateRefresh() async throws {
        let device = makeRefactorUSBLightingRestoreDevice(id: "usb-selected-lighting-device", serial: "USB-SELECTED-LIGHT-\(UUID().uuidString)")
        let persistedColor = RGBColor(r: 91, g: 102, b: 113)
        let preferenceStore = DevicePreferenceStore()
        preferenceStore.persistConnectBehavior(.restoreOpenSnekSettings, device: device)
        preferenceStore.persistDeviceSettingsSnapshot(makeRefactorSettingsSnapshot(color: persistedColor, zoneID: "scroll_wheel"), device: device)
        defer { clearRefactorPreferences(for: device) }

        let backend = AppStateRefactorStubBackend(devices: [], stateByDeviceID: [:])
        let appState = await MainActor.run { AppState(launchRole: .app, backend: backend, autoStart: false) }

        await MainActor.run { _ = appState.deviceController.applyDeviceList([device], source: "refresh") }

        let selectedDeviceID = await MainActor.run { appState.deviceStore.selectedDeviceID }
        let editableColor = await MainActor.run { appState.editorStore.editableColor }
        let editableZone = await MainActor.run { appState.editorStore.editableUSBLightingZoneID }
        let editableActiveStage = await MainActor.run { appState.editorStore.editableActiveStage }
        let applyCount = await backend.applyCount()

        XCTAssertEqual(selectedDeviceID, device.id)
        XCTAssertEqual(editableColor, persistedColor)
        XCTAssertEqual(editableZone, "scroll_wheel")
        XCTAssertEqual(editableActiveStage, 3)
        XCTAssertEqual(applyCount, 0)
    }

    func testSelectedDeviceLiveDpiStillHydratesWhilePersistedConnectPresentationIsHeld() async throws {
        let device = makeRefactorUSBLightingRestoreDevice(id: "usb-selected-live-dpi-device", serial: "USB-SELECTED-LIVE-DPI-\(UUID().uuidString)")
        let preferenceStore = DevicePreferenceStore()
        preferenceStore.persistConnectBehavior(.restoreOpenSnekSettings, device: device)
        preferenceStore.persistDeviceSettingsSnapshot(
            PersistedDeviceSettingsSnapshot(
                stageCount: 5, stageValues: [600, 900, 1000, 1200, 1400], stagePairs: [DpiPair(x: 600, y: 600), DpiPair(x: 900, y: 900), DpiPair(x: 1000, y: 1000), DpiPair(x: 1200, y: 1200), DpiPair(x: 1400, y: 1400)], activeStage: 3, pollRate: 500, sleepTimeout: 420, lowBatteryThresholdRaw: 0x20,
                scrollMode: 1, scrollAcceleration: true, scrollSmartReel: false, ledBrightness: 77, primaryLightingColor: RGBColor(r: 91, g: 102, b: 113), lightingEffect: nil, usbLightingZoneID: "scroll_wheel", buttonBindings: [:]), device: device)
        defer { clearRefactorPreferences(for: device) }

        let backend = AppStateRefactorStubBackend(devices: [], stateByDeviceID: [:])
        let appState = await MainActor.run { AppState(launchRole: .app, backend: backend, autoStart: false) }

        await MainActor.run { _ = appState.deviceController.applyDeviceList([device], source: "refresh") }

        let persistedActiveStage = await MainActor.run { appState.editorStore.editableActiveStage }
        XCTAssertEqual(persistedActiveStage, 3)

        let liveState = makeRefactorTestState(device: device, telemetry: RefactorTestStateTelemetry(connection: "usb", batteryPercent: 81, dpiValues: [600, 900, 1000, 1200, 1400], activeStage: 0))

        await MainActor.run { appState.deviceController.applyBackendDeviceStateUpdate(deviceID: device.id, state: liveState, updatedAt: Date(timeIntervalSince1970: 1_777_909_776)) }

        let liveActiveStage = await MainActor.run { appState.editorStore.editableActiveStage }
        XCTAssertEqual(liveActiveStage, 1)
    }

    func testSelectedDeviceBackendStateUpdatePreservesPendingLocalEditsWhileUpdatingLiveDpiPresentation() async {
        let device = makeRefactorTestDevice(id: "backend-state-pending-live-dpi-device", transport: .usb, serial: "BACKEND-STATE-PENDING-LIVE-DPI-\(UUID().uuidString)", onboardProfileCount: 1, profileID: .basiliskV3Pro)
        let appState = await MainActor.run { AppState(launchRole: .app, backend: AppStateRefactorStubBackend(devices: [], stateByDeviceID: [:]), autoStart: false) }

        let initialState = makeRefactorTestState(device: device, telemetry: RefactorTestStateTelemetry(connection: "usb", batteryPercent: 81, dpiValues: [600, 900, 1000, 1200, 1400], activeStage: 1))
        let liveState = makeRefactorTestState(device: device, telemetry: RefactorTestStateTelemetry(connection: "usb", batteryPercent: 81, dpiValues: [600, 900, 1000, 1200, 1400], activeStage: 3))

        await MainActor.run {
            _ = appState.deviceController.applyDeviceList([device], source: "refresh")
            appState.deviceController.applyBackendDeviceStateUpdate(deviceID: device.id, state: initialState, updatedAt: Date(timeIntervalSince1970: 1_777_909_780))
            appState.editorStore.editablePollRate = 500
            appState.applyController.markLocalEditsPending()
            appState.deviceController.applyBackendDeviceStateUpdate(deviceID: device.id, state: liveState, updatedAt: Date(timeIntervalSince1970: 1_777_909_781))
        }

        let liveActiveStage = await MainActor.run { appState.editorStore.editableActiveStage }
        let editablePollRate = await MainActor.run { appState.editorStore.editablePollRate }

        XCTAssertEqual(liveActiveStage, 4)
        XCTAssertEqual(editablePollRate, 500)
    }
}
