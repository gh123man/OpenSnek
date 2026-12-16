import XCTest
@testable import OpenSnek
import OpenSnekCore
import OpenSnekHardware

/// Exercises bridge client USB write semantics behavior.
final class BridgeClientUSBWriteSemanticsTests: XCTestCase {
    func test35KReconnectLoopWithActiveLightingBacksOffControlTraffic() async throws {
        let client = BridgeClient(startHIDMonitoring: false)
        try await client.exerciseLightingReconnectLoop()
    }

    func testReceiverRestoreSendsLightingAfterVerifiedSingleStageDPI() async throws {
        let client = BridgeClient(startHIDMonitoring: false)
        let state = try await client.exerciseReceiverLightingRestore(lightingAccepted: true)
        XCTAssertEqual(state.dpi_stages.values, [1400])
    }

    func testReceiverRestoreReportsRejectedLightingAfterVerifiedDPI() async {
        let client = BridgeClient(startHIDMonitoring: false)
        do {
            _ = try await client.exerciseReceiverLightingRestore(lightingAccepted: false)
            XCTFail("A rejected wheel effect must fail the restore")
        } catch { XCTAssertTrue(error.localizedDescription.contains("Failed to set lighting effect"), error.localizedDescription) }
    }

    func testDeathAdderEssentialDefaultRestoresForwardFromKeyboard() throws {
        let profile = DeviceProfiles.deathAdderEssential2021USB
        let draft = ButtonBindingSupport.defaultButtonBinding(for: 5, profileID: profile.id)
        let block = ButtonBindingSupport.usbFunctionBlockForWrite(slot: 5, draft: draft, profileID: profile.id)
        XCTAssertEqual(block, [1, 1, 5, 0, 0, 0, 0])
        for target: UInt8 in [1, 0] {
            let header: [UInt8] = [2, 0xFF, 0, 0, 0, 10, 2, 0x8C, target, 5]
            let old = header + [0, 2, 2, 0, 0x1B, 0, 0, 0]
            let original = try XCTUnwrap(ButtonBindingSupport.extractUSBFunctionBlock(response: old, profile: target, slot: 5, hypershift: 0, profileID: profile.id))
            XCTAssertEqual(ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 5, functionBlock: original, profileID: profile.id)?.kind, .keyboardSimple)
            XCTAssertNotEqual(original, block)
            let payload = BridgeClient.USBRawButtonBindingWrite(profile: target, slot: 5, functionBlock: block).arguments
            XCTAssertEqual(payload, [target, 5, 0, 1, 1, 5, 0, 0, 0, 0])
            let readback = header + [0, 1, 1, 5, 0, 0, 0, 0]
            XCTAssertEqual(ButtonBindingSupport.extractUSBFunctionBlock(response: readback, profile: target, slot: 5, hypershift: 0, profileID: profile.id, expectedStoredFlag: payload[2]), block)
        }
    }

    func testUSBButtonWriteFailsWhenPersistentLayerFails() { XCTAssertFalse(BridgeClient.usbButtonWriteSucceeded(writePersistentLayer: true, writeDirectLayer: true, wrotePersistent: false, wroteDirect: true)) }

    func testUSBButtonWriteFailsWhenDirectLayerFails() { XCTAssertFalse(BridgeClient.usbButtonWriteSucceeded(writePersistentLayer: true, writeDirectLayer: true, wrotePersistent: true, wroteDirect: false)) }

    func testUSBButtonWriteSucceedsWhenOnlyPersistentLayerRequestedAndWritten() { XCTAssertTrue(BridgeClient.usbButtonWriteSucceeded(writePersistentLayer: true, writeDirectLayer: false, wrotePersistent: true, wroteDirect: false)) }

    func testUSBButtonWriteSucceedsWhenOnlyDirectLayerRequestedAndWritten() { XCTAssertTrue(BridgeClient.usbButtonWriteSucceeded(writePersistentLayer: false, writeDirectLayer: true, wrotePersistent: false, wroteDirect: true)) }

    func testOnboardProfileMetadataDefaultsToSynapseCompatibleOwnerHash() {
        let metadata = OnboardProfileMetadata(name: "Slot 2")

        XCTAssertTrue(metadata.hasSynapseCompatibleOwner)
        XCTAssertEqual(metadata.owner.count, 64)
        XCTAssertEqual(OnboardProfileMetadata.normalizedOwner("OpenSnek"), OnboardProfileMetadata.synapseCompatibleFallbackOwner)
    }

    func testPreferredProfileOwnerForWriteUsesExistingHashWhenPreferredIsDefault() {
        let existing = "5ed8944a85a9763fd315852f448cb7de36c5e928e13b3be427f98f7dc455f141"
        let explicit = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"

        XCTAssertEqual(BridgeClient.preferredProfileOwnerForWrite(preferred: OnboardProfileMetadata.synapseCompatibleFallbackOwner, existing: existing), existing)
        XCTAssertEqual(BridgeClient.preferredProfileOwnerForWrite(preferred: explicit, existing: existing), explicit)
        XCTAssertEqual(BridgeClient.preferredProfileOwnerForWrite(preferred: "OpenSnek", existing: nil), OnboardProfileMetadata.synapseCompatibleFallbackOwner)
    }

    func testDeathAdderEssentialClampsBothAxesAndPreservesActiveID() throws {
        let device = MouseDevice(id: "essential", vendor_id: 0x1532, product_id: 0x0098, product_name: "Razer DeathAdder Essential", transport: .usb, path_b64: "", serial: nil, firmware: nil)
        let pairs = [DpiPair(x: 2600, y: 2600), DpiPair(x: 8000, y: 9000)]
        let args = try XCTUnwrap(BridgeClient.usbDPIStageWriteArgs(profileID: 1, activeStage: 1, pairs: pairs, stageIDs: [1, 2, 3, 4, 5], device: device))
        XCTAssertEqual(Array(args.prefix(3)), [1, 2, 2])
        XCTAssertEqual(Array(args[10...14]), [2, 0x19, 0, 0x19, 0])
    }

    func testUSBDPIStageWriteArgsCanDeclareLogicalCountWithFixedRows() throws {
        let device = makeRefactorTestDevice(id: "usb-dpi-stage-write-args", transport: .usb, serial: "USB-DPI-STAGE-WRITE-ARGS", onboardProfileCount: 5, profileID: .basiliskV3Pro)

        let args = try XCTUnwrap(BridgeClient.usbDPIStageWriteArgs(profileID: 0x02, activeStage: 0, pairs: [DpiPair(x: 800, y: 800), DpiPair(x: 1600, y: 1600), DpiPair(x: 3200, y: 3200)], stageIDs: nil, device: device))

        XCTAssertEqual(args.count, 38)
        XCTAssertEqual(args[0], 0x02)
        XCTAssertEqual(args[1], 0x00)
        XCTAssertEqual(args[2], 0x03)
        XCTAssertEqual(Array(args.dropFirst(3)), [0x00, 0x03, 0x20, 0x03, 0x20, 0x00, 0x00, 0x01, 0x06, 0x40, 0x06, 0x40, 0x00, 0x00, 0x02, 0x0C, 0x80, 0x0C, 0x80, 0x00, 0x00, 0x03, 0x0C, 0x80, 0x0C, 0x80, 0x00, 0x00, 0x04, 0x0C, 0x80, 0x0C, 0x80, 0x00, 0x00])
    }

    func testUSBDPIStageWriteArgsCanDeclareFixedRowsForStoredProfileWrites() throws {
        let device = makeRefactorTestDevice(id: "usb-dpi-stage-write-args-fixed-count", transport: .usb, serial: "USB-DPI-STAGE-WRITE-ARGS-FIXED-COUNT", onboardProfileCount: 5, profileID: .basiliskV3Pro)

        let args = try XCTUnwrap(BridgeClient.usbDPIStageWriteArgs(profileID: 0x02, activeStage: 0, pairs: [DpiPair(x: 800, y: 800), DpiPair(x: 1600, y: 1600), DpiPair(x: 3200, y: 3200)], stageIDs: nil, device: device, declaredCountMode: .fixedRowCount))

        XCTAssertEqual(args.count, 38)
        XCTAssertEqual(args[0], 0x02)
        XCTAssertEqual(args[1], 0x00)
        XCTAssertEqual(args[2], 0x05)
        XCTAssertEqual(Array(args.dropFirst(3)), [0x00, 0x03, 0x20, 0x03, 0x20, 0x00, 0x00, 0x01, 0x06, 0x40, 0x06, 0x40, 0x00, 0x00, 0x02, 0x0C, 0x80, 0x0C, 0x80, 0x00, 0x00, 0x03, 0x0C, 0x80, 0x0C, 0x80, 0x00, 0x00, 0x04, 0x0C, 0x80, 0x0C, 0x80, 0x00, 0x00])
    }

    func testUSBActiveLayerDPIStageWriteArgsUseLogicalCount() throws {
        let device = makeRefactorTestDevice(id: "usb-active-layer-dpi-stage-write-args", transport: .usb, serial: "USB-ACTIVE-LAYER-DPI-STAGE-WRITE-ARGS", onboardProfileCount: 5, profileID: .basiliskV3Pro)
        let dpi = OnboardDPIProfileSnapshot(scalar: DpiPair(x: 1600, y: 1600), activeStage: 1, pairs: [DpiPair(x: 800, y: 800), DpiPair(x: 1600, y: 1600), DpiPair(x: 3200, y: 3200)], stageIDs: [0x01, 0x02, 0x03, 0x04, 0x05])

        let args = try XCTUnwrap(BridgeClient.usbActiveLayerDPIStageWriteArgs(dpi: dpi, device: device))

        XCTAssertEqual(args.count, 38)
        XCTAssertEqual(Array(args.prefix(3)), [0x00, 0x02, 0x03])
        XCTAssertEqual(Array(args.dropFirst(3)), [0x01, 0x03, 0x20, 0x03, 0x20, 0x00, 0x00, 0x02, 0x06, 0x40, 0x06, 0x40, 0x00, 0x00, 0x03, 0x0C, 0x80, 0x0C, 0x80, 0x00, 0x00, 0x04, 0x0C, 0x80, 0x0C, 0x80, 0x00, 0x00, 0x05, 0x0C, 0x80, 0x0C, 0x80, 0x00, 0x00])
    }

    func testUSBStoredProfileDPIWriteSnapshotPadsHiddenRowsWithLastLogicalStage() throws {
        let requested = OnboardDPIProfileSnapshot(scalar: DpiPair(x: 800, y: 800), activeStage: 0, pairs: [DpiPair(x: 800, y: 800), DpiPair(x: 1600, y: 1600), DpiPair(x: 3200, y: 3200)])
        let context = OnboardDPIProfileSnapshot(scalar: DpiPair(x: 1000, y: 1000), activeStage: 2, pairs: [DpiPair(x: 1200, y: 1200), DpiPair(x: 800, y: 800), DpiPair(x: 1000, y: 1000), DpiPair(x: 1200, y: 1200), DpiPair(x: 1400, y: 1400)], stageIDs: [0x00, 0x01, 0x02, 0x03, 0x04])
        let device = makeRefactorTestDevice(id: "usb-dpi-stage-write-context", transport: .usb, serial: "USB-DPI-STAGE-WRITE-CONTEXT", onboardProfileCount: 5, profileID: .basiliskV3Pro)

        let adapted = BridgeClient.usbStoredProfileDPIWriteSnapshot(requested: requested, slotContext: context)
        let args = try XCTUnwrap(BridgeClient.usbDPIStageWriteArgs(profileID: 0x02, activeStage: adapted.activeStage ?? 0, pairs: adapted.pairs, stageIDs: adapted.stageIDs, device: device, declaredCountMode: .fixedRowCount))

        XCTAssertEqual(adapted.scalar, DpiPair(x: 800, y: 800))
        XCTAssertEqual(adapted.activeStage, 2)
        XCTAssertEqual(adapted.pairs, [DpiPair(x: 800, y: 800), DpiPair(x: 1600, y: 1600), DpiPair(x: 3200, y: 3200), DpiPair(x: 3200, y: 3200), DpiPair(x: 3200, y: 3200)])
        XCTAssertEqual(adapted.stageIDs, [0x00, 0x01, 0x02, 0x03, 0x04])
        XCTAssertEqual(Array(args.prefix(3)), [0x02, 0x02, 0x05])
    }

    func testBaseSlotReadbackKeepsOneRequestedStageAcrossRepeatedProfileReads() async {
        let client = BridgeClient(startHIDMonitoring: false)
        let device = makeRefactorTestDevice(id: "base-dpi", transport: .usb, serial: "BASE-DPI", onboardProfileCount: 5, profileID: .basiliskV3Pro)
        let pair = DpiPair(x: 1200, y: 1200)
        let requested = OnboardDPIProfileSnapshot(scalar: pair, activeStage: 0, pairs: [pair])
        let stored = OnboardDPIProfileSnapshot(scalar: pair, activeStage: 3, pairs: Array(repeating: pair, count: 5), stageIDs: [1, 2, 3, 4, 5])
        await client.rememberUSBLogicalOnboardDPI(requested, device: device, profileID: 1)

        for _ in 0..<2 {
            let readback = await client.usbLogicalDPIReadback(stored, device: device, profileID: 1)
            XCTAssertEqual(readback.values, [1200])
            XCTAssertEqual(readback.activeStage, 0)
            XCTAssertEqual(readback.stageIDs, stored.stageIDs)
        }
        let otherSlot = await client.usbLogicalDPIReadback(stored, device: device, profileID: 2)
        XCTAssertEqual(otherSlot, stored)

        var changedPairs = stored.pairs
        changedPairs[4] = DpiPair(x: 1200, y: 2400)
        let changed = OnboardDPIProfileSnapshot(scalar: pair, activeStage: 3, pairs: changedPairs, stageIDs: stored.stageIDs)
        let externalEdit = await client.usbLogicalDPIReadback(changed, device: device, profileID: 1)
        XCTAssertEqual(externalEdit, changed)
        let cached = await client.cachedUSBLogicalOnboardDPI(device: device, profileID: 1)
        XCTAssertNil(cached)
    }

    func testUSBLogicalOnboardDPICacheKeepsReducedProfilesOnly() async {
        let client = BridgeClient(startHIDMonitoring: false)
        let device = makeRefactorTestDevice(id: "usb-logical-dpi-cache", transport: .usb, serial: "USB-LOGICAL-DPI-CACHE", onboardProfileCount: 5, profileID: .basiliskV3Pro)
        let reduced = OnboardDPIProfileSnapshot(scalar: DpiPair(x: 1600, y: 1600), activeStage: 1, pairs: [DpiPair(x: 800, y: 800), DpiPair(x: 1600, y: 1600), DpiPair(x: 3200, y: 3200)])
        let full = OnboardDPIProfileSnapshot(scalar: DpiPair(x: 6400, y: 6400), activeStage: 3, pairs: [DpiPair(x: 800, y: 800), DpiPair(x: 1600, y: 1600), DpiPair(x: 3200, y: 3200), DpiPair(x: 6400, y: 6400), DpiPair(x: 12000, y: 12000)])

        await client.rememberUSBLogicalOnboardDPI(reduced, device: device, profileID: 3)
        let cachedReduced = await client.cachedUSBLogicalOnboardDPI(device: device, profileID: 3)

        XCTAssertEqual(cachedReduced?.pairs, reduced.pairs)
        XCTAssertEqual(cachedReduced?.activeStage, 1)

        await client.rememberUSBLogicalOnboardDPI(full, device: device, profileID: 3)
        let cachedFull = await client.cachedUSBLogicalOnboardDPI(device: device, profileID: 3)

        XCTAssertNil(cachedFull)
    }
}

