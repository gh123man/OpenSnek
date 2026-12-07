import XCTest
import OpenSnekCore
@testable import OpenSnek

/// Covers the Naga V2 HyperSpeed Bluetooth identity (068E:00B5) and its AA-cell battery reading.
final class NagaV2HyperspeedBluetoothTests: XCTestCase {
    private var device: MouseDevice { MouseDevice(id: "naga-v2-hs-bt-test", vendor_id: 0x068E, product_id: 0x00B5, product_name: "Naga V2 HS", transport: .bluetooth, path_b64: "", serial: nil, firmware: nil, profile_id: .nagaV2Hyperspeed) }

    func testResolvesBluetoothProfileWithReceiverButtonLayout() throws {
        let profile = try XCTUnwrap(DeviceProfiles.resolve(vendorID: 0x068E, productID: 0x00B5, transport: .bluetooth))
        XCTAssertEqual(profile.id, .nagaV2Hyperspeed)
        XCTAssertEqual(profile.buttonLayout.writableSlots, DeviceProfiles.nagaV2HyperspeedUSB.buttonLayout.writableSlots)
        XCTAssertTrue(profile.supportedLightingEffects.isEmpty)
        XCTAssertFalse(profile.supportsLightingBrightnessControls)
        XCTAssertNil(DeviceProfiles.resolve(vendorID: 0x068E, productID: 0x00B5, transport: .usb))
    }

    // Captured: 05 81 00 01 -> ff and 05 80 00 01 -> 01 on a full AA cell.
    func testAABatteryIsByteScaledAndNeverCharging() {
        let state = BridgeClient.resolveBluetoothBatteryState(device: device, vendorRaw: 0xFF, vendorStatus: 0x01, usbFallback: nil)
        XCTAssertEqual(state.percent, 100)
        XCTAssertEqual(state.charging, false)
        XCTAssertEqual(BridgeClient.resolveBluetoothBatteryState(device: device, vendorRaw: 0x80, vendorStatus: 0x01, usbFallback: nil).percent, 50)
    }
}
