import XCTest
import OpenSnekAppSupport
import OpenSnekCore
import OpenSnekProtocols
@testable import OpenSnek

/// Exercises Naga V2 HyperSpeed Bluetooth identity, battery telemetry, and active button readback.
final class NagaV2HyperspeedBluetoothTests: XCTestCase {
    private var device: MouseDevice {
        MouseDevice(id: "naga-v2-hs-bt-test", vendor_id: 0x068E, product_id: 0x00B5, product_name: "Naga V2 HS", transport: .bluetooth, path_b64: "", serial: nil, firmware: nil, profile_id: .nagaV2Hyperspeed, button_layout: DeviceProfiles.nagaV2HyperspeedBluetooth.buttonLayout)
    }

    func testResolvesBluetoothProfileWithReceiverButtonLayout() throws {
        let profile = try XCTUnwrap(DeviceProfiles.resolve(vendorID: 0x068E, productID: 0x00B5, transport: .bluetooth))
        XCTAssertEqual(profile.id, .nagaV2Hyperspeed)
        XCTAssertEqual(profile.buttonLayout.writableSlots, DeviceProfiles.nagaV2HyperspeedUSB.buttonLayout.writableSlots)
        XCTAssertTrue(profile.supportedLightingEffects.isEmpty)
        XCTAssertFalse(profile.supportsLightingBrightnessControls)
        XCTAssertNil(DeviceProfiles.resolve(vendorID: 0x068E, productID: 0x00B5, transport: .usb))
    }

    @MainActor func testBluetoothEditorReadsCurrentLaneAndPreservesUnansweredSlots() async throws {
        let mouse = device
        let payload = Data([0x40, 0x00, 0x02, 0x02, 0x02, 0x01, 0x00, 0x00, 0x04, 0x1E, 0, 0, 0, 0, 0, 0])
        let block = try XCTUnwrap(BLEVendorProtocol.extractBluetoothFunctionBlock(payload: payload, target: 0, slot: 64, profileID: mouse.profile_id))
        let binding = try XCTUnwrap(ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 64, functionBlock: block, profileID: mouse.profile_id))
        XCTAssertEqual(binding.kind, .keyboardSimple)
        XCTAssertEqual(binding.hidKey, 4)
        XCTAssertNil(BLEVendorProtocol.extractBluetoothFunctionBlock(payload: payload.dropLast(), target: 0, slot: 64, profileID: mouse.profile_id))

        let suite = "NagaActiveBindings-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DevicePreferenceStore(defaults: defaults)
        let cached = ButtonBindingDraft(kind: .rightClick, hidKey: 4, turboEnabled: false, turboRate: 142)
        store.savePersistedButtonBindings(device: mouse, bindings: [64: cached, 65: cached], profile: 1)
        let backend = AppStateRefactorStubBackend(devices: [mouse], stateByDeviceID: [:])
        let app = AppState(launchRole: .app, backend: backend, autoStart: false, preferenceStore: store)
        app.deviceStore.devices = [mouse]
        app.deviceStore.selectedDeviceID = mouse.id

        // An unanswered read retains both previously saved slots.
        await app.editorController.hydrateButtonBindingsIfNeeded(device: mouse)
        XCTAssertEqual(app.editorStore.editableButtonBindings[64], cached)
        XCTAssertEqual(store.loadPersistedButtonBindings(device: mouse, profile: 1)[65], cached)

        // A later successful read fills the answered slots.
        await backend.setOnboardSnapshot(makeRefactorOnboardProfileSnapshot(profileID: 0, name: "Active", buttonBindings: [64: binding]), forDeviceID: mouse.id)
        await app.editorController.hydrateButtonBindingsIfNeeded(device: mouse)
        await app.editorController.hydrateButtonBindingsIfNeeded(device: mouse)
        XCTAssertEqual(app.editorStore.editableButtonBindings[64], binding)
        XCTAssertEqual(app.editorStore.editableButtonBindings[65], cached)
        XCTAssertEqual(store.loadPersistedButtonBindings(device: mouse, profile: 1)[64], binding)
        let reads = await backend.onboardButtonReadCount(deviceID: mouse.id, profileID: 0)
        XCTAssertEqual(reads, 2)
        // After switching away from Bluetooth, the receiver can change these same bindings.
        app.editorController.removeHydratedState(for: [mouse.id])
        await backend.setOnboardSnapshot(makeRefactorOnboardProfileSnapshot(profileID: 0, name: "Active", buttonBindings: [64: cached]), forDeviceID: mouse.id)
        await app.editorController.hydrateButtonBindingsIfNeeded(device: mouse)
        XCTAssertEqual(app.editorStore.editableButtonBindings[64], cached)
        let writes = await backend.applyCount()
        XCTAssertEqual(writes, 0)
    }

    @MainActor func testLateBluetoothReadPreservesAnEditorChange() async throws {
        let mouse = device
        let suite = "NagaPendingBinding-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DevicePreferenceStore(defaults: defaults)
        let oldBinding = ButtonBindingDraft(kind: .rightClick, hidKey: 4, turboEnabled: false, turboRate: 142)
        let backend = AppStateRefactorStubBackend(devices: [mouse], stateByDeviceID: [:])
        await backend.setOnboardSnapshot(makeRefactorOnboardProfileSnapshot(profileID: 0, name: "Active", buttonBindings: [64: oldBinding]), forDeviceID: mouse.id)
        await backend.holdOnboardProfileButtonRead(deviceID: mouse.id, profileID: 0)
        let app = AppState(launchRole: .app, backend: backend, autoStart: false, preferenceStore: store)
        app.deviceStore.devices = [mouse]
        app.deviceStore.selectedDeviceID = mouse.id
        let read = Task { await app.editorController.hydrateButtonBindingsIfNeeded(device: mouse) }
        await backend.waitForOnboardProfileButtonReadToStart(deviceID: mouse.id, profileID: 0)
        app.editorStore.updateButtonBindingKind(slot: 64, kind: .middleClick)
        await backend.releaseOnboardProfileButtonRead(deviceID: mouse.id, profileID: 0)
        await read.value
        XCTAssertEqual(app.editorStore.editableButtonBindings[64]?.kind, .middleClick)
    }

    // Captured: 05 81 00 01 -> ff and 05 80 00 01 -> 01 on a full AA cell.
    func testAABatteryIsByteScaledAndNeverCharging() {
        let state = BridgeClient.resolveBluetoothBatteryState(device: device, vendorRaw: 0xFF, vendorStatus: 0x01, usbFallback: nil)
        XCTAssertEqual(state.percent, 100)
        XCTAssertEqual(state.charging, false)
        XCTAssertEqual(BridgeClient.resolveBluetoothBatteryState(device: device, vendorRaw: 0x80, vendorStatus: 0x01, usbFallback: nil).percent, 50)
    }
}
