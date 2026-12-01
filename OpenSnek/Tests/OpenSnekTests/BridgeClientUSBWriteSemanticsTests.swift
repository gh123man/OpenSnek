import XCTest
@testable import OpenSnek
import OpenSnekCore

/// Exercises bridge client USB write semantics behavior.
final class BridgeClientUSBWriteSemanticsTests: XCTestCase {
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
