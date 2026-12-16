import XCTest
import OpenSnekCore

/// Exercises USB button hydration behavior.
final class USBButtonHydrationTests: XCTestCase {
    func testDeathAdderEssentialReadsNativeButtonsAndCustomKeyboardWithoutShifting() throws {
        let id = DeviceProfileID.deathAdderEssential2021
        for target: UInt8 in [1, 0] {
            for slot: UInt8 in [1, 2, 3, 4, 5, 9, 10] {
                let header: [UInt8] = [2, 0xFF, 0, 0, 0, 10, 2, 0x8C, target, slot]
                let flag: UInt8 = slot == 5 ? 0 : 1
                let block: [UInt8] = slot == 5 ? [2, 2, 0, 0x1B, 0, 0, 0] : [1, 1, slot, 0, 0, 0, 0]
                let response = header + [flag] + block
                let decoded = try XCTUnwrap(ButtonBindingSupport.extractUSBFunctionBlock(response: response, profile: target, slot: slot, hypershift: 0, profileID: id))
                XCTAssertEqual(decoded, block)
                let draft = try XCTUnwrap(ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: Int(slot), functionBlock: decoded, profileID: id))
                XCTAssertEqual(draft.kind, slot == 5 ? .keyboardSimple : .default)
                XCTAssertEqual(ButtonBindingSupport.usbFunctionBlockForWrite(slot: Int(slot), draft: draft, profileID: id), block)
            }
        }
    }

    func testDeathAdderEssentialVerifiesFlagAsWellAsBinding() {
        let back: [UInt8] = [1, 1, 4, 0, 0, 0, 0]
        func decode(_ flag: UInt8, size: UInt8 = 10, target: UInt8 = 1, slot: UInt8 = 4) -> [UInt8]? {
            let response: [UInt8] = [2, 0xFF, 0, 0, 0, size, 2, 0x8C, target, slot, flag] + back
            return ButtonBindingSupport.extractUSBFunctionBlock(response: response, profile: 1, slot: 4, hypershift: 0, profileID: .deathAdderEssential2021, expectedStoredFlag: 1)
        }
        XCTAssertEqual(decode(1), back)
        XCTAssertNil(decode(0))
        XCTAssertNil(decode(1, target: 0))
        XCTAssertNil(decode(1, slot: 5))
        XCTAssertNil(decode(1, size: 9))
    }

    func testDefaultBlockMapsToDefaultKind() {
        let block: [UInt8] = [0x01, 0x01, 0x04, 0x00, 0x00, 0x00, 0x00]
        let draft = ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 4, functionBlock: block)
        XCTAssertEqual(draft?.kind, .default)
        XCTAssertEqual(draft?.turboEnabled, false)
    }

    func testMouseBlockMapsToMouseKind() {
        let block: [UInt8] = [0x01, 0x01, 0x02, 0x00, 0x00, 0x00, 0x00]
        let draft = ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 4, functionBlock: block)
        XCTAssertEqual(draft?.kind, .rightClick)
        XCTAssertEqual(draft?.turboEnabled, false)
    }

    func testKeyboardSimpleBlockMapsToKeyboardKind() {
        let block: [UInt8] = [0x02, 0x02, 0x00, 0x04, 0x00, 0x00, 0x00]
        let draft = ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 4, functionBlock: block)
        XCTAssertEqual(draft?.kind, .keyboardSimple)
        XCTAssertEqual(draft?.hidKey, 4)
        XCTAssertEqual(draft?.hidModifiers, 0)
        XCTAssertEqual(draft?.turboEnabled, false)
    }

    func testKeyboardShortcutBlockMapsToKeyboardKindWithModifiers() {
        let block: [UInt8] = [0x02, 0x02, 0x08, 0x2F, 0x00, 0x00, 0x00]
        let draft = ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 4, functionBlock: block)
        XCTAssertEqual(draft?.kind, .keyboardSimple)
        XCTAssertEqual(draft?.hidKey, 0x2F)
        XCTAssertEqual(draft?.hidModifiers, 0x08)
        XCTAssertEqual(draft?.turboEnabled, false)
    }

    func testModifierKeyAloneRoundTripsThroughModifierByte() {
        let block = ButtonBindingSupport.buildUSBFunctionBlock(slot: 4, kind: .keyboardSimple, hidKey: 0xE2, turboEnabled: false, turboRate: 0x8E)
        XCTAssertEqual(block, [0x02, 0x02, 0x04, 0x00, 0x00, 0x00, 0x00])

        let draft = ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 4, functionBlock: block)
        XCTAssertEqual(draft?.kind, .keyboardSimple)
        XCTAssertEqual(draft?.hidKey, 0xE2)
        XCTAssertEqual(draft?.hidModifiers, 0)
    }

    func testModifierKeyWithModifierRoundTripsThroughModifierByte() {
        let block = ButtonBindingSupport.buildUSBFunctionBlock(slot: 4, kind: .keyboardSimple, hidKey: 0xE1, hidModifiers: 0x08, turboEnabled: false, turboRate: 0x8E)
        XCTAssertEqual(block, [0x02, 0x02, 0x0A, 0x00, 0x00, 0x00, 0x00])

        let draft = ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 4, functionBlock: block)
        XCTAssertEqual(draft?.hidKey, 0xE1)
        XCTAssertEqual(draft?.hidModifiers, 0x08)
    }

    func testKeyboardTurboBlockMapsToTurboKeyboardKind() {
        let block: [UInt8] = [0x0D, 0x04, 0x00, 0x04, 0x00, 0x8E, 0x00]
        let draft = ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 4, functionBlock: block)
        XCTAssertEqual(draft?.kind, .keyboardSimple)
        XCTAssertEqual(draft?.hidKey, 4)
        XCTAssertEqual(draft?.hidModifiers, 0)
        XCTAssertEqual(draft?.turboEnabled, true)
        XCTAssertEqual(draft?.turboRate, 142)
    }

    func testKeyboardTurboBlockMapsModifiers() {
        let block: [UInt8] = [0x0D, 0x04, 0x08, 0x2F, 0x00, 0x8E, 0x00]
        let draft = ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 4, functionBlock: block)
        XCTAssertEqual(draft?.kind, .keyboardSimple)
        XCTAssertEqual(draft?.hidKey, 0x2F)
        XCTAssertEqual(draft?.hidModifiers, 0x08)
        XCTAssertEqual(draft?.turboEnabled, true)
        XCTAssertEqual(draft?.turboRate, 142)
    }

    func testMouseTurboBlockMapsToTurboMouseKind() {
        let block: [UInt8] = [0x0E, 0x03, 0x02, 0x00, 0x40, 0x00, 0x00]
        let draft = ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 4, functionBlock: block)
        XCTAssertEqual(draft?.kind, .rightClick)
        XCTAssertEqual(draft?.turboEnabled, true)
        XCTAssertEqual(draft?.turboRate, 64)
    }

    func testDisabledBlockMapsToDisabledKind() {
        let block: [UInt8] = [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]
        let draft = ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 4, functionBlock: block)
        XCTAssertEqual(draft?.kind, .clearLayer)
        XCTAssertEqual(draft?.turboEnabled, false)
    }

    func testBasiliskV335KDefaultDPIButtonBlockMapsToDefaultKind() {
        let block: [UInt8] = [0x04, 0x02, 0x0F, 0x7B, 0x00, 0x00, 0x00]
        let draft = ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 96, functionBlock: block, profileID: .basiliskV335K)
        XCTAssertEqual(draft?.kind, .default)
    }

    func testBasiliskV335KDefaultDPIButtonBlockIsPreservedForRestore() {
        let block = ButtonBindingSupport.defaultUSBFunctionBlock(for: 96, profileID: .basiliskV335K)
        XCTAssertEqual(block, [0x04, 0x02, 0x0F, 0x7B, 0x00, 0x00, 0x00])
    }

    func testBasiliskV3DefaultDPIButtonBlockMatches35KRestorePayload() {
        let block = ButtonBindingSupport.defaultUSBFunctionBlock(for: 96, profileID: .basiliskV3)
        XCTAssertEqual(block, [0x04, 0x02, 0x0F, 0x7B, 0x00, 0x00, 0x00])
    }

    func testExtractUSBFunctionBlockHandlesBasiliskV335KStandardSlotLayout() {
        let response: [UInt8] = [0x02, 0x1F, 0x00, 0x00, 0x00, 0x0A, 0x02, 0x8C, 0x01, 0x04, 0x00, 0x01, 0x01, 0x04, 0x00, 0x00, 0x00] + Array(repeating: 0x00, count: 73)

        let block = ButtonBindingSupport.extractUSBFunctionBlock(response: response, profile: 0x01, slot: 0x04, hypershift: 0x00, profileID: .basiliskV335K)
        XCTAssertEqual(block, [0x01, 0x01, 0x04, 0x00, 0x00, 0x00, 0x00])
    }

    func testExtractUSBFunctionBlockHandlesBasiliskV335KClutchSlotLayout() {
        let response: [UInt8] = [0x02, 0x1F, 0x00, 0x00, 0x00, 0x0A, 0x02, 0x8C, 0x01, 0x60, 0x00, 0x04, 0x02, 0x0F, 0x7B, 0x00, 0x00] + Array(repeating: 0x00, count: 73)

        let block = ButtonBindingSupport.extractUSBFunctionBlock(response: response, profile: 0x01, slot: 0x60, hypershift: 0x00, profileID: .basiliskV335K)
        XCTAssertEqual(block, [0x04, 0x02, 0x0F, 0x7B, 0x00, 0x00, 0x00])
    }

    func testExtractUSBFunctionBlockHandlesBasiliskV3ExtendedSlotLayout() {
        let response: [UInt8] = [0x02, 0x1F, 0x00, 0x00, 0x00, 0x0A, 0x02, 0x8C, 0x01, 0x60, 0x00, 0x04, 0x02, 0x0F, 0x7B, 0x00, 0x00] + Array(repeating: 0x00, count: 73)

        let block = ButtonBindingSupport.extractUSBFunctionBlock(response: response, profile: 0x01, slot: 0x60, hypershift: 0x00, profileID: .basiliskV3)
        XCTAssertEqual(block, [0x04, 0x02, 0x0F, 0x7B, 0x00, 0x00, 0x00])
    }

    func testExtractUSBFunctionBlockHandlesBasiliskV3ProExtendedSlotLayout() {
        let response: [UInt8] = [0x02, 0x1F, 0x00, 0x00, 0x00, 0x0A, 0x02, 0x8C, 0x01, 0x34, 0x01, 0x0E, 0x03, 0x68, 0x00, 0x14, 0x00] + Array(repeating: 0x00, count: 73)

        let block = ButtonBindingSupport.extractUSBFunctionBlock(response: response, profile: 0x01, slot: 0x34, hypershift: 0x00, profileID: .basiliskV3Pro)
        XCTAssertEqual(block, [0x0E, 0x03, 0x68, 0x00, 0x14, 0x00, 0x00])
    }

    func testWheelTiltDefaultsUseDefaultDraftRepresentation() {
        let leftDraft = ButtonBindingSupport.defaultButtonBinding(for: 52, profileID: .basiliskV3Pro)
        let rightDraft = ButtonBindingSupport.defaultButtonBinding(for: 53, profileID: .basiliskV3Pro)

        XCTAssertEqual(leftDraft.kind, .default)
        XCTAssertEqual(rightDraft.kind, .default)
    }

    func testWheelTiltSemanticDefaultsPreserveHorizontalScrollActions() {
        let leftDraft = ButtonBindingSupport.semanticDefaultButtonBinding(for: 52, profileID: .basiliskV335K)
        let rightDraft = ButtonBindingSupport.semanticDefaultButtonBinding(for: 53, profileID: .basiliskV3Pro)

        XCTAssertEqual(leftDraft?.kind, .scrollLeft)
        XCTAssertEqual(rightDraft?.kind, .scrollRight)
    }

    func testBasiliskV335KWheelTiltLeftDefaultBlockMapsToDefaultKind() {
        let block: [UInt8] = [0x0E, 0x03, 0x68, 0x00, 0x14, 0x00, 0x00]
        let draft = ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 52, functionBlock: block, profileID: .basiliskV335K)
        XCTAssertEqual(draft?.kind, .default)
    }

    func testBasiliskV3ProWheelTiltRightDefaultBlockMapsToDefaultKind() {
        let block: [UInt8] = [0x0E, 0x03, 0x69, 0x00, 0x14, 0x00, 0x00]
        let draft = ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 53, functionBlock: block, profileID: .basiliskV3Pro)
        XCTAssertEqual(draft?.kind, .default)
    }

    func testWheelTiltDefaultBlocksRestoreHorizontalScroll() {
        XCTAssertEqual(ButtonBindingSupport.defaultUSBFunctionBlock(for: 52, profileID: .basiliskV3Pro), [0x0E, 0x03, 0x68, 0x00, 0x14, 0x00, 0x00])
        XCTAssertEqual(ButtonBindingSupport.defaultUSBFunctionBlock(for: 53, profileID: .basiliskV335K), [0x0E, 0x03, 0x69, 0x00, 0x14, 0x00, 0x00])
    }

    func testBuildUSBFunctionBlockSupportsHorizontalScrollBindings() {
        let leftBlock = ButtonBindingSupport.buildUSBFunctionBlock(slot: 52, kind: .scrollLeft, hidKey: 4, turboEnabled: false, turboRate: 0x8E, profileID: .basiliskV3Pro)
        let rightBlock = ButtonBindingSupport.buildUSBFunctionBlock(slot: 53, kind: .scrollRight, hidKey: 4, turboEnabled: false, turboRate: 0x8E, profileID: .basiliskV3Pro)
        XCTAssertEqual(leftBlock, [0x0E, 0x03, 0x68, 0x00, 0x14, 0x00, 0x00])
        XCTAssertEqual(rightBlock, [0x0E, 0x03, 0x69, 0x00, 0x14, 0x00, 0x00])
    }

    func testNagaProWheelTiltBlocksDecodeAsHorizontalScroll() {
        let leftBlock: [UInt8] = [0x0E, 0x03, 0x09, 0x00, 0x50, 0x00, 0x00]
        let rightBlock: [UInt8] = [0x0E, 0x03, 0x0A, 0x00, 0x50, 0x00, 0x00]
        XCTAssertEqual(ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 52, functionBlock: leftBlock, profileID: .nagaPro)?.kind, .scrollLeft)
        XCTAssertEqual(ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 53, functionBlock: rightBlock, profileID: .nagaPro)?.kind, .scrollRight)
    }

    func testSameButtonIDsDecodeAsVerticalScrollForNonNagaProProfiles() {
        let block: [UInt8] = [0x0E, 0x03, 0x09, 0x00, 0x50, 0x00, 0x00]
        XCTAssertEqual(ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 52, functionBlock: block, profileID: .basiliskV3Pro)?.kind, .scrollUp)
    }

    func testNagaProWheelTiltDefaultBlocksUseVerticalScrollButtonIDs() {
        XCTAssertEqual(ButtonBindingSupport.defaultUSBFunctionBlock(for: 52, profileID: .nagaPro), [0x0E, 0x03, 0x09, 0x00, 0x8E, 0x00, 0x00])
        XCTAssertEqual(ButtonBindingSupport.defaultUSBFunctionBlock(for: 53, profileID: .nagaPro), [0x0E, 0x03, 0x0A, 0x00, 0x8E, 0x00, 0x00])
    }

    func testBuildUSBFunctionBlockSupportsNagaProHorizontalScrollBindings() {
        let leftBlock = ButtonBindingSupport.buildUSBFunctionBlock(slot: 52, kind: .scrollLeft, hidKey: 4, turboEnabled: false, turboRate: 0x8E, profileID: .nagaPro)
        let rightBlock = ButtonBindingSupport.buildUSBFunctionBlock(slot: 53, kind: .scrollRight, hidKey: 4, turboEnabled: false, turboRate: 0x8E, profileID: .nagaPro)
        XCTAssertEqual(leftBlock, [0x0E, 0x03, 0x09, 0x00, 0x8E, 0x00, 0x00])
        XCTAssertEqual(rightBlock, [0x0E, 0x03, 0x0A, 0x00, 0x8E, 0x00, 0x00])
    }

    func testNagaProSideButtonDefaultDecodesAsKeyboardSimple() {
        let block: [UInt8] = [0x02, 0x02, 0x00, 0x1E, 0x00, 0x00, 0x00]
        let draft = ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 64, functionBlock: block, profileID: .nagaPro)
        XCTAssertEqual(draft?.kind, .keyboardSimple)
        XCTAssertEqual(draft?.hidKey, 0x1E)
        XCTAssertEqual(draft?.hidModifiers, 0)
    }

    func testNagaProNativePanelDefaultsMatchCapturedFirmwareBlocks() {
        XCTAssertEqual(ButtonBindingSupport.defaultUSBFunctionBlock(for: 64, profileID: .nagaPro), [0x02, 0x01, 0x00, 0x1E, 0x00, 0x00, 0x00])
        XCTAssertEqual(ButtonBindingSupport.defaultUSBFunctionBlock(for: 73, profileID: .nagaPro), [0x02, 0x01, 0x00, 0x27, 0x00, 0x00, 0x00])
        XCTAssertEqual(ButtonBindingSupport.defaultUSBFunctionBlock(for: 74, profileID: .nagaPro), [0x02, 0x01, 0x00, 0x2D, 0x00, 0x00, 0x00])
        XCTAssertEqual(ButtonBindingSupport.defaultUSBFunctionBlock(for: 75, profileID: .nagaPro), [0x02, 0x01, 0x00, 0x2E, 0x00, 0x00, 0x00])
        XCTAssertEqual(ButtonBindingSupport.defaultUSBFunctionBlock(for: 80, profileID: .nagaPro), [0x02, 0x01, 0x00, 0x1E, 0x00, 0x00, 0x00])
        XCTAssertEqual(ButtonBindingSupport.defaultUSBFunctionBlock(for: 82, profileID: .nagaPro), [0x02, 0x01, 0x00, 0x20, 0x00, 0x00, 0x00])
        XCTAssertEqual(ButtonBindingSupport.defaultUSBFunctionBlock(for: 83, profileID: .nagaPro), [0x02, 0x01, 0x00, 0x21, 0x00, 0x00, 0x00])
        XCTAssertEqual(ButtonBindingSupport.defaultUSBFunctionBlock(for: 84, profileID: .nagaPro), [0x02, 0x01, 0x00, 0x22, 0x00, 0x00, 0x00])
        XCTAssertEqual(ButtonBindingSupport.defaultUSBFunctionBlock(for: 85, profileID: .nagaPro), [0x02, 0x01, 0x00, 0x23, 0x00, 0x00, 0x00])
        XCTAssertNil(ButtonBindingSupport.defaultUSBFunctionBlock(for: 64, profileID: .basiliskV3Pro))
    }

    func testNagaProNativePanelDefaultBlocksNormalizeToDefault() {
        let nativeDefault: [UInt8] = [0x02, 0x01, 0x00, 0x1E, 0x00, 0x00, 0x00]
        XCTAssertEqual(ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 64, functionBlock: nativeDefault, profileID: .nagaPro)?.kind, .default)
    }

    func testNativeLengthOneKeyboardBlockDecodesKeyFromByteThree() {
        let draft = ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 64, functionBlock: [0x02, 0x01, 0x08, 0x2F, 0x00, 0x00, 0x00], profileID: .nagaPro)
        XCTAssertEqual(draft?.kind, .keyboardSimple)
        XCTAssertEqual(draft?.hidKey, 0x2F)
        XCTAssertEqual(draft?.hidModifiers, 0x08)
    }

    func testNagaProIsNotPartOfBasiliskV3FamilyDPIClutchSupport() {
        XCTAssertNil(ButtonBindingSupport.semanticDefaultButtonBinding(for: 15, profileID: .nagaPro))
        XCTAssertFalse(ButtonBindingSupport.availableButtonBindingKinds(profileID: .nagaPro).contains(.dpiClutch))
    }

    func testNagaProFullProfileResetHasCompleteNativeDefaults() {
        XCTAssertNotNil(ButtonBindingSupport.completeDefaultUSBFunctionBlocks(for: DeviceProfiles.nagaProUSBWritableSlots, profileID: .nagaPro))
        // The DPI buttons are mappable on the device and their factory blocks came from the
        // unassigned banks, so they are editable with a working Default restore.
        XCTAssertEqual(ButtonBindingSupport.defaultUSBFunctionBlock(for: 11, profileID: .nagaPro), [0x06, 0x01, 0x01, 0x00, 0x00, 0x00, 0x00])
        XCTAssertEqual(ButtonBindingSupport.defaultUSBFunctionBlock(for: 12, profileID: .nagaPro), [0x06, 0x01, 0x02, 0x00, 0x00, 0x00, 0x00])
        XCTAssertNotNil(ButtonBindingSupport.completeDefaultUSBFunctionBlocks(for: [1, 2, 3, 4, 5, 9, 10, 52, 53], profileID: .nagaPro))
        XCTAssertNotNil(ButtonBindingSupport.completeDefaultUSBFunctionBlocks(for: [80, 81, 82, 83, 84, 85], profileID: .nagaPro))
    }

    func testNagaV2ProNativeKeyboardDefaultsCoverBothPanels() {
        XCTAssertEqual(ButtonBindingSupport.defaultUSBFunctionBlock(for: 64, profileID: .nagaV2Pro), [0x02, 0x01, 0x00, 0x1E, 0x00, 0x00, 0x00])
        XCTAssertEqual(ButtonBindingSupport.defaultUSBFunctionBlock(for: 74, profileID: .nagaV2Pro), [0x02, 0x01, 0x00, 0x2D, 0x00, 0x00, 0x00])
        XCTAssertEqual(ButtonBindingSupport.defaultUSBFunctionBlock(for: 75, profileID: .nagaV2Pro), [0x02, 0x01, 0x00, 0x2E, 0x00, 0x00, 0x00])
        XCTAssertEqual(ButtonBindingSupport.defaultUSBFunctionBlock(for: 80, profileID: .nagaV2Pro), [0x02, 0x01, 0x00, 0x1E, 0x00, 0x00, 0x00])
        XCTAssertEqual(ButtonBindingSupport.defaultUSBFunctionBlock(for: 83, profileID: .nagaV2Pro), [0x02, 0x01, 0x00, 0x21, 0x00, 0x00, 0x00])
        XCTAssertEqual(ButtonBindingSupport.defaultUSBFunctionBlock(for: 85, profileID: .nagaV2Pro), [0x02, 0x01, 0x00, 0x23, 0x00, 0x00, 0x00])
    }

    func testNagaV2ProNativeKeyboardBlocksDecodeWithLengthOneEncoding() {
        // The firmware-native block matches the profile default, so it hydrates as "Default".
        XCTAssertEqual(ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 85, functionBlock: [0x02, 0x01, 0x00, 0x23, 0x00, 0x00, 0x00], profileID: .nagaV2Pro)?.kind, .default)
        // Any other length-0x01 keyboard block still has to decode its HID key from byte 3.
        let draft = ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 85, functionBlock: [0x02, 0x01, 0x00, 0x2C, 0x00, 0x00, 0x00], profileID: .nagaV2Pro)
        XCTAssertEqual(draft?.kind, .keyboardSimple)
        XCTAssertEqual(draft?.hidKey, 0x2C)
        XCTAssertEqual(draft?.hidModifiers, 0)
    }

    func testNagaV2ProWheelTiltDefaultsKeepBasiliskFamilyButtonIDs() {
        XCTAssertEqual(ButtonBindingSupport.defaultUSBFunctionBlock(for: 52, profileID: .nagaV2Pro), [0x0E, 0x01, 0x68, 0x00, 0x14, 0x00, 0x00])
        XCTAssertEqual(ButtonBindingSupport.defaultUSBFunctionBlock(for: 53, profileID: .nagaV2Pro), [0x0E, 0x01, 0x69, 0x00, 0x14, 0x00, 0x00])
        XCTAssertEqual(ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 52, functionBlock: [0x0E, 0x01, 0x68, 0x00, 0x14, 0x00, 0x00], profileID: .nagaV2Pro)?.kind, .default)
        let remapped = ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 52, functionBlock: [0x0E, 0x03, 0x68, 0x00, 0x8E, 0x00, 0x00], profileID: .nagaV2Pro)
        XCTAssertEqual(remapped?.kind, .scrollLeft)
        XCTAssertEqual(remapped?.turboEnabled, true)
    }

    func testNagaV2ProWheelTiltRemapsUseTurboHorizontalScrollBlocks() {
        XCTAssertEqual(ButtonBindingSupport.buildUSBFunctionBlock(slot: 52, kind: .scrollLeft, hidKey: 4, turboEnabled: false, turboRate: 0x8E, profileID: .nagaV2Pro), [0x0E, 0x03, 0x68, 0x00, 0x14, 0x00, 0x00])
        XCTAssertEqual(ButtonBindingSupport.buildUSBFunctionBlock(slot: 53, kind: .scrollRight, hidKey: 4, turboEnabled: false, turboRate: 0x8E, profileID: .nagaV2Pro), [0x0E, 0x03, 0x69, 0x00, 0x14, 0x00, 0x00])
    }

    func testNagaV2ProFullProfileResetCoversEveryWritableSlot() {
        XCTAssertNotNil(ButtonBindingSupport.completeDefaultUSBFunctionBlocks(for: DeviceProfiles.nagaV2ProUSBWritableSlots, profileID: .nagaV2Pro))
        XCTAssertEqual(ButtonBindingSupport.defaultUSBFunctionBlock(for: 14, profileID: .nagaV2Pro), [0x07, 0x01, 0x04, 0x00, 0x00, 0x00, 0x00])
        XCTAssertNil(ButtonBindingSupport.defaultUSBFunctionBlock(for: 109, profileID: .nagaV2Pro))
        XCTAssertEqual(ButtonBindingSupport.defaultUSBFunctionBlock(for: 96, profileID: .nagaV2Pro), [0x06, 0x01, 0x06, 0x00, 0x00, 0x00, 0x00])
    }

    func testNagaV2ProBottomButtonDefaultRestoresProfileCycleBlock() {
        XCTAssertTrue(ButtonBindingSupport.supportsDefaultRestore(for: 14, profileID: .nagaV2Pro))
        XCTAssertEqual(ButtonBindingSupport.usbFunctionBlockForWrite(slot: 14, draft: ButtonBindingDraft(kind: .default, hidKey: 4, turboEnabled: false, turboRate: ButtonBindingSupport.defaultTurboRate), profileID: .nagaV2Pro), [0x07, 0x01, 0x04, 0x00, 0x00, 0x00, 0x00])
        XCTAssertEqual(ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 14, functionBlock: [0x07, 0x01, 0x04, 0x00, 0x00, 0x00, 0x00], profileID: .nagaV2Pro)?.kind, .default)
        // Synapse remaps the button to DPI-stage cycling as the class-0x06 form.
        XCTAssertEqual(ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 14, functionBlock: [0x06, 0x01, 0x06, 0x00, 0x00, 0x00, 0x00], profileID: .nagaV2Pro)?.kind, .dpiCycle)
    }

    func testNagaProProfileButtonSharesTheFamilyProfileCycleBlock() {
        // The Naga Pro's unassigned banks hold the same `07 01 04` profile-cycle block, and the slot
        // round-trips writes on the receiver, so it ships editable with the family Default.
        XCTAssertEqual(ButtonBindingSupport.defaultUSBFunctionBlock(for: 14, profileID: .nagaPro), [0x07, 0x01, 0x04, 0x00, 0x00, 0x00, 0x00])
        XCTAssertTrue(ButtonBindingSupport.supportsDefaultRestore(for: 14, profileID: .nagaPro))
        XCTAssertEqual(ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 14, functionBlock: [0x07, 0x01, 0x04, 0x00, 0x00, 0x00, 0x00], profileID: .nagaPro)?.kind, .default)
        XCTAssertNotNil(ButtonBindingSupport.completeDefaultUSBFunctionBlocks(for: DeviceProfiles.nagaProUSBWritableSlots, profileID: .nagaPro))
    }

    func testNagaV2ProIsNotPartOfBasiliskV3FamilyDPIClutchSupport() {
        XCTAssertNil(ButtonBindingSupport.semanticDefaultButtonBinding(for: 15, profileID: .nagaV2Pro))
        XCTAssertFalse(ButtonBindingSupport.availableButtonBindingKinds(profileID: .nagaV2Pro).contains(.dpiClutch))
    }

    func testBuildUSBFunctionBlockSupportsKeyboardShortcutModifiers() {
        let block = ButtonBindingSupport.buildUSBFunctionBlock(slot: 4, kind: .keyboardSimple, hidKey: 0x2F, hidModifiers: 0x08, turboEnabled: false, turboRate: 0x8E)

        XCTAssertEqual(block, [0x02, 0x02, 0x08, 0x2F, 0x00, 0x00, 0x00])
    }

    func testBuildUSBFunctionBlockSupportsTurboHorizontalScrollBindingsOnV3Pro() {
        let block = ButtonBindingSupport.buildUSBFunctionBlock(slot: 52, kind: .scrollLeft, hidKey: 4, turboEnabled: true, turboRate: 0x40, profileID: .basiliskV3Pro)
        XCTAssertEqual(block, [0x0E, 0x03, 0x68, 0x00, 0x40, 0x00, 0x00])
    }

    func testBasiliskV3ProClutchDefaultBlockMapsToDefaultKind() {
        let block: [UInt8] = [0x06, 0x05, 0x05, 0x01, 0x90, 0x01, 0x90]
        let draft = ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 15, functionBlock: block, profileID: .basiliskV3Pro)
        XCTAssertEqual(draft?.kind, .default)
    }

    func testBasiliskV335KClutchDefaultBlockMapsToDefaultKind() {
        let block: [UInt8] = [0x06, 0x01, 0x05, 0x01, 0x90, 0x01, 0x90]
        let draft = ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 15, functionBlock: block, profileID: .basiliskV335K)
        XCTAssertEqual(draft?.kind, .default)
    }

    func testBasiliskV3ClutchDefaultBlockMapsToDefaultKind() {
        let block: [UInt8] = [0x06, 0x01, 0x05, 0x01, 0x90, 0x01, 0x90]
        let draft = ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 15, functionBlock: block, profileID: .basiliskV3)
        XCTAssertEqual(draft?.kind, .default)
    }

    func testBasiliskV3ProClutchBlockMapsToDPIClutchOnOtherSlots() {
        let block: [UInt8] = [0x06, 0x05, 0x05, 0x01, 0x90, 0x01, 0x90]
        let draft = ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 4, functionBlock: block, profileID: .basiliskV3Pro)
        XCTAssertEqual(draft?.kind, .dpiClutch)
    }

    func testBasiliskV3ClutchBlockMapsToDPIClutchOnOtherSlots() {
        let block: [UInt8] = [0x06, 0x05, 0x05, 0x01, 0x90, 0x01, 0x90]
        let draft = ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 4, functionBlock: block, profileID: .basiliskV3)
        XCTAssertEqual(draft?.kind, .dpiClutch)
    }

    func testBasiliskV335KClutchBlockMapsToDPIClutchOnOtherSlots() {
        let block: [UInt8] = [0x06, 0x05, 0x05, 0x01, 0x90, 0x01, 0x90]
        let draft = ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 4, functionBlock: block, profileID: .basiliskV335K)
        XCTAssertEqual(draft?.kind, .dpiClutch)
    }

    func testBasiliskV3ProClutchBlockPreservesConfiguredDPI() {
        let block: [UInt8] = [0x06, 0x05, 0x05, 0x03, 0x20, 0x03, 0x20]
        let draft = ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 4, functionBlock: block, profileID: .basiliskV3Pro)
        XCTAssertEqual(draft?.kind, .dpiClutch)
        XCTAssertEqual(draft?.clutchDPI, 800)
    }

    func testBuildUSBFunctionBlockSupportsV3ProDPIClutchBinding() {
        let block = ButtonBindingSupport.buildUSBFunctionBlock(slot: 4, kind: .dpiClutch, hidKey: 4, turboEnabled: false, turboRate: 0x8E, clutchDPI: 400, profileID: .basiliskV3Pro)
        XCTAssertEqual(block, [0x06, 0x05, 0x05, 0x01, 0x90, 0x01, 0x90])
    }

    func testBuildUSBFunctionBlockSupportsCustomV3ProDPIClutchValue() {
        let block = ButtonBindingSupport.buildUSBFunctionBlock(slot: 4, kind: .dpiClutch, hidKey: 4, turboEnabled: false, turboRate: 0x8E, clutchDPI: 800, profileID: .basiliskV3Pro)
        XCTAssertEqual(block, [0x06, 0x05, 0x05, 0x03, 0x20, 0x03, 0x20])
    }

    func testBuildUSBFunctionBlockSupports35KDPIClutchValue() {
        let block = ButtonBindingSupport.buildUSBFunctionBlock(slot: 4, kind: .dpiClutch, hidKey: 4, turboEnabled: false, turboRate: 0x8E, clutchDPI: 800, profileID: .basiliskV335K)
        XCTAssertEqual(block, [0x06, 0x05, 0x05, 0x03, 0x20, 0x03, 0x20])
    }

    func testBasiliskV335KDefaultClutchFunctionBlockIsPreserved() {
        let block = ButtonBindingSupport.defaultUSBFunctionBlock(for: 15, profileID: .basiliskV335K)
        XCTAssertEqual(block, [0x06, 0x01, 0x05, 0x01, 0x90, 0x01, 0x90])
    }

    func testBasiliskV3ProDefaultDPIButtonBlockUsesDPICycleAction() {
        let block = ButtonBindingSupport.defaultUSBFunctionBlock(for: 96, profileID: .basiliskV3Pro)
        XCTAssertEqual(block, [0x06, 0x01, 0x06, 0x00, 0x00, 0x00, 0x00])
    }

    func testUSBWriteFunctionBlockResolves35KSemanticDPIButtonDefault() {
        let draft = ButtonBindingSupport.defaultButtonBinding(for: 96, profileID: .basiliskV335K)
        let block = ButtonBindingSupport.usbFunctionBlockForWrite(slot: 96, draft: draft, profileID: .basiliskV335K)
        XCTAssertEqual(block, [0x06, 0x01, 0x06, 0x00, 0x00, 0x00, 0x00])
    }

    func testExtractUSBFunctionBlockRejectsMismatchedEchoedSlot() {
        let response: [UInt8] = [0x02, 0x1F, 0x00, 0x00, 0x00, 0x0A, 0x02, 0x8C, 0x01, 0x35, 0x00, 0x01, 0x01, 0x02, 0x00, 0x00, 0x00] + Array(repeating: 0x00, count: 73)

        let block = ButtonBindingSupport.extractUSBFunctionBlock(response: response, profile: 0x01, slot: 0x60, hypershift: 0x00, profileID: .basiliskV335K)
        XCTAssertNil(block)
    }

    func testExtractUSBFunctionBlockPreservesFlaglessKeyboardShortcut() {
        let expected: [UInt8] = [0x02, 0x02, 0x08, 0x2F, 0x00, 0x00, 0x00]
        let response: [UInt8] = [0x02, 0x1F, 0x00, 0x00, 0x00, 0x09, 0x02, 0x8C, 0x01, 0x04] + expected + Array(repeating: 0x00, count: 73)

        let block = ButtonBindingSupport.extractUSBFunctionBlock(response: response, profile: 0x01, slot: 0x04, hypershift: 0x00, profileID: .basiliskV3XHyperspeed)
        XCTAssertEqual(block, expected)
        let draft = block.flatMap { ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 0x04, functionBlock: $0, profileID: .basiliskV3XHyperspeed) }
        XCTAssertEqual(draft?.kind, .keyboardSimple)
        XCTAssertEqual(draft?.hidKey, 0x2F)
        XCTAssertEqual(draft?.hidModifiers, 0x08)
    }

    func testStoredLayerFlagPreservesUnrecognizedBackButtonAction() throws {
        let hypershiftBlock: [UInt8] = [0x0C, 0x01, 0x39, 0, 0, 0, 0]
        let response: [UInt8] = [0x02, 0x1F, 0, 0, 0, 0x0A, 0x02, 0x8C, 0x01, 0x04, 0x01] + hypershiftBlock + Array(repeating: 0, count: 72)

        for profileID: DeviceProfileID in [.basiliskV3XHyperspeed, .nagaPro] {
            let block = try XCTUnwrap(ButtonBindingSupport.extractUSBFunctionBlock(response: response, profile: 1, slot: 4, hypershift: 0, profileID: profileID))
            XCTAssertEqual(block, hypershiftBlock)
            XCTAssertNil(ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 4, functionBlock: block, profileID: profileID))
        }
    }

    func testExtractUSBFunctionBlockUsesCanonicalWindowWhenStoredLayerFlagDiffers() {
        // Captured from a Synapse-configured Naga Pro: response[10] is the stored layer flag (1),
        // not the requested hypershift echo, and the block stays at response[11..<18].
        let response: [UInt8] = [0x02, 0x1F, 0x00, 0x00, 0x00, 0x0A, 0x02, 0x8C, 0x01, 0x02, 0x01, 0x01, 0x01, 0x02, 0x05, 0x00, 0x00, 0x02] + Array(repeating: 0x00, count: 72)

        let block = ButtonBindingSupport.extractUSBFunctionBlock(response: response, profile: 0x01, slot: 0x02, hypershift: 0x00, profileID: .nagaPro)
        XCTAssertEqual(block, [0x01, 0x01, 0x02, 0x05, 0x00, 0x00, 0x02])
        XCTAssertEqual(block.flatMap { ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 0x02, functionBlock: $0, profileID: .nagaPro) }?.kind, .rightClick)
    }

    func testExtractUSBFunctionBlockDecodesNagaSynapseScrollWindow() {
        let response: [UInt8] = [0x02, 0x1F, 0x00, 0x00, 0x00, 0x0A, 0x02, 0x8C, 0x01, 0x09, 0x01, 0x01, 0x01, 0x09, 0xE4, 0x00, 0x00, 0x02] + Array(repeating: 0x00, count: 72)

        let block = ButtonBindingSupport.extractUSBFunctionBlock(response: response, profile: 0x01, slot: 0x09, hypershift: 0x00, profileID: .nagaPro)
        XCTAssertEqual(block, [0x01, 0x01, 0x09, 0xE4, 0x00, 0x00, 0x02])
        XCTAssertEqual(block.flatMap { ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 0x09, functionBlock: $0, profileID: .nagaPro) }?.kind, .scrollUp)
    }

    func testDPICycleBlockMapsToDPICycleKind() {
        let block: [UInt8] = [0x06, 0x01, 0x06, 0x00, 0x00, 0x00, 0x00]
        let draft = ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 4, functionBlock: block)
        XCTAssertEqual(draft?.kind, .dpiCycle)
    }

    func testSemanticDefaultBindingResolves35KDPIButtonToDPICycle() {
        let draft = ButtonBindingSupport.semanticDefaultButtonBinding(for: 96, profileID: .basiliskV335K)
        XCTAssertEqual(draft?.kind, .dpiCycle)
    }

    func test35KGenericDPICycleBlockOnTopButtonStillMapsToDefaultKind() {
        let draft = ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 96, functionBlock: [0x06, 0x01, 0x06, 0x00, 0x00, 0x00, 0x00], profileID: .basiliskV335K)
        XCTAssertEqual(draft?.kind, .default)
    }

    func testSemanticDefaultBindingResolvesV3ProClutchToDPIClutch() {
        let draft = ButtonBindingSupport.semanticDefaultButtonBinding(for: 15, profileID: .basiliskV3Pro)
        XCTAssertEqual(draft?.kind, .dpiClutch)
        XCTAssertEqual(draft?.clutchDPI, ButtonBindingSupport.defaultDPIClutchDPI(for: .basiliskV3Pro))
    }

    // Captured on the 0x00B9 receiver (captures/usb/2026-11-30-basilisk-v3x-slot57/).
    func testBasiliskV3XHypershiftSlotRestoresAndDecodes() {
        let hypershift: [UInt8] = [0x0C, 0x01, 0x39, 0x00, 0x00, 0x00, 0x00]
        XCTAssertEqual(ButtonBindingSupport.defaultUSBFunctionBlock(for: 57, profileID: .basiliskV3XHyperspeed), hypershift)
        XCTAssertTrue(ButtonBindingSupport.supportsDefaultRestore(for: 57, profileID: .basiliskV3XHyperspeed))
        XCTAssertEqual(ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 57, functionBlock: hypershift, profileID: .basiliskV3XHyperspeed)?.kind, .default)

        let synapseKeyC: [UInt8] = [0x02, 0x02, 0x00, 0x06, 0x00, 0x00, 0x00]
        let draft = ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: 57, functionBlock: synapseKeyC, profileID: .basiliskV3XHyperspeed)
        XCTAssertEqual(draft?.kind, .keyboardSimple)
        XCTAssertEqual(draft?.hidKey, 0x06)
        if let draft { XCTAssertEqual(ButtonBindingSupport.usbFunctionBlockForWrite(slot: 57, draft: draft, profileID: .basiliskV3XHyperspeed), synapseKeyC) }

        let writableSlots = DeviceProfiles.basiliskV3XUSB.buttonLayout.writableSlots
        XCTAssertNotNil(ButtonBindingSupport.completeDefaultUSBFunctionBlocks(for: writableSlots, profileID: .basiliskV3XHyperspeed))
    }

    // Raw 0x02:0x8C replies from a Synapse-configured 0x00B9 (captures/usb/2026-11-30-basilisk-v3x-slot57/).
    // Body buttons store layer flag 1 at byte 10; slot 57 stores flag 0. Both must decode from byte 11.
    func testBasiliskV3XSynapseLayerFlagDoesNotShiftButtonReads() {
        func response(_ slot: UInt8, _ tail: [UInt8]) -> [UInt8] { [0x02, 0x1F, 0x00, 0x00, 0x00, 0x0A, 0x02, 0x8C, 0x01, slot] + tail + [UInt8](repeating: 0, count: 80 - tail.count) }
        let tails: [UInt8: [UInt8]] = [0x01: [0x01, 0x01, 0x01, 0x01, 0, 0, 0, 0], 0x04: [0x01, 0x01, 0x01, 0x04, 0, 0, 0, 0], 0x0A: [0x01, 0x01, 0x01, 0x0A, 0, 0, 0, 0], 0x60: [0x01, 0x06, 0x01, 0x06, 0, 0, 0, 0], 0x39: [0x00, 0x02, 0x02, 0x00, 0x06, 0, 0, 0]]
        for (slot, tail) in tails {
            let block = ButtonBindingSupport.extractUSBFunctionBlock(response: response(slot, tail), profile: 0x01, slot: slot, hypershift: 0x00, profileID: .basiliskV3XHyperspeed)
            XCTAssertEqual(block, Array(tail[1..<8]), "slot \(slot)")
            let draft = block.flatMap { ButtonBindingSupport.buttonBindingDraftFromUSBFunctionBlock(slot: Int(slot), functionBlock: $0, profileID: .basiliskV3XHyperspeed) }
            XCTAssertEqual(draft?.kind, slot == 0x39 ? .keyboardSimple : .default, "slot \(slot)")
        }
    }
}
