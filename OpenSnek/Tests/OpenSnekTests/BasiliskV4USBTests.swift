import XCTest
import OpenSnekCore
import OpenSnekProtocols
@testable import OpenSnek

/// Covers the receiver's observed addresses and preservation across stage-count changes.
final class BasiliskV4USBTests: XCTestCase {
    private let baseline: [UInt8] = [1, 3, 5, 1, 1, 0x90, 1, 0x90, 1, 0x90, 2, 3, 0x20, 3, 0x20, 3, 0x20, 3, 6, 0x40, 6, 0x40, 6, 0x40, 4, 0x0c, 0x80, 0x0c, 0x80, 0x0c, 0x80, 5, 0x19, 0, 0x19, 0, 0, 0]

    func testReceiverIdentityAndScopedCapabilities() throws {
        let profile = try XCTUnwrap(DeviceProfiles.resolve(vendorID: 0x1532, productID: 0x00EA, transport: .usb))
        XCTAssertEqual(profile.id, .basiliskV4Hyperspeed)
        XCTAssertTrue(profile.id.isBasiliskV4HyperspeedFamily)
        XCTAssertEqual(profile.usbTransactionID, 0x1F)
        XCTAssertEqual(profile.usbPollRateProtocol, .profileScoped)
        XCTAssertEqual(profile.supportedPollRates, [125, 500, 1000])
        XCTAssertEqual(profile.allUSBBrightnessLEDIDs, [0])
        XCTAssertEqual(profile.allUSBBrightnessReadLEDIDs, [10])
        XCTAssertEqual(profile.lightingLEDIDs(), [0])
        for kind in profile.supportedLightingEffects { XCTAssertEqual(profile.usbEffectLEDID(for: kind, target: 0), kind == .wave ? 0x0A : 0) }
        XCTAssertEqual(Set(profile.buttonLayout.writableSlots), [1, 2, 3, 4, 5, 9, 10, 14, 52, 53, 57, 128])
        XCTAssertEqual(Set(profile.supportedLightingEffects), [.off, .staticColor, .spectrum, .wave, .pulseRandom, .pulseSingle, .pulseDual])
        XCTAssertFalse(profile.supportsScrollModeControls)
        XCTAssertFalse(profile.supportsMappedOnboardProfileCRUD)
        XCTAssertNil(profile.softwareLightingFrameLayout)
        XCTAssertNil(profile.passiveDPIInput)
        XCTAssertNil(DeviceProfiles.resolve(vendorID: 0x068E, productID: 0x00EA, transport: .bluetooth))
    }

