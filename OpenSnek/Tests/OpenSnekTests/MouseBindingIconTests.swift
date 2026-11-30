import OpenSnekCore
import XCTest
@testable import OpenSnek

/// Checks actual packaged images for the slots and actions offered by the binding editor.
final class MouseBindingIconTests: XCTestCase {
    @MainActor func testEveryCatalogSlotAndMouseActionLoadsATemplate() throws {
        for profile in DeviceProfiles.all {
            for entry in profile.buttonLayout.documentedSlots {
                let name = MouseBindingIcon.position(for: entry.slot, profile: profile.id)
                let image = try XCTUnwrap(MouseBindingIcon.image(named: name), "\(profile.productName), slot \(entry.slot)")
                XCTAssertTrue(image.isTemplate)
                XCTAssertTrue(image.isValid)
            }
        }
        for kind in ButtonBindingKind.allCases {
            let image = MouseBindingIcon.image(named: MouseBindingIcon.action(for: kind))
            switch kind {
            case .keyboardSimple, .default, .clearLayer: XCTAssertNil(image)
            default: XCTAssertNotNil(image, kind.label)
            }
        }
    }

    func testReusedSlotNumbersIdentifyDifferentButtons() {
        XCTAssertEqual(MouseBindingIcon.position(for: 57, profile: .nagaV3Pro), "pinky")
        XCTAssertEqual(MouseBindingIcon.position(for: 57, profile: .basiliskV4Hyperspeed), "thumb-paddle")
        XCTAssertEqual(MouseBindingIcon.position(for: 57, profile: .basiliskV3XHyperspeed), "thumb-trigger")
        XCTAssertEqual(MouseBindingIcon.position(for: 128, profile: .basiliskMobile), "side-trailing")
        XCTAssertEqual(MouseBindingIcon.position(for: 128, profile: .basiliskV4Hyperspeed), "side-leading")
        XCTAssertEqual(MouseBindingIcon.position(for: 128, profile: .nagaV3Pro), "center-rear")
        XCTAssertEqual(MouseBindingIcon.position(for: 75, profile: .nagaPro), "plate-12-key-12")
        XCTAssertEqual(MouseBindingIcon.position(for: 80, profile: .nagaV2Pro), "plate-6-key-1")
        XCTAssertNil(MouseBindingIcon.position(for: 128, profile: nil))
    }
}