/// Replays the combined receiver restore against simulated USB write acknowledgements.
private extension BridgeClient {
    func exerciseLightingReconnectLoop() async throws {
        let mouse = makeRefactorTestDevice(id: "wired-35k", transport: .usb, serial: "replug", onboardProfileCount: 5, profileID: .basiliskV335K)
        let now = Date()
        func presence(_ change: HIDDevicePresenceChangeKind, _ offset: TimeInterval) {
            handleHIDDevicePresenceEvent(HIDDevicePresenceEvent(deviceID: mouse.id, vendorID: mouse.vendor_id, productID: mouse.product_id, locationID: 1, transport: .usb, change: change, observedAt: now.addingTimeInterval(offset)))
        }
        func frame(_ interface: String, online: Bool, mayProbe: Bool = true, mayWrite: Bool = true) throws -> Bool {
            try writeReachableUSBLightingFrame(
                deviceID: mouse.id, interfaceID: interface,
                probe: {
                    XCTAssertTrue(mayProbe, "Unexpected control read")
                    return online
                },
                write: {
                    XCTAssertTrue(mayWrite, "Unexpected lighting write")
                    return true
                })
        }
        XCTAssertThrowsError(try frame("original", online: false, mayWrite: false))
        XCTAssertTrue(try frame("original", online: true))
        XCTAssertTrue(try frame("original", online: true, mayProbe: false))

        for offset in [-10.0, -5.0, 0.0] {
            presence(.disconnected, offset - 1)
            presence(.connected, offset)
        }
        XCTAssertEqual(usbReconnectSettleUntilByDeviceID[mouse.id], now.addingTimeInterval(30))
        do {
            try await writeSoftwareLightingFrame(device: mouse, frame: USBLightingFramePatch(colors: [RGBPatch(r: 1, g: 2, b: 3)]))
            XCTFail("Reconnect must suspend the frame writer")
        } catch BridgeError.usbMouseUnavailable {}
        do {
            _ = try await usbControlAvailability(device: mouse)
            XCTFail("Polling must back off during the reconnect loop")
        } catch BridgeError.usbMouseUnavailable {}
        XCTAssertThrowsError(try frame("original", online: true, mayProbe: false, mayWrite: false))
        XCTAssertTrue(try writeReachableUSBLightingFrame(deviceID: "second-mouse", interfaceID: "other-control", probe: { true }, write: { true }))
        presence(.disconnected, 9)
        presence(.connected, 10)
        XCTAssertEqual(usbReconnectSettleUntilByDeviceID[mouse.id], now.addingTimeInterval(40))

        // Model the completed discovery refresh. Even the same interface must answer again.
        usbReconnectSettleUntilByDeviceID.removeValue(forKey: mouse.id)
        XCTAssertThrowsError(try frame("original", online: false, mayWrite: false))
        XCTAssertTrue(try frame("replacement", online: true))
        XCTAssertThrowsError(try frame("another-interface", online: false, mayWrite: false))

        presence(.disconnected, 80)
        presence(.connected, 81)
        XCTAssertEqual(usbReconnectSettleUntilByDeviceID[mouse.id], now.addingTimeInterval(83))
    }

    func exerciseReceiverLightingRestore(lightingAccepted: Bool) async throws -> MouseState {
        let device = makeRefactorUSBLightingRestoreDevice(id: "receiver-lighting", serial: "TEST")
        lastStateByDeviceID[device.id] = makeRefactorTestState(device: device, telemetry: .init(connection: "usb", batteryPercent: 100, dpiValues: [800], activeStage: 0))
        let patch = DevicePatch(dpiStages: [1400], lightingEffect: LightingEffectPatch(kind: .staticColor, primary: RGBPatch(r: 255, g: 255, b: 255)))
        var liveDPIVerified = false
        var writesAfterDPI = 0
        defer { XCTAssertEqual(writesAfterDPI, 1, "The wheel effect must reach the USB writer") }
        return try await applyUSBWrites(
            device: device, patch: patch, options: ApplyOptions(),
            runUSBWrite: { _ in
                guard liveDPIVerified else { return true }
                writesAfterDPI += 1
                return lightingAccepted
            },
            dpiReadback: USBDpiReadback(
                stages: { nil },
                live: {
                    liveDPIVerified = true
                    return (1400, 1400)
                }))
    }
}