    func testWiredIdentityAndScopedCapabilities() throws {
        let profile = try XCTUnwrap(DeviceProfiles.resolve(vendorID: 0x1532, productID: 0x00EB, transport: .usb))
        XCTAssertEqual(profile.id, .basiliskV4HyperspeedWired)
        XCTAssertTrue(profile.id.isBasiliskV4HyperspeedFamily)
        XCTAssertFalse(profile.isLocallyValidated)
        XCTAssertEqual(profile.usbTransactionID, 0x1F)
        XCTAssertEqual(profile.usbPollRateProtocol, .extended)
        XCTAssertEqual(profile.supportedPollRates, [125, 250, 500, 1000])
        XCTAssertEqual(DeviceProfiles.maximumDPI(for: profile.id), 33_000)
        XCTAssertFalse(profile.supportsIndependentXYDPI)
        XCTAssertEqual(profile.allUSBBrightnessLEDIDs, [0x0A])
        XCTAssertEqual(profile.allUSBBrightnessReadLEDIDs, [0x0A])
        XCTAssertEqual(profile.lightingLEDIDs(), [0x0A])
        for kind in profile.supportedLightingEffects { XCTAssertEqual(profile.usbEffectLEDID(for: kind, target: 0x0A), 0x0A) }
        XCTAssertEqual(profile.buttonLayout, DeviceProfiles.basiliskV4HyperspeedUSB.buttonLayout)
        for slot in [14, 57, 128] {
            let native = try XCTUnwrap(ButtonBindingSupport.defaultUSBFunctionBlock(for: slot, profileID: .basiliskV4Hyperspeed))
            let draft = try XCTUnwrap(ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: slot, functionBlock: native, profileID: profile.id))
            XCTAssertEqual(draft.kind, .default)
            XCTAssertEqual(ButtonBindingSupport.usbFunctionBlockForWrite(slot: slot, draft: draft, profileID: profile.id), native)
        }
        XCTAssertEqual(Set(profile.supportedLightingEffects), [.off, .staticColor, .spectrum, .wave, .pulseRandom, .pulseSingle, .pulseDual])
        XCTAssertEqual(ButtonBindingSupport.defaultUSBFunctionBlock(for: 52, profileID: .basiliskV4HyperspeedWired), [0x0E, 0x01, 0x68, 0, 0x14, 0, 0])
        XCTAssertEqual(ButtonBindingSupport.defaultUSBFunctionBlock(for: 53, profileID: .basiliskV4HyperspeedWired), [0x0E, 0x01, 0x69, 0, 0x14, 0, 0])
        XCTAssertNil(DeviceProfiles.resolve(vendorID: 0x068E, productID: 0x00EB, transport: .bluetooth))
    }

    func testPollRateProtocolEncodingAndFiltering() throws {
        XCTAssertEqual(USBHIDProtocol.pollRateReadCommand(encoding: .extended), USBPollRateCommand(commandID: 0xC0, size: 2, args: [0, 0]))
        XCTAssertEqual(USBHIDProtocol.pollRateReadCommand(encoding: .profileScoped), USBPollRateCommand(commandID: 0x8E, size: 2, args: [1]))

        let extendedPairs: [(Int, UInt8)] = [(125, 0x40), (250, 0x20), (500, 0x10), (1000, 0x08)]
        for (hz, raw) in extendedPairs {
            XCTAssertEqual(USBHIDProtocol.pollRateWriteCommand(hz: hz, encoding: .extended), USBPollRateCommand(commandID: 0x40, size: 2, args: [0, raw]))
            var response = USBHIDProtocol.createReport(txn: 0x1F, classID: 0, cmdID: 0xC0, size: 2, args: [0, raw])
            response[0] = 2
            XCTAssertEqual(USBHIDProtocol.pollRate(from: response, encoding: .extended), hz)
        }
        // Reject extended responses targeting non-zero storage byte.
        var badExtended = USBHIDProtocol.createReport(txn: 0x1F, classID: 0, cmdID: 0xC0, size: 2, args: [1, 0x08])
        badExtended[0] = 2
        XCTAssertNil(USBHIDProtocol.pollRate(from: badExtended, encoding: .extended))

        let receiverPairs: [(Int, UInt8)] = [(125, 0x08), (500, 0x02), (1000, 0x01)]
        for (hz, raw) in receiverPairs {
            XCTAssertEqual(USBHIDProtocol.pollRateWriteCommand(hz: hz, encoding: .profileScoped), USBPollRateCommand(commandID: 0x0E, size: 2, args: [1, raw]))
            var response = USBHIDProtocol.createReport(txn: 0x1F, classID: 0, cmdID: 0x8E, size: 2, args: [1, raw])
            response[0] = 2
            XCTAssertEqual(USBHIDProtocol.pollRate(from: response, encoding: .profileScoped), hz)
        }
        XCTAssertNil(USBHIDProtocol.pollRateWriteCommand(hz: 250, encoding: .profileScoped))

        let wiredDevice = MouseDevice(id: "v4-wired", vendor_id: 0x1532, product_id: 0x00EB, product_name: "Basilisk V4 HyperSpeed (Wired)", transport: .usb, path_b64: "", serial: nil, firmware: nil, profile_id: .basiliskV4HyperspeedWired)
        let receiverDevice = MouseDevice(id: "v4-rx", vendor_id: 0x1532, product_id: 0x00EA, product_name: "Basilisk V4 HyperSpeed", transport: .usb, path_b64: "", serial: nil, firmware: nil, profile_id: .basiliskV4Hyperspeed)
        let patch250 = DevicePatch(pollRate: 250, lightingEffect: LightingEffectPatch(kind: .reactive))
        let wiredFiltered = patch250.supportedUSBControls(for: wiredDevice)
        XCTAssertEqual(wiredFiltered.pollRate, 250)
        XCTAssertNil(wiredFiltered.lightingEffect)
        let receiverFiltered = patch250.supportedUSBControls(for: receiverDevice)
        XCTAssertNil(receiverFiltered.pollRate)
        XCTAssertNil(receiverFiltered.lightingEffect)
    }

    func testWiredTwoStageCaptureRequiresFullBaselineBeforeWriting() {
        // Stored table in wired-dpi-restored.json: visible 1200/2200 DPI, hidden rows zeroed.
        let rows: [UInt8] = [1, 2, 2, 1, 4, 176, 4, 176, 0, 0, 2, 8, 152, 8, 152, 0, 0]
        let captured = rows + Array(repeating: UInt8(0), count: 21)
        XCTAssertNil(USBHIDProtocol.basiliskV4DPIBaseline(payload: captured, previous: nil))
        let retained = USBHIDProtocol.basiliskV4DPIBaseline(payload: captured, previous: baseline)
        XCTAssertEqual(retained, rows + baseline.dropFirst(rows.count))
    }

    func testSingleToMultipleStageTransitionPreservesObservedRowsAndOpaqueBytes() throws {
        let one = try XCTUnwrap(USBHIDProtocol.basiliskV4DPIWriteArgs(baseline: baseline, active: 0, pairs: [DpiPair(x: 1200, y: 1300)]))
        XCTAssertEqual(one[1], 1)
        XCTAssertEqual(one[2], 1)
        XCTAssertEqual(one[8...], baseline[8...])
        // Receiver pads omitted hidden rows with zeroes; they are not new stage data.
        let shortRead = Array(one.prefix(10)) + Array(repeating: UInt8(0), count: 28)
        XCTAssertNil(USBHIDProtocol.basiliskV4DPIBaseline(payload: shortRead, previous: nil))
        let retained = try XCTUnwrap(USBHIDProtocol.basiliskV4DPIBaseline(payload: shortRead, previous: one))
        let pairs = [DpiPair(x: 800, y: 900), DpiPair(x: 1600, y: 1700), DpiPair(x: 50_000, y: 32_000)]
        let three = try XCTUnwrap(USBHIDProtocol.basiliskV4DPIWriteArgs(baseline: retained, active: 2, pairs: pairs))
        XCTAssertEqual(three[1], 3)
        XCTAssertEqual(three[2], 3)
        XCTAssertEqual(Array(three[18...21]), [0x80, 0xe8, 0x7d, 0])
        for offset in [8, 9, 15, 16, 22, 23] { XCTAssertEqual(three[offset], baseline[offset]) }
        XCTAssertEqual(three[24...], baseline[24...])
        var bad = baseline
        bad[1] = 99
        XCTAssertNil(USBHIDProtocol.basiliskV4DPIWriteArgs(baseline: bad, active: 0, pairs: pairs))
        bad = baseline
        bad[10] = bad[3]
        XCTAssertNil(USBHIDProtocol.basiliskV4DPIWriteArgs(baseline: bad, active: 0, pairs: pairs))
    }

    func testEffectReadbackUsesPhysicalLEDEchoAndComparesChangedFields() {
        let args = BLEVendorProtocol.buildScrollLEDEffectArgs(effect: LightingEffectPatch(kind: .staticColor, primary: RGBPatch(r: 32, g: 160, b: 96)), ledID: 0)
        var response = USBHIDProtocol.createReport(txn: 0x1F, classID: 15, cmdID: 0x82, size: 12, args: [0, 10] + Array(args.dropFirst(2)))
        response[0] = 2
        XCTAssertTrue(USBHIDProtocol.basiliskV4LightingWriteMatches(response: response, args: args))
        response[14] = 255
        XCTAssertFalse(USBHIDProtocol.basiliskV4LightingWriteMatches(response: response, args: args))
        response[0] = 3
        XCTAssertFalse(USBHIDProtocol.basiliskV4LightingWriteMatches(response: response, args: args))

        for direction in [LightingWaveDirection.left, .right] {
            let waveArgs = BLEVendorProtocol.buildScrollLEDEffectArgs(effect: LightingEffectPatch(kind: .wave, waveDirection: direction), ledID: 0x0A)
            var waveResponse = USBHIDProtocol.createReport(txn: 0x1F, classID: 15, cmdID: 0x82, size: 12, args: [0, 10] + Array(waveArgs.dropFirst(2)))
            waveResponse[0] = 2
            XCTAssertTrue(USBHIDProtocol.basiliskV4LightingWriteMatches(response: waveResponse, args: waveArgs))
        }
    }
}
