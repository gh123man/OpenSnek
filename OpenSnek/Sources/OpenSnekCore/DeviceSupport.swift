import Foundation

/// Stores button slot descriptor data.
public struct ButtonSlotDescriptor: Identifiable, Hashable, Codable, Sendable {
    public let slot: Int
    public let friendlyName: String
    public let defaultKind: ButtonBindingKind
    /// Optional section label for devices whose slots split across swappable hardware (e.g. Naga Pro side panels). Side panels keep their own section in the button editor.
    public let group: String?

    /// Profile-specific placement for vendor controls whose slot numbers are reused across devices.
    private let location: String?

    public var locationGroup: String {
        if let location { return location }
        if let group, group != "Mouse" { return group }
        switch slot {
        case 1, 2: return "Clicks"
        case 3, 9, 10, 52, 53: return "Wheel"
        case 4, 5: return "Thumb"
        case 11, 12, 96: return "Top"
        default: return "Mouse"
        }
    }

    public init(slot: Int, friendlyName: String, defaultKind: ButtonBindingKind, group: String? = nil, location: String? = nil) {
        self.slot = slot
        self.friendlyName = friendlyName
        self.defaultKind = defaultKind
        self.group = group
        self.location = location
    }

    public var id: Int { slot }

    public static let defaults: [ButtonSlotDescriptor] = [
        ButtonSlotDescriptor(slot: 1, friendlyName: "Left Click", defaultKind: .leftClick), ButtonSlotDescriptor(slot: 2, friendlyName: "Right Click", defaultKind: .rightClick), ButtonSlotDescriptor(slot: 3, friendlyName: "Middle Click", defaultKind: .middleClick),
        ButtonSlotDescriptor(slot: 4, friendlyName: "Back Button", defaultKind: .mouseBack), ButtonSlotDescriptor(slot: 5, friendlyName: "Forward Button", defaultKind: .mouseForward), ButtonSlotDescriptor(slot: 9, friendlyName: "Scroll Up", defaultKind: .scrollUp),
        ButtonSlotDescriptor(slot: 10, friendlyName: "Scroll Down", defaultKind: .scrollDown), ButtonSlotDescriptor(slot: 96, friendlyName: "DPI Cycle", defaultKind: .default)
    ]
}

/// Defines button slot access values.
public enum ButtonSlotAccess: String, Codable, Hashable, Sendable {
    case editable
    case protocolReadOnly
    case softwareReadOnly

    public var defaultNotice: String? {
        switch self {
        case .editable: return nil
        case .protocolReadOnly: return "OpenSnek can see this button, but it cannot change it yet."
        case .softwareReadOnly: return "OpenSnek can detect this button, but this device does not expose remapping for it yet."
        }
    }
}

/// Stores documented button slot data.
public struct DocumentedButtonSlot: Identifiable, Hashable, Codable, Sendable {
    public let descriptor: ButtonSlotDescriptor
    public let access: ButtonSlotAccess
    public let note: String?

    public init(descriptor: ButtonSlotDescriptor, access: ButtonSlotAccess, note: String? = nil) {
        self.descriptor = descriptor
        self.access = access
        self.note = note
    }

    public var id: Int { descriptor.slot }
    public var slot: Int { descriptor.slot }
}

/// Stores button slot layout data.
public struct ButtonSlotLayout: Codable, Hashable, Sendable {
    public let visibleSlots: [ButtonSlotDescriptor]
    public let writableSlots: [Int]
    public let documentedSlots: [DocumentedButtonSlot]

    public init(visibleSlots: [ButtonSlotDescriptor], writableSlots: [Int], documentedSlots: [DocumentedButtonSlot] = []) {
        self.visibleSlots = visibleSlots
        self.writableSlots = writableSlots.sorted()

        let writable = Set(self.writableSlots)
        var documentedBySlot = Dictionary(
            uniqueKeysWithValues: visibleSlots.map { descriptor in
                let access: ButtonSlotAccess = writable.contains(descriptor.slot) ? .editable : .protocolReadOnly
                return (descriptor.slot, DocumentedButtonSlot(descriptor: descriptor, access: access))
            })
        for slot in documentedSlots { documentedBySlot[slot.slot] = slot }
        self.documentedSlots = documentedBySlot.values.sorted { $0.slot < $1.slot }
    }

    public func isEditable(_ slot: Int) -> Bool { writableSlots.contains(slot) }

    public func access(for slot: Int) -> ButtonSlotAccess { documentedSlots.first(where: { $0.slot == slot })?.access ?? (isEditable(slot) ? .editable : .protocolReadOnly) }

    public func documentedSlot(for slot: Int) -> DocumentedButtonSlot? { documentedSlots.first(where: { $0.slot == slot }) }

    public func notice(for slot: Int) -> String? { documentedSlot(for: slot)?.note ?? access(for: slot).defaultNotice }

    public var softwareReadOnlySlots: [DocumentedButtonSlot] { documentedSlots.filter { $0.access == .softwareReadOnly } }
}

/// Stores USB lighting zone descriptor data.
public struct USBLightingZoneDescriptor: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let label: String
    public let ledIDs: [UInt8]

    public init(id: String, label: String, ledIDs: [UInt8]) {
        self.id = id
        self.label = label
        self.ledIDs = ledIDs
    }
}

/// Stores USB lighting target descriptor data.
public struct USBLightingTargetDescriptor: Identifiable, Hashable, Codable, Sendable {
    public let zoneID: String
    public let zoneLabel: String
    public let ledID: UInt8

    public init(zoneID: String, zoneLabel: String, ledID: UInt8) {
        self.zoneID = zoneID
        self.zoneLabel = zoneLabel
        self.ledID = ledID
    }

    public var id: String { "\(zoneID):\(String(format: "%02X", ledID))" }
}

/// Stores passive DPI input descriptor data.
public struct PassiveDPIInputDescriptor: Hashable, Codable, Sendable {
    public let usagePage: Int
    public let usage: Int
    public let reportID: UInt8
    public let subtype: UInt8
    public let heartbeatSubtype: UInt8?
    public let profileSwitchPrefixes: [[UInt8]]
    public let profileSwitchPreludePrefixes: [[UInt8]]
    public let minInputReportSize: Int
    public let maxFeatureReportSize: Int?
    public let maximumDPI: Int

    public init(usagePage: Int, usage: Int, reportID: UInt8, subtype: UInt8, heartbeatSubtype: UInt8? = nil, profileSwitchPrefixes: [[UInt8]] = [], profileSwitchPreludePrefixes: [[UInt8]] = [], minInputReportSize: Int, maxFeatureReportSize: Int? = nil, maximumDPI: Int = 30_000) {
        self.usagePage = usagePage
        self.usage = usage
        self.reportID = reportID
        self.subtype = subtype
        self.heartbeatSubtype = heartbeatSubtype
        self.profileSwitchPrefixes = profileSwitchPrefixes
        self.profileSwitchPreludePrefixes = profileSwitchPreludePrefixes
        self.minInputReportSize = max(1, minInputReportSize)
        self.maxFeatureReportSize = maxFeatureReportSize
        self.maximumDPI = max(100, maximumDPI)
    }

    /// Defines coding keys for serialized data.
    private enum CodingKeys: String, CodingKey {
        case usagePage
        case usage
        case reportID
        case subtype
        case heartbeatSubtype
        case profileSwitchPrefixes
        case profileSwitchPreludePrefixes
        case minInputReportSize
        case maxFeatureReportSize
        case maximumDPI
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            usagePage: try container.decode(Int.self, forKey: .usagePage), usage: try container.decode(Int.self, forKey: .usage), reportID: try container.decode(UInt8.self, forKey: .reportID), subtype: try container.decode(UInt8.self, forKey: .subtype),
            heartbeatSubtype: try container.decodeIfPresent(UInt8.self, forKey: .heartbeatSubtype), profileSwitchPrefixes: try container.decodeIfPresent([[UInt8]].self, forKey: .profileSwitchPrefixes) ?? [],
            profileSwitchPreludePrefixes: try container.decodeIfPresent([[UInt8]].self, forKey: .profileSwitchPreludePrefixes) ?? [], minInputReportSize: try container.decodeIfPresent(Int.self, forKey: .minInputReportSize) ?? 6,
            maxFeatureReportSize: try container.decodeIfPresent(Int.self, forKey: .maxFeatureReportSize), maximumDPI: try container.decodeIfPresent(Int.self, forKey: .maximumDPI) ?? 30_000)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(usagePage, forKey: .usagePage)
        try container.encode(usage, forKey: .usage)
        try container.encode(reportID, forKey: .reportID)
        try container.encode(subtype, forKey: .subtype)
        try container.encodeIfPresent(heartbeatSubtype, forKey: .heartbeatSubtype)
        try container.encode(profileSwitchPrefixes, forKey: .profileSwitchPrefixes)
        try container.encode(profileSwitchPreludePrefixes, forKey: .profileSwitchPreludePrefixes)
        try container.encode(minInputReportSize, forKey: .minInputReportSize)
        try container.encodeIfPresent(maxFeatureReportSize, forKey: .maxFeatureReportSize)
        try container.encode(maximumDPI, forKey: .maximumDPI)
    }
}

/// Stores button binding draft data.
public struct ButtonBindingDraft: Hashable, Codable, Sendable {
    public var kind: ButtonBindingKind
    public var hidKey: Int
    public var hidModifiers: Int
    public var turboEnabled: Bool
    public var turboRate: Int
    public var clutchDPI: Int?

    public init(kind: ButtonBindingKind, hidKey: Int, hidModifiers: Int = 0, turboEnabled: Bool, turboRate: Int, clutchDPI: Int? = nil) {
        self.kind = kind
        self.hidKey = hidKey
        self.hidModifiers = max(0, min(255, hidModifiers))
        self.turboEnabled = turboEnabled
        self.turboRate = turboRate
        self.clutchDPI = clutchDPI.map { max(100, min(30_000, $0)) }
    }

    /// Defines coding keys for serialized data.
    private enum CodingKeys: String, CodingKey {
        case kind
        case hidKey
        case hidModifiers
        case turboEnabled
        case turboRate
        case clutchDPI
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.kind = try container.decode(ButtonBindingKind.self, forKey: .kind)
        self.hidKey = try container.decode(Int.self, forKey: .hidKey)
        self.hidModifiers = max(0, min(255, try container.decodeIfPresent(Int.self, forKey: .hidModifiers) ?? 0))
        self.turboEnabled = try container.decode(Bool.self, forKey: .turboEnabled)
        self.turboRate = try container.decode(Int.self, forKey: .turboRate)
        self.clutchDPI = try container.decodeIfPresent(Int.self, forKey: .clutchDPI).map { max(100, min(30_000, $0)) }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(kind, forKey: .kind)
        try container.encode(hidKey, forKey: .hidKey)
        if hidModifiers != 0 { try container.encode(hidModifiers, forKey: .hidModifiers) }
        try container.encode(turboEnabled, forKey: .turboEnabled)
        try container.encode(turboRate, forKey: .turboRate)
        try container.encodeIfPresent(clutchDPI, forKey: .clutchDPI)
    }
}

/// Stores device profile data.
public struct DeviceProfile: Hashable, Sendable {
    public let id: DeviceProfileID
    public let productName: String
    public let transport: DeviceTransportKind
    public let supportedProducts: Set<Int>
    public let usbTransactionID: UInt8?
    public let buttonLayout: ButtonSlotLayout
    public let supportsAdvancedLightingEffects: Bool
    public let supportedLightingEffects: [LightingEffectKind]
    public let usbLightingLEDIDs: [UInt8]
    public let usbLightingZones: [USBLightingZoneDescriptor]
    public let softwareLightingFrameLayout: SoftwareLightingFrameLayout?
    public let supportedSoftwareLightingPresets: [SoftwareLightingPresetID]
    public let passiveDPIInput: PassiveDPIInputDescriptor?
    public let supportsIndependentXYDPI: Bool
    public let supportsScrollModeControls: Bool
    public let supportsLightingBrightnessControls: Bool
    public let supportsLightingStateReads: Bool
    public let usesProjectedDPIStageWriteReadback: Bool
    public let onboardProfileSupport: OnboardProfileSupport
    public let onboardProfileCount: Int
    public let formFactor: DeviceFormFactor
    public let supportsDPIControls: Bool
    public let supportsPollRateControls: Bool
    public let supportsPowerManagementControls: Bool
    public let supportsButtonRemapControls: Bool
    /// Brightness write targets, also used for reads unless the profile overrides them.
    public let usbBrightnessLEDIDs: [UInt8]?
    /// Separate read targets for devices whose whole-device write address cannot be read.
    public let usbBrightnessReadLEDIDs: [UInt8]?
    /// Stored onboard target that also receives Bluetooth zone colour writes. Live zone writes
    /// (target `0x00`) reset on power cycle; the stored target is what the firmware loads at boot.
    public let bluetoothStoredLightingTarget: UInt8?
    /// Lowest brightness OpenSnek writes. Some firmware latches the LED off at brightness 0 and
    /// ignores later brightness raises until an effect is re-sent.
    public let minimumLightingBrightness: Int
    /// USB polling-rate register contract (`00:85/05`, `00:C0/40`, or `00:8E/0E`).
    public let usbPollRateProtocol: USBPollRateProtocol
    /// Polling rates exposed in the UI and accepted by USB patch filtering/writes.
    public let supportedPollRates: [Int]
    public let isLocallyValidated: Bool
    /// Per-slot transaction IDs for `02:0C` button writes. Some receivers (Naga V2 HyperSpeed)
    /// store a write sent with the generic transaction ID but only apply it live when the
    /// write carries the slot's own vendor ID, as Synapse sends it.
    public let usbButtonWriteTransactionIDs: [Int: UInt8]

    public init(
        id: DeviceProfileID, productName: String, transport: DeviceTransportKind, supportedProducts: Set<Int>, usbTransactionID: UInt8? = nil, buttonLayout: ButtonSlotLayout, supportsAdvancedLightingEffects: Bool, supportedLightingEffects: [LightingEffectKind] = LightingEffectKind.allCases,
        usbLightingLEDIDs: [UInt8] = [], usbLightingZones: [USBLightingZoneDescriptor] = [], softwareLightingFrameLayout: SoftwareLightingFrameLayout? = nil, supportedSoftwareLightingPresets: [SoftwareLightingPresetID] = [], passiveDPIInput: PassiveDPIInputDescriptor? = nil,
        supportsIndependentXYDPI: Bool = false, supportsScrollModeControls: Bool = false, supportsLightingBrightnessControls: Bool = false, supportsLightingStateReads: Bool = true, usesProjectedDPIStageWriteReadback: Bool = false, onboardProfileSupport: OnboardProfileSupport = .unavailable,
        onboardProfileCount: Int = 1, formFactor: DeviceFormFactor = .mouse, supportsDPIControls: Bool = true, supportsPollRateControls: Bool = true, supportsPowerManagementControls: Bool = true, supportsButtonRemapControls: Bool = true, usbBrightnessLEDIDs: [UInt8]? = nil,
        usbBrightnessReadLEDIDs: [UInt8]? = nil, bluetoothStoredLightingTarget: UInt8? = nil, minimumLightingBrightness: Int = 0, usbPollRateProtocol: USBPollRateProtocol = .standard, supportedPollRates: [Int] = [125, 500, 1000], isLocallyValidated: Bool = true,
        usbButtonWriteTransactionIDs: [Int: UInt8] = [:]
    ) {
        self.id = id
        self.productName = productName
        self.transport = transport
        self.supportedProducts = supportedProducts
        self.usbTransactionID = usbTransactionID
        self.buttonLayout = buttonLayout
        self.supportsAdvancedLightingEffects = supportsAdvancedLightingEffects
        self.supportedLightingEffects = supportedLightingEffects
        self.usbLightingLEDIDs = usbLightingLEDIDs
        self.usbLightingZones = usbLightingZones
        self.softwareLightingFrameLayout = softwareLightingFrameLayout
        self.supportedSoftwareLightingPresets = supportedSoftwareLightingPresets
        self.passiveDPIInput = passiveDPIInput
        self.supportsIndependentXYDPI = supportsIndependentXYDPI
        self.supportsScrollModeControls = supportsScrollModeControls
        self.supportsLightingBrightnessControls = supportsLightingBrightnessControls
        self.supportsLightingStateReads = supportsLightingStateReads
        self.usesProjectedDPIStageWriteReadback = usesProjectedDPIStageWriteReadback
        self.onboardProfileSupport = onboardProfileSupport
        self.onboardProfileCount = max(1, onboardProfileCount)
        self.formFactor = formFactor
        self.supportsDPIControls = supportsDPIControls
        self.supportsPollRateControls = supportsPollRateControls
        self.supportsPowerManagementControls = supportsPowerManagementControls
        self.supportsButtonRemapControls = supportsButtonRemapControls
        self.usbBrightnessLEDIDs = usbBrightnessLEDIDs
        self.usbBrightnessReadLEDIDs = usbBrightnessReadLEDIDs
        self.bluetoothStoredLightingTarget = bluetoothStoredLightingTarget
        self.minimumLightingBrightness = minimumLightingBrightness
        self.usbPollRateProtocol = usbPollRateProtocol
        self.supportedPollRates = supportedPollRates
        self.isLocallyValidated = isLocallyValidated
        self.usbButtonWriteTransactionIDs = usbButtonWriteTransactionIDs
    }

    public func matches(vendorID: Int, productID: Int, transport: DeviceTransportKind) -> Bool {
        guard transport == self.transport else { return false }
        let supportedVendor = vendorID == 0x1532 || vendorID == 0x068E
        return supportedVendor && supportedProducts.contains(productID)
    }

    public var allUSBLightingLEDIDs: [UInt8] {
        let ids = usbLightingLEDIDs.isEmpty ? usbLightingZones.flatMap(\.ledIDs) : usbLightingLEDIDs
        return ids.isEmpty ? [0x01] : ids
    }

    public var allUSBBrightnessLEDIDs: [UInt8] {
        guard let usbBrightnessLEDIDs, !usbBrightnessLEDIDs.isEmpty else { return allUSBLightingLEDIDs }
        return usbBrightnessLEDIDs
    }

    public var allUSBBrightnessReadLEDIDs: [UInt8] {
        guard let usbBrightnessReadLEDIDs, !usbBrightnessReadLEDIDs.isEmpty else { return allUSBBrightnessLEDIDs }
        return usbBrightnessReadLEDIDs
    }

    public func lightingZone(id zoneID: String) -> USBLightingZoneDescriptor? { usbLightingZones.first(where: { $0.id == zoneID }) }

    public func usbEffectLEDID(for kind: LightingEffectKind, target: UInt8) -> UInt8 {
        if transport == .usb, id == .basiliskV4Hyperspeed, kind == .wave { return 0x0A }
        return target
    }

    public func lightingTargets(for zoneID: String? = nil) -> [USBLightingTargetDescriptor]? {
        let normalizedZoneID = zoneID?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        if normalizedZoneID == nil || normalizedZoneID == "" || normalizedZoneID == "all" {
            if !usbLightingZones.isEmpty { return usbLightingZones.flatMap { zone in zone.ledIDs.map { ledID in USBLightingTargetDescriptor(zoneID: zone.id, zoneLabel: zone.label, ledID: ledID) } } }
            return allUSBLightingLEDIDs.map { ledID in USBLightingTargetDescriptor(zoneID: String(format: "led_%02x", ledID), zoneLabel: String(format: "LED 0x%02X", ledID), ledID: ledID) }
        }

        guard let zone = lightingZone(id: normalizedZoneID ?? "") else { return nil }
        return zone.ledIDs.map { ledID in USBLightingTargetDescriptor(zoneID: zone.id, zoneLabel: zone.label, ledID: ledID) }
    }

    public func lightingLEDIDs(for zoneID: String? = nil) -> [UInt8]? { lightingTargets(for: zoneID)?.map(\.ledID) }

    public var supportsMappedOnboardProfileCRUD: Bool { onboardProfileSupport == .mappedCore }

    /// Transaction ID for a `02:0C` write to `slot`: the slot's own ID when the profile has one.
    public func usbButtonWriteTransactionID(forSlot slot: Int) -> UInt8? { usbButtonWriteTransactionIDs[slot] ?? usbTransactionID }

    /// Hardware-active button bank captured independently of onboard profile management.
    public var bluetoothActiveButtonReadTarget: Int? { transport == .bluetooth && id == .nagaV2Hyperspeed ? 0 : nil }

    /// Changed-write/readback and raw-original restore are validated on Basilisk V4 BLE (`05 82/02`).
    public var supportsBluetoothLowBatteryThresholdControls: Bool { transport == .bluetooth && id == .basiliskV4Hyperspeed }
}

/// Adds scoped helpers for `MouseDevice`.
public extension MouseDevice {
    private var resolvedProfile: DeviceProfile? { DeviceProfiles.resolve(vendorID: vendor_id, productID: product_id, transport: transport) }

    var bluetoothActiveButtonReadTarget: Int? { resolvedProfile?.bluetoothActiveButtonReadTarget }

    var hasRechargeableBattery: Bool { resolvedProfile?.id.hasRechargeableBattery == true }

    /// Only these receiver profiles stream custom frames and can yield their LEDs to a charging dock.
    var usesDockChargingLightingOverride: Bool { transport == .usb && supportsSoftwareLightingEffects && [0x00AB, 0x00A8].contains(product_id) }

    var supportsSoftwareLightingEffects: Bool {
        guard transport == .usb, let profile = resolvedProfile else { return false }
        return profile.softwareLightingFrameLayout != nil && !profile.supportedSoftwareLightingPresets.isEmpty
    }

    var supportedSoftwareLightingPresets: [SoftwareLightingPresetID] {
        guard supportsSoftwareLightingEffects else { return [] }
        return resolvedProfile?.supportedSoftwareLightingPresets ?? []
    }

    // Defaults to true for unprofiled devices so existing mouse behavior is
    // unchanged; only profiles that explicitly disable DPI opt out.
    var supportsDPIControls: Bool { resolvedProfile?.supportsDPIControls ?? true }

    var supportsScrollModeControls: Bool {
        guard transport == .usb else { return false }
        return resolvedProfile?.supportsScrollModeControls ?? false
    }

    var supportsLightingColorControls: Bool { !(resolvedProfile?.supportedLightingEffects.isEmpty ?? false) }

    var supportsLightingBrightnessControls: Bool {
        guard showsLightingControls else { return false }
        return resolvedProfile?.supportsLightingBrightnessControls ?? false
    }

    var supportsLowBatteryThresholdControls: Bool {
        if transport == .bluetooth { return resolvedProfile?.supportsBluetoothLowBatteryThresholdControls ?? false }
        return resolvedProfile?.supportsPowerManagementControls ?? true
    }

    var supportedPollRates: [Int] { resolvedProfile?.supportedPollRates ?? [125, 500, 1000] }

    func clampedLightingBrightness(_ value: Int) -> Int { max(value, resolvedProfile?.minimumLightingBrightness ?? 0) }

    var usesProjectedDPIStageWriteReadback: Bool { return resolvedProfile?.usesProjectedDPIStageWriteReadback ?? false }

    func supportsSoftwareLightingPreset(_ preset: SoftwareLightingPresetID) -> Bool { supportedSoftwareLightingPresets.contains(preset) }

    var softwareLightingFrameLayout: SoftwareLightingFrameLayout? {
        guard supportsSoftwareLightingEffects else { return nil }
        return resolvedProfile?.softwareLightingFrameLayout
    }
}

/// Defines device profiles values.
public enum DeviceProfiles {
    public static let minimumDPI = 100
    public static let defaultMaximumDPI = 30_000
    public static let minimumDpiStageCount = 1
    public static let maximumDpiStageCount = 5
    public static let sliderLowAnchorDPI = 2_000
    public static let sliderMidAnchorDPI = 10_000
    public static let sliderHighAnchorDPI = 20_000
    public static let sliderLowAnchorPosition = 0.5
    public static let sliderMidAnchorPosition = 0.75
    public static let sliderHighAnchorPosition = 0.9
    public static let sliderFineStepDPI = 100
    public static let sliderMidStepDPI = 250
    public static let sliderHighStepDPI = 500
    public static let sliderExtremeStepDPI = 1_000

    public static let basiliskV3XUSBLightingEffects: [LightingEffectKind] = [.off, .staticColor, .spectrum, .wave, .reactive, .pulseRandom, .pulseSingle, .pulseDual]

    public static let basiliskV335KUSBLightingEffects: [LightingEffectKind] = [.off, .staticColor, .spectrum, .wave]

    public static let basiliskV3XButtonSlots: [ButtonSlotDescriptor] = [
        ButtonSlotDescriptor(slot: 1, friendlyName: "Left Click", defaultKind: .leftClick), ButtonSlotDescriptor(slot: 2, friendlyName: "Right Click", defaultKind: .rightClick), ButtonSlotDescriptor(slot: 3, friendlyName: "Middle Click", defaultKind: .middleClick),
        ButtonSlotDescriptor(slot: 4, friendlyName: "Back Button", defaultKind: .mouseBack), ButtonSlotDescriptor(slot: 5, friendlyName: "Forward Button", defaultKind: .mouseForward), ButtonSlotDescriptor(slot: 9, friendlyName: "Scroll Up", defaultKind: .scrollUp),
        ButtonSlotDescriptor(slot: 10, friendlyName: "Scroll Down", defaultKind: .scrollDown), ButtonSlotDescriptor(slot: 96, friendlyName: "DPI Cycle", defaultKind: .default)
    ]

    // On the HyperSpeed receiver the side Hypershift / Sniper button is slot 0x39 (57),
    // listed by the firmware's own `0x02:0x84` button inventory. The older slot 0x06 guess is
    // rejected with status 0x03. Slot 57 round-trips `0x02:0x0C` writes on the direct and persistent
    // layers; see captures/usb/2026-11-30-basilisk-v3x-slot57/.
    public static let basiliskV3XUSBButtonSlots: [ButtonSlotDescriptor] = Array(basiliskV3XButtonSlots.prefix(5)) + [ButtonSlotDescriptor(slot: 57, friendlyName: "Hypershift / Sniper", defaultKind: .default, location: "Thumb")] + Array(basiliskV3XButtonSlots.dropFirst(5))

    public static let basiliskV3XUSBLightingZones: [USBLightingZoneDescriptor] = [USBLightingZoneDescriptor(id: "scroll_wheel", label: "Scroll Wheel", ledIDs: [0x01])]

    public static let basiliskV3XDocumentedReadOnlySlots: [DocumentedButtonSlot] = [
        DocumentedButtonSlot(descriptor: ButtonSlotDescriptor(slot: 6, friendlyName: "Hypershift / Sniper", defaultKind: .default, location: "Thumb"), access: .softwareReadOnly, note: "Hypershift / Sniper uses slot 57 on this mouse.")
    ]

    public static let basiliskV3FamilyButtonSlots: [ButtonSlotDescriptor] = [
        ButtonSlotDescriptor(slot: 1, friendlyName: "Left Click", defaultKind: .leftClick), ButtonSlotDescriptor(slot: 2, friendlyName: "Right Click", defaultKind: .rightClick), ButtonSlotDescriptor(slot: 3, friendlyName: "Middle Click", defaultKind: .middleClick),
        ButtonSlotDescriptor(slot: 4, friendlyName: "Back Button", defaultKind: .mouseBack), ButtonSlotDescriptor(slot: 5, friendlyName: "Forward Button", defaultKind: .mouseForward), ButtonSlotDescriptor(slot: 9, friendlyName: "Scroll Up", defaultKind: .scrollUp),
        ButtonSlotDescriptor(slot: 10, friendlyName: "Scroll Down", defaultKind: .scrollDown), ButtonSlotDescriptor(slot: 15, friendlyName: "Sensitivity Clutch", defaultKind: .default, location: "Thumb"), ButtonSlotDescriptor(slot: 52, friendlyName: "Wheel Tilt Left", defaultKind: .scrollLeft),
        ButtonSlotDescriptor(slot: 53, friendlyName: "Wheel Tilt Right", defaultKind: .scrollRight), ButtonSlotDescriptor(slot: 96, friendlyName: "DPI Button", defaultKind: .default)
    ]

    public static let basiliskV3ProBluetoothButtonSlots = basiliskV3FamilyButtonSlots
    public static let basiliskV335KUSBButtonSlots = basiliskV3FamilyButtonSlots
    public static let basiliskV3ProUSBButtonSlots = basiliskV3FamilyButtonSlots
    private static let basiliskV3USBFamilyTransactionID: UInt8 = 0x1F
    private static let basiliskV3USBFamilyLightingLEDIDs: [UInt8] = [0x01, 0x04, 0x0A]
    private static let basiliskV3USBFamilyProfileSwitchPrefixes: [[UInt8]] = [[0x05, 0x39]]

    public static let basiliskV3ProBluetoothDocumentedReadOnlySlots: [DocumentedButtonSlot] = [
        DocumentedButtonSlot(
            descriptor: ButtonSlotDescriptor(slot: 106, friendlyName: "Profile Button", defaultKind: .default, location: "Underside"), access: .softwareReadOnly, note: "The V3 Pro Bluetooth path still needs capture-backed profile-button defaults before OpenSnek can expose this control.")
    ]

    public static let basiliskV3USBFamilyDocumentedReadOnlySlots: [DocumentedButtonSlot] = [
        DocumentedButtonSlot(descriptor: ButtonSlotDescriptor(slot: 14, friendlyName: "Scroll Mode Toggle", defaultKind: .default, location: "Wheel"), access: .protocolReadOnly, note: "OpenSnek can see this button, but the device does not let apps remap it yet."),
        DocumentedButtonSlot(descriptor: ButtonSlotDescriptor(slot: 106, friendlyName: "Profile Button", defaultKind: .default, location: "Underside"), access: .protocolReadOnly, note: "OpenSnek can see this button, but profile-button remap ACK/readback is not stable enough to expose yet.")
    ]

    public static let basiliskV335KUSBDocumentedReadOnlySlots = basiliskV3USBFamilyDocumentedReadOnlySlots
    public static let basiliskV3USBDocumentedReadOnlySlots = basiliskV3USBFamilyDocumentedReadOnlySlots

    public static let basiliskV335KUSBLightingZones: [USBLightingZoneDescriptor] = [
        USBLightingZoneDescriptor(id: "scroll_wheel", label: "Scroll Wheel", ledIDs: [0x01]), USBLightingZoneDescriptor(id: "logo", label: "Logo", ledIDs: [0x04]), USBLightingZoneDescriptor(id: "underglow", label: "Underglow", ledIDs: [0x0A])
    ]

    public static let basiliskV3ProUSBDocumentedReadOnlySlots = basiliskV3USBFamilyDocumentedReadOnlySlots

    public static let basiliskV3XUSB = DeviceProfile(
        id: .basiliskV3XHyperspeed, productName: "Basilisk V3 X HyperSpeed", transport: .usb, supportedProducts: [0x00B9], usbTransactionID: 0x1F, buttonLayout: ButtonSlotLayout(visibleSlots: basiliskV3XUSBButtonSlots, writableSlots: basiliskV3XUSBButtonSlots.map(\.slot), documentedSlots: []),
        supportsAdvancedLightingEffects: true, supportedLightingEffects: basiliskV3XUSBLightingEffects, usbLightingLEDIDs: [0x01], usbLightingZones: basiliskV3XUSBLightingZones,
        passiveDPIInput: PassiveDPIInputDescriptor(usagePage: 0x01, usage: 0x06, reportID: 0x05, subtype: 0x02, minInputReportSize: 5, maximumDPI: 18_000), usesProjectedDPIStageWriteReadback: true, onboardProfileCount: 1)

    public static let basiliskV335KUSB = basiliskV3USBFamilyProfile(id: .basiliskV335K, productName: "Basilisk V3 35K", supportedProducts: [0x00CB], maximumDPI: 35_000)

    public static let basiliskV3USB = basiliskV3USBFamilyProfile(id: .basiliskV3, productName: "Basilisk V3", supportedProducts: [0x0099], maximumDPI: 26_000, isLocallyValidated: false)

    public static let basiliskV3ProUSB = basiliskV3USBFamilyProfile(id: .basiliskV3Pro, productName: "Basilisk V3 Pro", supportedProducts: [0x00AA, 0x00AB], maximumDPI: 30_000, supportedSoftwareLightingPresets: SoftwareLightingPresetID.basiliskV3ProPresets)

    private static func basiliskV3USBFamilyProfile(id: DeviceProfileID, productName: String, supportedProducts: Set<Int>, maximumDPI: Int, supportedSoftwareLightingPresets: [SoftwareLightingPresetID] = SoftwareLightingPresetID.animatedPresets, isLocallyValidated: Bool = true) -> DeviceProfile {
        DeviceProfile(
            id: id, productName: productName, transport: .usb, supportedProducts: supportedProducts, usbTransactionID: basiliskV3USBFamilyTransactionID,
            buttonLayout: ButtonSlotLayout(visibleSlots: basiliskV3FamilyButtonSlots, writableSlots: basiliskV3FamilyButtonSlots.map(\.slot), documentedSlots: basiliskV3USBFamilyDocumentedReadOnlySlots), supportsAdvancedLightingEffects: true,
            supportedLightingEffects: basiliskV335KUSBLightingEffects, usbLightingLEDIDs: basiliskV3USBFamilyLightingLEDIDs, usbLightingZones: basiliskV335KUSBLightingZones, softwareLightingFrameLayout: .basiliskV3ProUSB, supportedSoftwareLightingPresets: supportedSoftwareLightingPresets,
            passiveDPIInput: PassiveDPIInputDescriptor(usagePage: 0x01, usage: 0x06, reportID: 0x05, subtype: 0x02, profileSwitchPrefixes: basiliskV3USBFamilyProfileSwitchPrefixes, minInputReportSize: 5, maximumDPI: maximumDPI), supportsIndependentXYDPI: true, supportsScrollModeControls: true,
            supportsLightingBrightnessControls: true, onboardProfileSupport: .mappedCore, onboardProfileCount: 5, isLocallyValidated: isLocallyValidated)
    }

    public static let basiliskV3XBluetooth = DeviceProfile(
        id: .basiliskV3XHyperspeed, productName: "Basilisk V3 X HyperSpeed", transport: .bluetooth, supportedProducts: [0x00BA], buttonLayout: ButtonSlotLayout(visibleSlots: basiliskV3XUSBButtonSlots, writableSlots: basiliskV3XUSBButtonSlots.map(\.slot), documentedSlots: []),
        supportsAdvancedLightingEffects: false, supportedLightingEffects: [.staticColor], usbLightingLEDIDs: [0x01], usbLightingZones: basiliskV3XUSBLightingZones,
        passiveDPIInput: PassiveDPIInputDescriptor(usagePage: 0x01, usage: 0x02, reportID: 0x05, subtype: 0x02, heartbeatSubtype: 0x10, minInputReportSize: 7, maxFeatureReportSize: 1, maximumDPI: 18_000), supportsLightingBrightnessControls: true, onboardProfileCount: 1)

    // V4 extra-button positions were press-correlated on the receiver; native defaults are preserved.
    public static let basiliskV4ButtonSlots: [ButtonSlotDescriptor] = [
        ButtonSlotDescriptor(slot: 1, friendlyName: "Left Click", defaultKind: .leftClick), ButtonSlotDescriptor(slot: 2, friendlyName: "Right Click", defaultKind: .rightClick), ButtonSlotDescriptor(slot: 3, friendlyName: "Middle Click", defaultKind: .middleClick),
        ButtonSlotDescriptor(slot: 4, friendlyName: "Back Button", defaultKind: .mouseBack), ButtonSlotDescriptor(slot: 5, friendlyName: "Forward Button", defaultKind: .mouseForward), ButtonSlotDescriptor(slot: 52, friendlyName: "Scroll Left", defaultKind: .default),
        ButtonSlotDescriptor(slot: 53, friendlyName: "Scroll Right", defaultKind: .default), ButtonSlotDescriptor(slot: 9, friendlyName: "Scroll Up", defaultKind: .scrollUp), ButtonSlotDescriptor(slot: 10, friendlyName: "Scroll Down", defaultKind: .scrollDown),
        ButtonSlotDescriptor(slot: 57, friendlyName: "Thumb Paddle", defaultKind: .default, location: "Thumb"), ButtonSlotDescriptor(slot: 128, friendlyName: "Front Side Button", defaultKind: .default, location: "Thumb"),
        ButtonSlotDescriptor(slot: 14, friendlyName: "Underside Button", defaultKind: .default, location: "Underside")
    ]

    // Cable inherits the receiver map. Nine slots were exercised on cable; 14, 57 and 128 were exercised on the receiver.
    public static let basiliskV4WiredButtonSlots = basiliskV4ButtonSlots

    // Scoped local read/write/restore evidence: captures/ble/2026-11-08-basilisk-v4-hyperspeed/.
    // Low-battery threshold write/readback/restore evidence: captures/ble/2026-10-18-basilisk-v4-hyperspeed/parity-followup.md.
    // Effect ACKs did not change authoritative state, so lighting is brightness-only.
    public static let basiliskV4HyperspeedBluetooth = DeviceProfile(
        id: .basiliskV4Hyperspeed, productName: "Basilisk V4 HyperSpeed", transport: .bluetooth, supportedProducts: [0x00EC], buttonLayout: ButtonSlotLayout(visibleSlots: basiliskV4ButtonSlots, writableSlots: basiliskV4ButtonSlots.map(\.slot)), supportsAdvancedLightingEffects: false,
        supportedLightingEffects: [], usbLightingLEDIDs: [0x0A], usbLightingZones: [USBLightingZoneDescriptor(id: "underglow", label: "Underglow", ledIDs: [0x0A])], supportsIndependentXYDPI: true, supportsLightingBrightnessControls: true, supportsLightingStateReads: false,
        supportsPollRateControls: false)

    // Receiver PID 00EA (`00:8E/0E` polling); Wave effect contributor-validated in captures/usb/2026-10-18-basilisk-v4-hyperspeed/.
    public static let basiliskV4HyperspeedUSB = DeviceProfile(
        id: .basiliskV4Hyperspeed, productName: "Basilisk V4 HyperSpeed", transport: .usb, supportedProducts: [0x00EA], usbTransactionID: 0x1F, buttonLayout: ButtonSlotLayout(visibleSlots: basiliskV4ButtonSlots, writableSlots: basiliskV4ButtonSlots.map(\.slot)),
        supportsAdvancedLightingEffects: true, supportedLightingEffects: [.off, .staticColor, .spectrum, .wave, .pulseRandom, .pulseSingle, .pulseDual], usbLightingLEDIDs: [0x00], usbLightingZones: [USBLightingZoneDescriptor(id: "underglow", label: "Underglow", ledIDs: [0x00])],
        supportsIndependentXYDPI: true, supportsLightingBrightnessControls: true, usbBrightnessLEDIDs: [0x00], usbBrightnessReadLEDIDs: [0x0A], usbPollRateProtocol: .profileScoped)

    // Contributor-validated wired cable PID 00EB: captures/usb/2026-10-18-basilisk-v4-hyperspeed/.
    // Uses extended `00:C0/40` polling (125/250/500/1000 Hz) and direct LED `0x0A` addressing.
    public static let basiliskV4HyperspeedWiredUSB = DeviceProfile(
        id: .basiliskV4HyperspeedWired, productName: "Basilisk V4 HyperSpeed", transport: .usb, supportedProducts: [0x00EB], usbTransactionID: 0x1F, buttonLayout: ButtonSlotLayout(visibleSlots: basiliskV4WiredButtonSlots, writableSlots: basiliskV4WiredButtonSlots.map(\.slot)),
        supportsAdvancedLightingEffects: true, supportedLightingEffects: [.off, .staticColor, .spectrum, .wave, .pulseRandom, .pulseSingle, .pulseDual], usbLightingLEDIDs: [0x0A], usbLightingZones: [USBLightingZoneDescriptor(id: "underglow", label: "Underglow", ledIDs: [0x0A])],
        supportsIndependentXYDPI: false, supportsLightingBrightnessControls: true, usbBrightnessLEDIDs: [0x0A], usbBrightnessReadLEDIDs: [0x0A], usbPollRateProtocol: .extended, supportedPollRates: [125, 250, 500, 1000], isLocallyValidated: false)

    // MARK: - Razer Basilisk Mobile (Bluetooth, 068E:00D5)

    // Contributor-validated: captures/ble/2026-11-22-basilisk-mobile/.
    // The firmware lists a single LED (0x04, the logo/status indicator) and answers the V3 Pro
    // zone-state keys: 10 83/10 03 00 04 for live lighting and 10 83/10 03 01 04 for onboard
    // target 1. Live writes reset on power cycle; target 1 is loaded at boot (static red and
    // breathing green were visually confirmed after a power cycle), so writes are mirrored there.
    // All eight Naga V3 Pro-style effect bodies ACK, read back and rendered; wave shows as a fast
    // colour cycle on the single LED. DPI uses the shared 36-byte read / 38-byte write table with
    // independent X/Y (Focus X 18K sensor). Sleep timeout is little-endian at 05 84/05 04 00 00.
    // Button slots share the V4 Bluetooth path (even-lane readback, raw block writes, target 1
    // verification); slot 0x05 was remapped to right click, press-checked, and restored.
    // Brightness writes are live only (both 10 85 00/01 04 read ff again after a power cycle).
    // Slot inventory 08 80 00 00 lists exactly these ten slots; no scroll-mode toggle slot is offered.
    // Factory blocks come from the factory lane of each 08 84 <target> <slot> read.
    public static let basiliskMobileButtonSlots: [ButtonSlotDescriptor] = [
        ButtonSlotDescriptor(slot: 1, friendlyName: "Left Click", defaultKind: .leftClick), ButtonSlotDescriptor(slot: 2, friendlyName: "Right Click", defaultKind: .rightClick), ButtonSlotDescriptor(slot: 3, friendlyName: "Middle Click", defaultKind: .middleClick),
        ButtonSlotDescriptor(slot: 4, friendlyName: "Back Button", defaultKind: .mouseBack), ButtonSlotDescriptor(slot: 5, friendlyName: "Forward Button", defaultKind: .mouseForward), ButtonSlotDescriptor(slot: 128, friendlyName: "AI Prompt Master", defaultKind: .default, location: "Thumb"),
        ButtonSlotDescriptor(slot: 52, friendlyName: "Scroll Left", defaultKind: .default), ButtonSlotDescriptor(slot: 53, friendlyName: "Scroll Right", defaultKind: .default), ButtonSlotDescriptor(slot: 9, friendlyName: "Scroll Up", defaultKind: .scrollUp),
        ButtonSlotDescriptor(slot: 10, friendlyName: "Scroll Down", defaultKind: .scrollDown)
    ]

    // Wave renders but has nowhere to travel on the single logo LED: it is a fast colour cycle that
    // duplicates Spectrum, and its direction does nothing, so it is not offered.
    public static let basiliskMobileLightingEffects: [LightingEffectKind] = LightingEffectKind.allCases.filter { $0 != .wave }

    public static let basiliskMobileLightingZones: [USBLightingZoneDescriptor] = [USBLightingZoneDescriptor(id: "logo", label: "Logo", ledIDs: [0x04])]

    public static let basiliskMobileBluetooth = DeviceProfile(
        id: .basiliskMobile, productName: "Basilisk Mobile", transport: .bluetooth, supportedProducts: [0x00D5], buttonLayout: ButtonSlotLayout(visibleSlots: basiliskMobileButtonSlots, writableSlots: basiliskMobileButtonSlots.map(\.slot)), supportsAdvancedLightingEffects: true,
        supportedLightingEffects: basiliskMobileLightingEffects, usbLightingLEDIDs: [0x04], usbLightingZones: basiliskMobileLightingZones, supportsIndependentXYDPI: true, supportsLightingBrightnessControls: true, supportsPollRateControls: false, bluetoothStoredLightingTarget: 0x01,
        minimumLightingBrightness: 1, isLocallyValidated: false)

    // Cable (1532:00D3) and HyperSpeed receiver (1532:00D4), contributor-validated:
    // captures/usb/2026-11-23-basilisk-mobile/. Standard transaction 0x1F commands answer:
    // logo LED 0x04 effects and brightness, the 38-byte DPI table, poll rate, sleep, battery, and
    // the same ten-slot button inventory. Settings are shared with the Bluetooth connection.
    // Brightness 0 latches the LED off until an effect is re-sent, so writes are clamped to 1.
    // The receiver forwards the same commands; requests time out (status 0x04) while the mouse sleeps.
    public static let basiliskMobileUSB = DeviceProfile(
        id: .basiliskMobile, productName: "Basilisk Mobile", transport: .usb, supportedProducts: [0x00D3, 0x00D4], usbTransactionID: 0x1F, buttonLayout: ButtonSlotLayout(visibleSlots: basiliskMobileButtonSlots, writableSlots: basiliskMobileButtonSlots.map(\.slot)),
        supportsAdvancedLightingEffects: true, supportedLightingEffects: basiliskMobileLightingEffects, usbLightingLEDIDs: [0x04], usbLightingZones: basiliskMobileLightingZones, supportsIndependentXYDPI: true, supportsLightingBrightnessControls: true, minimumLightingBrightness: 1,
        isLocallyValidated: false)

    public static let basiliskV3ProBluetooth = basiliskV3ProBluetoothFamilyProfile(id: .basiliskV3Pro, productName: "Basilisk V3 Pro", supportedProducts: [0x00AC], maximumDPI: 30_000)

    // The translucent Phantom Green Edition has no logo LED (OpenRazer exposes no logo methods and a 1x12
    // matrix for its USB IDs 0x00D6/0x00D7), so only the scroll wheel and underglow zones are exposed even
    // though the firmware still lists LED 0x04.
    public static let basiliskV3Pro35KPhantomGreenLightingZones: [USBLightingZoneDescriptor] = [USBLightingZoneDescriptor(id: "scroll_wheel", label: "Scroll Wheel", ledIDs: [0x01]), USBLightingZoneDescriptor(id: "underglow", label: "Underglow", ledIDs: [0x0A])]

    // USB identities and controls are mapped from OpenRazer and the shared Basilisk backend, not
    // hardware validated. Keep custom frames off: the Phantom's 1x12 matrix is not our 14-cell layout.
    // USB profile metadata/CRUD also needs its own evidence; the Bluetooth rejection is not USB proof.
    public static let basiliskV3Pro35KPhantomGreenUSB = DeviceProfile(
        id: .basiliskV3Pro35K, productName: "Basilisk V3 Pro 35K Phantom Green Edition", transport: .usb, supportedProducts: [0x00D6, 0x00D7], usbTransactionID: basiliskV3USBFamilyTransactionID,
        buttonLayout: ButtonSlotLayout(visibleSlots: basiliskV3FamilyButtonSlots, writableSlots: basiliskV3FamilyButtonSlots.map(\.slot), documentedSlots: basiliskV3USBFamilyDocumentedReadOnlySlots), supportsAdvancedLightingEffects: true, supportedLightingEffects: basiliskV335KUSBLightingEffects,
        usbLightingLEDIDs: [0x01, 0x0A], usbLightingZones: basiliskV3Pro35KPhantomGreenLightingZones, passiveDPIInput: PassiveDPIInputDescriptor(usagePage: 0x01, usage: 0x06, reportID: 0x05, subtype: 0x02, minInputReportSize: 5, maximumDPI: 35_000), supportsIndependentXYDPI: true,
        supportsScrollModeControls: true, supportsLightingBrightnessControls: true, isLocallyValidated: false)

    // Advertises as "BSKV3P 35K"; contributor validated against the Basilisk V3 Pro Bluetooth vendor surface.
    // Onboard profile CRUD stays off: the tested unit rejects every `03 84` metadata read with status 0x03,
    // so DPI, lighting, and button edits use the live keys instead of the stored-profile transaction.
    public static let basiliskV3Pro35KPhantomGreenBluetooth = basiliskV3ProBluetoothFamilyProfile(
        id: .basiliskV3Pro35K, productName: "Basilisk V3 Pro 35K Phantom Green Edition", supportedProducts: [0x00D8], maximumDPI: 35_000, lightingZones: basiliskV3Pro35KPhantomGreenLightingZones, onboardProfileSupport: .unavailable, isLocallyValidated: false)

    private static func basiliskV3ProBluetoothFamilyProfile(
        id: DeviceProfileID, productName: String, supportedProducts: Set<Int>, maximumDPI: Int, lightingZones: [USBLightingZoneDescriptor] = basiliskV335KUSBLightingZones, onboardProfileSupport: OnboardProfileSupport = .mappedCore, isLocallyValidated: Bool = true
    ) -> DeviceProfile {
        DeviceProfile(
            id: id, productName: productName, transport: .bluetooth, supportedProducts: supportedProducts,
            buttonLayout: ButtonSlotLayout(visibleSlots: basiliskV3FamilyButtonSlots, writableSlots: basiliskV3FamilyButtonSlots.map(\.slot), documentedSlots: basiliskV3ProBluetoothDocumentedReadOnlySlots), supportsAdvancedLightingEffects: false, supportedLightingEffects: [.staticColor],
            usbLightingLEDIDs: lightingZones.flatMap(\.ledIDs), usbLightingZones: lightingZones,
            passiveDPIInput: PassiveDPIInputDescriptor(
                usagePage: 0x01, usage: 0x02, reportID: 0x05, subtype: 0x02, heartbeatSubtype: 0x10, profileSwitchPrefixes: [[0x05, 0x05, 0x39, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]], profileSwitchPreludePrefixes: [[0x04, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]], minInputReportSize: 7,
                maxFeatureReportSize: 1, maximumDPI: maximumDPI), supportsIndependentXYDPI: true, supportsLightingBrightnessControls: true, onboardProfileSupport: onboardProfileSupport, onboardProfileCount: onboardProfileSupport.isSupported ? 5 : 1, isLocallyValidated: isLocallyValidated)
    }

    public static let orochiV2BluetoothButtonSlots: [ButtonSlotDescriptor] = [
        ButtonSlotDescriptor(slot: 1, friendlyName: "Left Click", defaultKind: .leftClick), ButtonSlotDescriptor(slot: 2, friendlyName: "Right Click", defaultKind: .rightClick), ButtonSlotDescriptor(slot: 3, friendlyName: "Middle Click", defaultKind: .middleClick),
        ButtonSlotDescriptor(slot: 4, friendlyName: "Back Button", defaultKind: .mouseBack), ButtonSlotDescriptor(slot: 5, friendlyName: "Forward Button", defaultKind: .mouseForward), ButtonSlotDescriptor(slot: 9, friendlyName: "Scroll Up", defaultKind: .scrollUp),
        ButtonSlotDescriptor(slot: 10, friendlyName: "Scroll Down", defaultKind: .scrollDown), ButtonSlotDescriptor(slot: 96, friendlyName: "DPI Cycle", defaultKind: .default)
    ]

    public static let orochiV2Bluetooth = DeviceProfile(
        id: .orochiV2, productName: "Orochi V2", transport: .bluetooth, supportedProducts: [0x0095], buttonLayout: ButtonSlotLayout(visibleSlots: orochiV2BluetoothButtonSlots, writableSlots: [1, 2, 3, 4, 5, 9, 10, 96]), supportsAdvancedLightingEffects: false, supportedLightingEffects: [],
        usbLightingLEDIDs: [], usbLightingZones: [], passiveDPIInput: PassiveDPIInputDescriptor(usagePage: 0x01, usage: 0x02, reportID: 0x05, subtype: 0x02, heartbeatSubtype: 0x10, minInputReportSize: 7, maxFeatureReportSize: 1, maximumDPI: 18_000), onboardProfileCount: 1)

    // Naga Pro's three swappable side panels (2-button, 6-button, 12-button) share one static firmware slot table; only one panel's buttons are physically wired at a time.
    public static let nagaProUSBButtonSlots: [ButtonSlotDescriptor] = [
        ButtonSlotDescriptor(slot: 1, friendlyName: "Left Click", defaultKind: .leftClick, group: "Mouse"), ButtonSlotDescriptor(slot: 2, friendlyName: "Right Click", defaultKind: .rightClick, group: "Mouse"),
        ButtonSlotDescriptor(slot: 3, friendlyName: "Middle Click", defaultKind: .middleClick, group: "Mouse"), ButtonSlotDescriptor(slot: 9, friendlyName: "Scroll Up", defaultKind: .scrollUp, group: "Mouse"),
        ButtonSlotDescriptor(slot: 10, friendlyName: "Scroll Down", defaultKind: .scrollDown, group: "Mouse"), ButtonSlotDescriptor(slot: 11, friendlyName: "DPI Down", defaultKind: .default, group: "Mouse"),
        ButtonSlotDescriptor(slot: 12, friendlyName: "DPI Up", defaultKind: .default, group: "Mouse"), ButtonSlotDescriptor(slot: 52, friendlyName: "Wheel Tilt Left", defaultKind: .scrollLeft, group: "Mouse"),
        ButtonSlotDescriptor(slot: 53, friendlyName: "Wheel Tilt Right", defaultKind: .scrollRight, group: "Mouse"),
        // The underside button cycles the saved onboard profiles. Its unassigned banks hold the
        // factory block `07 01 04` (the same profile-cycle action the Naga V2 Pro and Naga V3 Pro
        // ship at this slot), while this unit's live layers hold a remapped `06 01 06`, so the slot
        // demonstrably accepts writes. Contributor validation on the receiver (2026-10-17):
        // captures/usb/2026-10-06-naga-pro-side-panel-validation/README.md.
        ButtonSlotDescriptor(slot: 14, friendlyName: "Profile Button", defaultKind: .default, group: "Mouse", location: "Underside"),
        // These slots have no dedicated buttons on the mouse body itself - they only respond when the 2-button panel is installed, and are reversed from panel label order (label 1 = slot 5, label 2 = slot 4).
        ButtonSlotDescriptor(slot: 5, friendlyName: "Panel Button 1", defaultKind: .mouseForward, group: "2-Button Panel"), ButtonSlotDescriptor(slot: 4, friendlyName: "Panel Button 2", defaultKind: .mouseBack, group: "2-Button Panel"),
        // Physical press validation on the 6-button panel (2.4 GHz receiver, firmware 0x00112100) confirmed labels 1-6 map straight to slots 80-85 and every slot accepts remaps. The panel's printed numbering wraps around its physical layout, so position-based reading can look reversed.
        ButtonSlotDescriptor(slot: 80, friendlyName: "Side Button 1", defaultKind: .keyboardSimple, group: "6-Button Panel"), ButtonSlotDescriptor(slot: 81, friendlyName: "Side Button 2", defaultKind: .keyboardSimple, group: "6-Button Panel"),
        ButtonSlotDescriptor(slot: 82, friendlyName: "Side Button 3", defaultKind: .keyboardSimple, group: "6-Button Panel"), ButtonSlotDescriptor(slot: 83, friendlyName: "Side Button 4", defaultKind: .keyboardSimple, group: "6-Button Panel"),
        ButtonSlotDescriptor(slot: 84, friendlyName: "Side Button 5", defaultKind: .keyboardSimple, group: "6-Button Panel"), ButtonSlotDescriptor(slot: 85, friendlyName: "Side Button 6", defaultKind: .keyboardSimple, group: "6-Button Panel"),
        // Physical press validation also confirmed 12-button panel labels 1-12 map straight to slots 64-75 and emit keyboard 1..9, 0, -, =.
        ButtonSlotDescriptor(slot: 64, friendlyName: "Side Button 1", defaultKind: .keyboardSimple, group: "12-Button Panel"), ButtonSlotDescriptor(slot: 65, friendlyName: "Side Button 2", defaultKind: .keyboardSimple, group: "12-Button Panel"),
        ButtonSlotDescriptor(slot: 66, friendlyName: "Side Button 3", defaultKind: .keyboardSimple, group: "12-Button Panel"), ButtonSlotDescriptor(slot: 67, friendlyName: "Side Button 4", defaultKind: .keyboardSimple, group: "12-Button Panel"),
        ButtonSlotDescriptor(slot: 68, friendlyName: "Side Button 5", defaultKind: .keyboardSimple, group: "12-Button Panel"), ButtonSlotDescriptor(slot: 69, friendlyName: "Side Button 6", defaultKind: .keyboardSimple, group: "12-Button Panel"),
        ButtonSlotDescriptor(slot: 70, friendlyName: "Side Button 7", defaultKind: .keyboardSimple, group: "12-Button Panel"), ButtonSlotDescriptor(slot: 71, friendlyName: "Side Button 8", defaultKind: .keyboardSimple, group: "12-Button Panel"),
        ButtonSlotDescriptor(slot: 72, friendlyName: "Side Button 9", defaultKind: .keyboardSimple, group: "12-Button Panel"), ButtonSlotDescriptor(slot: 73, friendlyName: "Side Button 10", defaultKind: .keyboardSimple, group: "12-Button Panel"),
        ButtonSlotDescriptor(slot: 74, friendlyName: "Side Button 11", defaultKind: .keyboardSimple, group: "12-Button Panel"), ButtonSlotDescriptor(slot: 75, friendlyName: "Side Button 12", defaultKind: .keyboardSimple, group: "12-Button Panel")
    ]

    public static let nagaProUSBWritableSlots: [Int] = [1, 2, 3, 4, 5, 9, 10, 11, 12, 14, 52, 53, 64, 65, 66, 67, 68, 69, 70, 71, 72, 73, 74, 75, 80, 81, 82, 83, 84, 85]

    // Every mappable Naga Pro slot is editable: the device's own inventory reports these 30 slots and
    // each one round-trips a write, including the DPI buttons (slots 11/12) and the underside profile
    // button (slot 14). The DPI buttons' factory blocks come from the unassigned banks.
    public static let nagaProUSBDocumentedReadOnlySlots: [DocumentedButtonSlot] = []

    public static let nagaProUSBLightingZones: [USBLightingZoneDescriptor] = [USBLightingZoneDescriptor(id: "scroll_wheel", label: "Scroll Wheel", ledIDs: [0x01]), USBLightingZoneDescriptor(id: "logo", label: "Logo", ledIDs: [0x04])]

    public static let nagaProUSB = DeviceProfile(
        id: .nagaPro, productName: "Naga Pro", transport: .usb, supportedProducts: [0x008F, 0x0090], usbTransactionID: 0x1F, buttonLayout: ButtonSlotLayout(visibleSlots: nagaProUSBButtonSlots, writableSlots: nagaProUSBWritableSlots, documentedSlots: nagaProUSBDocumentedReadOnlySlots),
        supportsAdvancedLightingEffects: false, supportedLightingEffects: [], usbLightingLEDIDs: [0x01, 0x04], usbLightingZones: nagaProUSBLightingZones, supportsLightingBrightnessControls: true, onboardProfileSupport: .mappedCore, onboardProfileCount: 5, isLocallyValidated: false)

    // Confirmed by capture: Naga Pro's Bluetooth GATT vendor service uses the identical function-block byte encoding as its USB path, unlike the Basilisk family, which remaps to vendor ID 0x068E over Bluetooth.
    public static let nagaProBluetooth = DeviceProfile(
        id: .nagaPro, productName: "Naga Pro", transport: .bluetooth, supportedProducts: [0x0092], buttonLayout: ButtonSlotLayout(visibleSlots: nagaProUSBButtonSlots, writableSlots: nagaProUSBWritableSlots, documentedSlots: nagaProUSBDocumentedReadOnlySlots), supportsAdvancedLightingEffects: false,
        supportedLightingEffects: [], usbLightingLEDIDs: [0x01, 0x04], usbLightingZones: nagaProUSBLightingZones, supportsLightingBrightnessControls: true, onboardProfileSupport: .mappedCore, onboardProfileCount: 5, isLocallyValidated: false)

    // MARK: - Razer Naga V2 Pro (wired 0x00A7, 2.4 GHz receiver 0x00A8)

    // Contributor-validated USB profile for the Naga V2 Pro wired cable and 2.4 GHz receiver.
    // The body and side panel slot table matches the Naga Pro family, with two differences: the
    // 6-button panel slots 80-85 all carry decoded keyboard defaults, and wheel tilt keeps the
    // Basilisk-family button IDs 0x68 / 0x69. Physical press validation confirmed that the
    // 12-button panel labels 1-12 map straight to slots 64-75 (keyboard 1..9, 0, -, =) and the
    // 6-button panel labels 1-6 to slots 80-85 (keyboard 1..6). Slot 14 is the remappable bottom
    // button and its factory block cycles onboard profiles. Lighting covers the palm logo
    // (LED 0x04) and the 12-button side panel (LED 0x05). Brightness writes use LED 0x00,
    // but reads must use the logo LED 0x04: reading LED 0x00 is rejected even while awake.
    // The 6- and 2-button plates have no lighting. The scroll-mode command is rejected
    // (status 0x05), so scroll-mode controls stay hidden. See
    // captures/usb/2026-10-07-naga-v2-pro-buttons/ and captures/ble/2026-10-07-naga-v2-pro-buttons/.
    public static let nagaV2ProUSBButtonSlots: [ButtonSlotDescriptor] = [
        ButtonSlotDescriptor(slot: 1, friendlyName: "Left Click", defaultKind: .leftClick, group: "Mouse"), ButtonSlotDescriptor(slot: 2, friendlyName: "Right Click", defaultKind: .rightClick, group: "Mouse"),
        ButtonSlotDescriptor(slot: 3, friendlyName: "Middle Click", defaultKind: .middleClick, group: "Mouse"), ButtonSlotDescriptor(slot: 9, friendlyName: "Scroll Up", defaultKind: .scrollUp, group: "Mouse"),
        ButtonSlotDescriptor(slot: 10, friendlyName: "Scroll Down", defaultKind: .scrollDown, group: "Mouse"), ButtonSlotDescriptor(slot: 52, friendlyName: "Wheel Tilt Left", defaultKind: .scrollLeft, group: "Mouse"),
        ButtonSlotDescriptor(slot: 53, friendlyName: "Wheel Tilt Right", defaultKind: .scrollRight, group: "Mouse"),
        // Bottom button: remappable in Synapse and over the vendor protocol. Its factory block
        // `07 01 04` cycles onboard profiles; Synapse rewrites the class-0x06 `06 01 06` form when
        // the button is remapped to DPI-stage cycling. Physical press validation staged a keyboard
        // remap on this slot and the bottom button typed it.
        ButtonSlotDescriptor(slot: 14, friendlyName: "Bottom Button", defaultKind: .default, group: "Mouse", location: "Underside"),
        // These slots have no dedicated buttons on the mouse body itself - they only respond when the 2-button panel is installed, and are reversed from panel label order (label 1 = slot 5, label 2 = slot 4).
        ButtonSlotDescriptor(slot: 5, friendlyName: "Panel Button 1", defaultKind: .mouseForward, group: "2-Button Panel"), ButtonSlotDescriptor(slot: 4, friendlyName: "Panel Button 2", defaultKind: .mouseBack, group: "2-Button Panel"),
        // Physical press validation on the receiver and Bluetooth confirmed that the 12-button
        // panel labels 1-12 map straight to slots 64-75 (keyboard 1..9, 0, -, =) and the 6-button
        // panel labels 1-6 map straight to slots 80-85 (keyboard 1..6). The printed numbering wraps
        // around the physical layout, so position-based reading can look reversed.
        ButtonSlotDescriptor(slot: 64, friendlyName: "Side Button 1", defaultKind: .keyboardSimple, group: "12-Button Panel"), ButtonSlotDescriptor(slot: 65, friendlyName: "Side Button 2", defaultKind: .keyboardSimple, group: "12-Button Panel"),
        ButtonSlotDescriptor(slot: 66, friendlyName: "Side Button 3", defaultKind: .keyboardSimple, group: "12-Button Panel"), ButtonSlotDescriptor(slot: 67, friendlyName: "Side Button 4", defaultKind: .keyboardSimple, group: "12-Button Panel"),
        ButtonSlotDescriptor(slot: 68, friendlyName: "Side Button 5", defaultKind: .keyboardSimple, group: "12-Button Panel"), ButtonSlotDescriptor(slot: 69, friendlyName: "Side Button 6", defaultKind: .keyboardSimple, group: "12-Button Panel"),
        ButtonSlotDescriptor(slot: 70, friendlyName: "Side Button 7", defaultKind: .keyboardSimple, group: "12-Button Panel"), ButtonSlotDescriptor(slot: 71, friendlyName: "Side Button 8", defaultKind: .keyboardSimple, group: "12-Button Panel"),
        ButtonSlotDescriptor(slot: 72, friendlyName: "Side Button 9", defaultKind: .keyboardSimple, group: "12-Button Panel"), ButtonSlotDescriptor(slot: 73, friendlyName: "Side Button 10", defaultKind: .keyboardSimple, group: "12-Button Panel"),
        ButtonSlotDescriptor(slot: 74, friendlyName: "Side Button 11", defaultKind: .keyboardSimple, group: "12-Button Panel"), ButtonSlotDescriptor(slot: 75, friendlyName: "Side Button 12", defaultKind: .keyboardSimple, group: "12-Button Panel"),
        ButtonSlotDescriptor(slot: 80, friendlyName: "Side Button 1", defaultKind: .keyboardSimple, group: "6-Button Panel"), ButtonSlotDescriptor(slot: 81, friendlyName: "Side Button 2", defaultKind: .keyboardSimple, group: "6-Button Panel"),
        ButtonSlotDescriptor(slot: 82, friendlyName: "Side Button 3", defaultKind: .keyboardSimple, group: "6-Button Panel"), ButtonSlotDescriptor(slot: 83, friendlyName: "Side Button 4", defaultKind: .keyboardSimple, group: "6-Button Panel"),
        ButtonSlotDescriptor(slot: 84, friendlyName: "Side Button 5", defaultKind: .keyboardSimple, group: "6-Button Panel"), ButtonSlotDescriptor(slot: 85, friendlyName: "Side Button 6", defaultKind: .keyboardSimple, group: "6-Button Panel")
    ]

    public static let nagaV2ProUSBWritableSlots: [Int] = [1, 2, 3, 4, 5, 9, 10, 14, 52, 53, 64, 65, 66, 67, 68, 69, 70, 71, 72, 73, 74, 75, 80, 81, 82, 83, 84, 85]

    public static let nagaV2ProUSBDocumentedReadOnlySlots: [DocumentedButtonSlot] = [
        DocumentedButtonSlot(
            descriptor: ButtonSlotDescriptor(slot: 96, friendlyName: "DPI Stage Down", defaultKind: .default), access: .protocolReadOnly,
            note: "Rear top button. The native class-0x06 block implements DPI-stage cycling and the slot accepts writes, but OpenSnek preserves the factory binding until a dedicated DPI-stage binding kind ships."),
        DocumentedButtonSlot(
            descriptor: ButtonSlotDescriptor(slot: 109, friendlyName: "DPI Stage Up", defaultKind: .default), access: .protocolReadOnly,
            note: "Forward top button. The native class-0x12 block implements DPI-stage cycling and the slot accepts writes, but OpenSnek preserves the factory binding until a dedicated DPI-stage binding kind ships.")
    ]

    public static let nagaV2ProUSBLightingEffects: [LightingEffectKind] = [.off, .staticColor, .spectrum, .wave, .reactive, .pulseRandom, .pulseSingle, .pulseDual]

    public static let nagaV2ProUSBLightingZones: [USBLightingZoneDescriptor] = [USBLightingZoneDescriptor(id: "logo", label: "Logo", ledIDs: [0x04]), USBLightingZoneDescriptor(id: "side_panel", label: "Side Panel", ledIDs: [0x05])]

    public static let nagaV2ProUSB = DeviceProfile(
        id: .nagaV2Pro, productName: "Naga V2 Pro", transport: .usb, supportedProducts: [0x00A7, 0x00A8], usbTransactionID: 0x1F, buttonLayout: ButtonSlotLayout(visibleSlots: nagaV2ProUSBButtonSlots, writableSlots: nagaV2ProUSBWritableSlots, documentedSlots: nagaV2ProUSBDocumentedReadOnlySlots),
        supportsAdvancedLightingEffects: true, supportedLightingEffects: nagaV2ProUSBLightingEffects, usbLightingLEDIDs: [0x04, 0x05], usbLightingZones: nagaV2ProUSBLightingZones, softwareLightingFrameLayout: .nagaV2ProUSB, supportedSoftwareLightingPresets: SoftwareLightingPresetID.animatedPresets,
        supportsLightingBrightnessControls: true, onboardProfileSupport: .mappedCore, onboardProfileCount: 5, usbBrightnessLEDIDs: [0x00], usbBrightnessReadLEDIDs: [0x04], isLocallyValidated: false)

    // Contributor-validated Bluetooth profile for the Naga V2 Pro (vendor 0x068E, product 0x00A9).
    // The vendor GATT service exposes the same button, DPI, battery, and lighting surface as the
    // 2.4 GHz receiver. Button reads return the current and previous function blocks interleaved;
    // wheel tilt keeps the Basilisk-family IDs 0x68/0x69. Static lighting covers the logo (0x04)
    // and the 12-button side panel (0x05). Battery comes from the vendor keys 05 81 / 05 80, not
    // the standard HID battery characteristic, which reports a stale 100%. Onboard profile CRUD
    // stays on the USB profile: Bluetooth profile create/delete writes are not validated yet, and
    // leaving mapped CRUD off also keeps battery/lighting generic polling enabled. See
    // captures/ble/2026-10-07-naga-v2-pro-buttons/.
    public static let nagaV2ProBluetooth = DeviceProfile(
        id: .nagaV2Pro, productName: "Naga V2 Pro", transport: .bluetooth, supportedProducts: [0x00A9], buttonLayout: ButtonSlotLayout(visibleSlots: nagaV2ProUSBButtonSlots, writableSlots: nagaV2ProUSBWritableSlots, documentedSlots: nagaV2ProUSBDocumentedReadOnlySlots),
        supportsAdvancedLightingEffects: false, supportedLightingEffects: [.staticColor], usbLightingLEDIDs: [0x04, 0x05], usbLightingZones: nagaV2ProUSBLightingZones, supportsLightingBrightnessControls: true, isLocallyValidated: false)

    // MARK: - Razer Naga V2 HyperSpeed (2.4 GHz receiver 0x00B4)

    // Contributor-mapped USB profile for the Naga V2 HyperSpeed receiver. Unlike the Naga V2 Pro, the
    // mouse has a fixed 12-button side panel, no lighting (class 0x0F reads are rejected), an AA
    // battery (the 0x07:0x84 charging read is rejected), and no onboard profile metadata (0x05:0x84
    // read fails). The firmware button inventory reports 21 slots: 1, 2, 3, 9, 10, 11, 12, 52, 53
    // and 64-75. Every read-back factory block matches the Naga family native blocks: side buttons
    // `02 01 00 <key>` (keyboard 1..9, 0, -, =), wheel tilt `0e 01 68/69 00 14`. Slots 11/12 are the
    // top DPI buttons (factory `06 01 01` / `06 01 02`), writable with Default restore.
    // Side-button writes sent with the generic transaction ID 0x1F are stored but only take
    // effect after a power cycle. Sent with the slot's own transaction ID (the table Synapse
    // uses), they apply live; this was physically confirmed on slot 64 (ID 0x07).
    // See captures/usb/2026-12-07-naga-v2-hyperspeed/.
    public static let nagaV2HyperspeedUSBButtonSlots: [ButtonSlotDescriptor] = [
        ButtonSlotDescriptor(slot: 1, friendlyName: "Left Click", defaultKind: .leftClick, group: "Mouse"), ButtonSlotDescriptor(slot: 2, friendlyName: "Right Click", defaultKind: .rightClick, group: "Mouse"),
        ButtonSlotDescriptor(slot: 3, friendlyName: "Middle Click", defaultKind: .middleClick, group: "Mouse"), ButtonSlotDescriptor(slot: 9, friendlyName: "Scroll Up", defaultKind: .scrollUp, group: "Mouse"),
        ButtonSlotDescriptor(slot: 10, friendlyName: "Scroll Down", defaultKind: .scrollDown, group: "Mouse"), ButtonSlotDescriptor(slot: 52, friendlyName: "Wheel Tilt Left", defaultKind: .scrollLeft, group: "Mouse"),
        ButtonSlotDescriptor(slot: 53, friendlyName: "Wheel Tilt Right", defaultKind: .scrollRight, group: "Mouse"),
        // Top DPI buttons. Factory blocks read on the receiver: slot 11 `06 01 01`, slot 12 `06 01 02`.
        // Pressing the front button raised the active stage and the rear button lowered it; a key
        // bound to slot 11 typed from the front button, so slot 11 = front and slot 12 = rear.
        // A key written to slot 11 with transaction ID 0x1F was emitted live.
        ButtonSlotDescriptor(slot: 11, friendlyName: "DPI Up", defaultKind: .default, group: "Mouse", location: "Top"), ButtonSlotDescriptor(slot: 12, friendlyName: "DPI Down", defaultKind: .default, group: "Mouse", location: "Top"),
        ButtonSlotDescriptor(slot: 64, friendlyName: "Side Button 1", defaultKind: .keyboardSimple, group: "Side Panel"), ButtonSlotDescriptor(slot: 65, friendlyName: "Side Button 2", defaultKind: .keyboardSimple, group: "Side Panel"),
        ButtonSlotDescriptor(slot: 66, friendlyName: "Side Button 3", defaultKind: .keyboardSimple, group: "Side Panel"), ButtonSlotDescriptor(slot: 67, friendlyName: "Side Button 4", defaultKind: .keyboardSimple, group: "Side Panel"),
        ButtonSlotDescriptor(slot: 68, friendlyName: "Side Button 5", defaultKind: .keyboardSimple, group: "Side Panel"), ButtonSlotDescriptor(slot: 69, friendlyName: "Side Button 6", defaultKind: .keyboardSimple, group: "Side Panel"),
        ButtonSlotDescriptor(slot: 70, friendlyName: "Side Button 7", defaultKind: .keyboardSimple, group: "Side Panel"), ButtonSlotDescriptor(slot: 71, friendlyName: "Side Button 8", defaultKind: .keyboardSimple, group: "Side Panel"),
        ButtonSlotDescriptor(slot: 72, friendlyName: "Side Button 9", defaultKind: .keyboardSimple, group: "Side Panel"), ButtonSlotDescriptor(slot: 73, friendlyName: "Side Button 10", defaultKind: .keyboardSimple, group: "Side Panel"),
        ButtonSlotDescriptor(slot: 74, friendlyName: "Side Button 11", defaultKind: .keyboardSimple, group: "Side Panel"), ButtonSlotDescriptor(slot: 75, friendlyName: "Side Button 12", defaultKind: .keyboardSimple, group: "Side Panel")
    ]

    public static let nagaV2HyperspeedUSBWritableSlots: [Int] = [1, 2, 3, 9, 10, 11, 12, 52, 53, 64, 65, 66, 67, 68, 69, 70, 71, 72, 73, 74, 75]

    public static let nagaV2HyperspeedUSBDocumentedReadOnlySlots: [DocumentedButtonSlot] = []

    public static let nagaV2HyperspeedUSB = DeviceProfile(
        id: .nagaV2Hyperspeed, productName: "Naga V2 HyperSpeed", transport: .usb, supportedProducts: [0x00B4], usbTransactionID: 0x1F,
        buttonLayout: ButtonSlotLayout(visibleSlots: nagaV2HyperspeedUSBButtonSlots, writableSlots: nagaV2HyperspeedUSBWritableSlots, documentedSlots: nagaV2HyperspeedUSBDocumentedReadOnlySlots), supportsAdvancedLightingEffects: false, supportedLightingEffects: [], supportsLightingStateReads: false,
        isLocallyValidated: false, usbButtonWriteTransactionIDs: nagaV2HyperspeedUSBSideButtonTransactionIDs)

    // Bluetooth profile (vendor 0x068E, product 0x00B5, name "Naga V2 HS"). The vendor GATT service
    // answers firmware 1.1, battery (05 80 / 05 81, byte-scaled; status reads 01 on an AA cell), DPI
    // (0B 84 01 00 live table, kept separate from the receiver's table) and a single profile. Button
    // reads answer only on the hardware-active target 0 (08 84 00 <slot>) and show the same button
    // memory as the receiver. Lighting keys are rejected. See captures/ble/2026-12-07-naga-v2-hyperspeed/.
    public static let nagaV2HyperspeedBluetooth = DeviceProfile(
        id: .nagaV2Hyperspeed, productName: "Naga V2 HyperSpeed", transport: .bluetooth, supportedProducts: [0x00B5],
        buttonLayout: ButtonSlotLayout(visibleSlots: nagaV2HyperspeedUSBButtonSlots, writableSlots: nagaV2HyperspeedUSBWritableSlots, documentedSlots: nagaV2HyperspeedUSBDocumentedReadOnlySlots), supportsAdvancedLightingEffects: false, supportedLightingEffects: [], supportsLightingStateReads: false,
        isLocallyValidated: false)

    /// Side-button transaction IDs, from Synapse's captured allocation (not arithmetic).
    public static let nagaV2HyperspeedUSBSideButtonTransactionIDs: [Int: UInt8] = [64: 0x07, 65: 0x1C, 66: 0x1D, 67: 0x1E, 68: 0x00, 69: 0x01, 70: 0x02, 71: 0x03, 72: 0x08, 73: 0x04, 74: 0x05, 75: 0x06]

    // MARK: - Razer Naga V3 Pro (wired 0x00E7, 2.4 GHz receiver 0x00E8)

    // Contributor-validated USB profile for the Naga V3 Pro's wired and 2.4 GHz connections. The body carries
    // eleven buttons around a swappable side plate: left/right/middle click, scroll up/down, wheel
    // tilt, two index-finger buttons, a pinky button, and the two scroll-wheel buttons. Razer's
    // 23 / 17 / 13 programmable-button counts match the model exactly (23 - 12 = 17 - 6 = 13 - 2 = 11
    // body buttons), and the device's own mappable-button inventory (`02:84`, 33 slots) lists
    // precisely these plus the plate slots, so the slot table below is cross-checked against the
    // firmware rather than inferred. Physical press validation on the owner's unit: slot 11 = front
    // index button, 12 = rear index button, 57 = pinky button, 106 = front scroll-wheel button,
    // 128 = rear scroll-wheel button, 14 = underside profile button. The front scroll-wheel button
    // ships the class-0x12 action that cycles the wheel's tactile / free-spin / smart-reel modes, so
    // remapping it replaces that cycle and Default restores it. The rear scroll-wheel button ships
    // the class-0x00 no-action form and does nothing by default, but is remappable like any other
    // slot. The wheel mode itself has no identified command pair: the device rejects the scroll-mode
    // pair (02:94 returns status 0x05). Onboard profile metadata reads (05:88) are rejected with
    // status 0x03 on every offset, so DPI, lighting, and button edits go through the live keys
    // instead of the stored-profile transaction.
    // See captures/usb/2026-10-17-naga-v3-pro/.
    public static let nagaV3ProUSBButtonSlots: [ButtonSlotDescriptor] = [
        ButtonSlotDescriptor(slot: 1, friendlyName: "Left Click", defaultKind: .leftClick, group: "Mouse"), ButtonSlotDescriptor(slot: 2, friendlyName: "Right Click", defaultKind: .rightClick, group: "Mouse"),
        ButtonSlotDescriptor(slot: 3, friendlyName: "Middle Click", defaultKind: .middleClick, group: "Mouse"), ButtonSlotDescriptor(slot: 9, friendlyName: "Scroll Up", defaultKind: .scrollUp, group: "Mouse"),
        ButtonSlotDescriptor(slot: 10, friendlyName: "Scroll Down", defaultKind: .scrollDown, group: "Mouse"),
        // The index-finger and scroll-wheel buttons ship vendor-specific actions (DPI and the wheel
        // mode cycle), so they have no semantic default binding and keep their factory blocks.
        // Use physical positions rather than factory actions so paired buttons remain identifiable after remapping.
        ButtonSlotDescriptor(slot: 11, friendlyName: "Index Button (front)", defaultKind: .default, group: "Mouse"), ButtonSlotDescriptor(slot: 12, friendlyName: "Index Button (rear)", defaultKind: .default, group: "Mouse"),
        ButtonSlotDescriptor(slot: 52, friendlyName: "Wheel Tilt Left", defaultKind: .scrollLeft, group: "Mouse"), ButtonSlotDescriptor(slot: 53, friendlyName: "Wheel Tilt Right", defaultKind: .scrollRight, group: "Mouse"),
        ButtonSlotDescriptor(slot: 57, friendlyName: "Pinky Button", defaultKind: .default, group: "Mouse", location: "Pinky"), ButtonSlotDescriptor(slot: 106, friendlyName: "Scroll Button (front)", defaultKind: .default, group: "Mouse", location: "Wheel"),
        ButtonSlotDescriptor(slot: 128, friendlyName: "Scroll Button (rear)", defaultKind: .default, group: "Mouse", location: "Wheel"), ButtonSlotDescriptor(slot: 14, friendlyName: "Profile Button", defaultKind: .default, group: "Mouse", location: "Underside"),
        // Only one plate is physically installed at a time; the firmware still answers for every
        // plate's slots. The unnumbered 2-button plate uses positions; numbered plates retain their labels.
        ButtonSlotDescriptor(slot: 5, friendlyName: "Panel Button (front)", defaultKind: .mouseForward, group: "2-Button Panel"), ButtonSlotDescriptor(slot: 4, friendlyName: "Panel Button (rear)", defaultKind: .mouseBack, group: "2-Button Panel"),
        ButtonSlotDescriptor(slot: 80, friendlyName: "Side Button 1", defaultKind: .keyboardSimple, group: "6-Button Panel"), ButtonSlotDescriptor(slot: 81, friendlyName: "Side Button 2", defaultKind: .keyboardSimple, group: "6-Button Panel"),
        ButtonSlotDescriptor(slot: 82, friendlyName: "Side Button 3", defaultKind: .keyboardSimple, group: "6-Button Panel"), ButtonSlotDescriptor(slot: 83, friendlyName: "Side Button 4", defaultKind: .keyboardSimple, group: "6-Button Panel"),
        ButtonSlotDescriptor(slot: 84, friendlyName: "Side Button 5", defaultKind: .keyboardSimple, group: "6-Button Panel"), ButtonSlotDescriptor(slot: 85, friendlyName: "Side Button 6", defaultKind: .keyboardSimple, group: "6-Button Panel"),
        ButtonSlotDescriptor(slot: 64, friendlyName: "Side Button 1", defaultKind: .keyboardSimple, group: "12-Button Panel"), ButtonSlotDescriptor(slot: 65, friendlyName: "Side Button 2", defaultKind: .keyboardSimple, group: "12-Button Panel"),
        ButtonSlotDescriptor(slot: 66, friendlyName: "Side Button 3", defaultKind: .keyboardSimple, group: "12-Button Panel"), ButtonSlotDescriptor(slot: 67, friendlyName: "Side Button 4", defaultKind: .keyboardSimple, group: "12-Button Panel"),
        ButtonSlotDescriptor(slot: 68, friendlyName: "Side Button 5", defaultKind: .keyboardSimple, group: "12-Button Panel"), ButtonSlotDescriptor(slot: 69, friendlyName: "Side Button 6", defaultKind: .keyboardSimple, group: "12-Button Panel"),
        ButtonSlotDescriptor(slot: 70, friendlyName: "Side Button 7", defaultKind: .keyboardSimple, group: "12-Button Panel"), ButtonSlotDescriptor(slot: 71, friendlyName: "Side Button 8", defaultKind: .keyboardSimple, group: "12-Button Panel"),
        ButtonSlotDescriptor(slot: 72, friendlyName: "Side Button 9", defaultKind: .keyboardSimple, group: "12-Button Panel"), ButtonSlotDescriptor(slot: 73, friendlyName: "Side Button 10", defaultKind: .keyboardSimple, group: "12-Button Panel"),
        ButtonSlotDescriptor(slot: 74, friendlyName: "Side Button 11", defaultKind: .keyboardSimple, group: "12-Button Panel"), ButtonSlotDescriptor(slot: 75, friendlyName: "Side Button 12", defaultKind: .keyboardSimple, group: "12-Button Panel")
    ]

    public static let nagaV3ProUSBWritableSlots: [Int] = nagaV3ProUSBButtonSlots.map(\.slot)

    public static let nagaV3ProUSBLightingEffects: [LightingEffectKind] = [.off, .staticColor, .spectrum, .wave, .reactive, .pulseRandom, .pulseSingle, .pulseDual]

    // Razer lists the lighting as "Logo, Scroll Wheel and 12 button side plate". Per-zone static and
    // effect writes plus brightness read/write were validated on every LED; the wheel, logo, and
    // plate zones were visually confirmed. The 6- and 2-button side plates have no lighting at all
    // (reported by the plate owner), so LED 0x05 only ever lights the 12-button plate; the device
    // does not report which plate is fitted, so the zone stays exposed for every plate.
    // See captures/usb/2026-10-17-naga-v3-pro/.
    public static let nagaV3ProUSBLightingZones: [USBLightingZoneDescriptor] = [
        USBLightingZoneDescriptor(id: "scroll_wheel", label: "Scroll Wheel", ledIDs: [0x01]), USBLightingZoneDescriptor(id: "logo", label: "Logo", ledIDs: [0x04]), USBLightingZoneDescriptor(id: "side_panel", label: "Side Panel", ledIDs: [0x05])
    ]

    public static let nagaV3ProUSB = DeviceProfile(
        id: .nagaV3Pro, productName: "Naga V3 Pro", transport: .usb, supportedProducts: [0x00E7, 0x00E8], usbTransactionID: 0x1F, buttonLayout: ButtonSlotLayout(visibleSlots: nagaV3ProUSBButtonSlots, writableSlots: nagaV3ProUSBWritableSlots), supportsAdvancedLightingEffects: true,
        supportedLightingEffects: nagaV3ProUSBLightingEffects, usbLightingLEDIDs: [0x01, 0x04, 0x05], usbLightingZones: nagaV3ProUSBLightingZones, supportsIndependentXYDPI: true, supportsLightingBrightnessControls: true, onboardProfileSupport: .unavailable, onboardProfileCount: 1,
        isLocallyValidated: false)

    // Contributor-validated BLE identity and live vendor keys: three-zone effects/color/brightness,
    // five X/Y DPI stages, power timeout, and interleaved Naga button function blocks.
    // No Bluetooth poll-rate or profile CRUD support is claimed. See the 2026-10-18 BLE capture.
    public static let nagaV3ProBluetooth = DeviceProfile(
        id: .nagaV3Pro, productName: "Naga V3 Pro", transport: .bluetooth, supportedProducts: [0x00E9], buttonLayout: ButtonSlotLayout(visibleSlots: nagaV3ProUSBButtonSlots, writableSlots: nagaV3ProUSBWritableSlots), supportsAdvancedLightingEffects: true,
        supportedLightingEffects: nagaV3ProUSBLightingEffects, usbLightingLEDIDs: [0x01, 0x04, 0x05], usbLightingZones: nagaV3ProUSBLightingZones, supportsIndependentXYDPI: true, supportsLightingBrightnessControls: true, supportsPollRateControls: false, isLocallyValidated: false)

    // MARK: - Razer Basilisk (2017, 0x0064)

    // OpenRazer-backed USB profile (razermouse_driver.c): extended-matrix lighting on
    // logo (0x04) + scroll wheel (0x01), 16,000 DPI ceiling, no wave effect.
    // Contributor hardware validation confirmed DPI (scalar + independent X/Y + a live
    // 5-stage table), poll-rate reads, and all listed lighting effects with transaction
    // 0x1F (OpenRazer uses 0x3F; hardware answers both). Button remap and onboard
    // profiles are not mapped yet, so those controls stay hidden.
    public static let basiliskUSBLightingEffects: [LightingEffectKind] = [.off, .staticColor, .spectrum, .reactive, .pulseRandom, .pulseSingle, .pulseDual]

    public static let basiliskUSBLightingZones: [USBLightingZoneDescriptor] = [USBLightingZoneDescriptor(id: "scroll_wheel", label: "Scroll Wheel", ledIDs: [0x01]), USBLightingZoneDescriptor(id: "logo", label: "Logo", ledIDs: [0x04])]

    public static let basiliskUSB = DeviceProfile(
        id: .basilisk, productName: "Basilisk", transport: .usb, supportedProducts: [0x0064], usbTransactionID: 0x1F, buttonLayout: ButtonSlotLayout(visibleSlots: ButtonSlotDescriptor.defaults, writableSlots: []), supportsAdvancedLightingEffects: true,
        supportedLightingEffects: basiliskUSBLightingEffects, usbLightingLEDIDs: [0x01, 0x04], usbLightingZones: basiliskUSBLightingZones, supportsIndependentXYDPI: true, supportsLightingBrightnessControls: true, supportsPowerManagementControls: false, supportsButtonRemapControls: false,
        isLocallyValidated: false)

    // MARK: - Razer Basilisk X HyperSpeed (2.4 GHz receiver, 0x0083)

    // Contributor-validated receiver profile. Ships OpenRazer's transaction 0xFF, which answered
    // every command. The mouse has no lighting hardware, an AA battery without charging telemetry,
    // and a 16,000 DPI ceiling. Its slots match the firmware's own `02:84` button inventory.
    // See captures/usb/2026-12-29-basilisk-x-hyperspeed/.
    public static let basiliskXHyperspeedUSBButtonSlots: [ButtonSlotDescriptor] = basiliskV3XButtonSlots

    public static let basiliskXHyperspeedUSB = DeviceProfile(
        id: .basiliskXHyperspeed, productName: "Basilisk X HyperSpeed", transport: .usb, supportedProducts: [0x0083], usbTransactionID: 0xFF, buttonLayout: ButtonSlotLayout(visibleSlots: basiliskXHyperspeedUSBButtonSlots, writableSlots: basiliskXHyperspeedUSBButtonSlots.map(\.slot)),
        supportsAdvancedLightingEffects: false, supportedLightingEffects: [], supportsLightingStateReads: false, onboardProfileSupport: .unavailable, onboardProfileCount: 1, isLocallyValidated: false)

    // MARK: - Razer Lancehead Tournament Edition (wired, 0x0060)

    // OpenRazer-backed USB profile: extended-matrix lighting on logo (0x04), scroll
    // wheel (0x01), and the left (0x11) / right (0x10) side strips, 16,000 DPI ceiling,
    // wave supported. Contributor hardware validation confirmed DPI (scalar +
    // independent X/Y + a live 5-stage table read without OpenRazer's 0xFF stage
    // transaction quirk), poll-rate reads, and all listed lighting effects with
    // transaction 0x1F. Button remap is not mapped yet.
    public static let lanceheadTEUSBLightingEffects: [LightingEffectKind] = [.off, .staticColor, .spectrum, .wave, .reactive, .pulseRandom, .pulseSingle, .pulseDual]

    public static let lanceheadTEUSBLightingZones: [USBLightingZoneDescriptor] = [
        USBLightingZoneDescriptor(id: "scroll_wheel", label: "Scroll Wheel", ledIDs: [0x01]), USBLightingZoneDescriptor(id: "logo", label: "Logo", ledIDs: [0x04]), USBLightingZoneDescriptor(id: "left_side", label: "Left Side", ledIDs: [0x11]),
        USBLightingZoneDescriptor(id: "right_side", label: "Right Side", ledIDs: [0x10])
    ]

    public static let lanceheadTEUSB = DeviceProfile(
        id: .lanceheadTournamentEdition, productName: "Lancehead Tournament Edition", transport: .usb, supportedProducts: [0x0060], usbTransactionID: 0x1F, buttonLayout: ButtonSlotLayout(visibleSlots: ButtonSlotDescriptor.defaults, writableSlots: []), supportsAdvancedLightingEffects: true,
        supportedLightingEffects: lanceheadTEUSBLightingEffects, usbLightingLEDIDs: [0x01, 0x04, 0x11, 0x10], usbLightingZones: lanceheadTEUSBLightingZones, supportsIndependentXYDPI: true, supportsLightingBrightnessControls: true, supportsPowerManagementControls: false,
        supportsButtonRemapControls: false, isLocallyValidated: false)

    // MARK: - Razer Huntsman Mini (keyboard, 0x0257)

    // OpenRazer-backed USB profile (razerkbd_driver.c): extended-matrix lighting on the
    // backlight LED (0x05). Contributor hardware validation confirmed brightness and
    // all listed effects with transaction 0x1F, and that the keyboard rejects poll-rate
    // reads (status 0x05). No DPI hardware and no mapped key remap, so only lighting is
    // exposed.
    public static let huntsmanMiniUSBLightingEffects: [LightingEffectKind] = [.off, .staticColor, .spectrum, .wave, .reactive, .pulseRandom, .pulseSingle, .pulseDual]

    public static let huntsmanMiniUSBLightingZones: [USBLightingZoneDescriptor] = [USBLightingZoneDescriptor(id: "backlight", label: "Backlight", ledIDs: [0x05])]

    public static let huntsmanMiniUSB = DeviceProfile(
        id: .huntsmanMini, productName: "Huntsman Mini", transport: .usb, supportedProducts: [0x0257], usbTransactionID: 0x1F, buttonLayout: ButtonSlotLayout(visibleSlots: [], writableSlots: []), supportsAdvancedLightingEffects: true, supportedLightingEffects: huntsmanMiniUSBLightingEffects,
        usbLightingLEDIDs: [0x05], usbLightingZones: huntsmanMiniUSBLightingZones, supportsLightingBrightnessControls: true, formFactor: .keyboard, supportsDPIControls: false, supportsPollRateControls: false, supportsPowerManagementControls: false, supportsButtonRemapControls: false,
        isLocallyValidated: false)

    // MARK: - Razer Ornata V2 (keyboard, 0x025D)

    // Contributor-validated USB profile: extended-matrix lighting on the backlight LED (0x05)
    // with transaction 0x1F, the same path as the Huntsman Mini. Key remap has no mapped
    // protocol, so only lighting is exposed. See captures/usb/2026-12-29-ornata-v2/.
    public static let ornataV2USBLightingEffects: [LightingEffectKind] = [.off, .staticColor, .spectrum, .wave, .reactive, .pulseRandom, .pulseSingle, .pulseDual]

    public static let ornataV2USBLightingZones: [USBLightingZoneDescriptor] = [USBLightingZoneDescriptor(id: "backlight", label: "Backlight", ledIDs: [0x05])]

    public static let ornataV2USB = DeviceProfile(
        id: .ornataV2, productName: "Ornata V2", transport: .usb, supportedProducts: [0x025D], usbTransactionID: 0x1F, buttonLayout: ButtonSlotLayout(visibleSlots: [], writableSlots: []), supportsAdvancedLightingEffects: true, supportedLightingEffects: ornataV2USBLightingEffects,
        usbLightingLEDIDs: [0x05], usbLightingZones: ornataV2USBLightingZones, supportsLightingBrightnessControls: true, formFactor: .keyboard, supportsDPIControls: false, supportsPollRateControls: false, supportsPowerManagementControls: false, supportsButtonRemapControls: false,
        isLocallyValidated: false)

    // MARK: - Razer Tartarus Pro (keypad, 0x0244)

    // OpenRazer-backed USB profile: extended-matrix lighting on the backlight LED
    // (0x05) with transaction 0x1F. Brightness keeps OpenRazer's ZERO_LED addressing
    // (LED 0x00); contributor hardware validation showed 0x00 and 0x05 alias the same
    // brightness register, and confirmed all listed effects (including breathing with
    // 0x1F, without OpenRazer's 0x3F breath quirk). OpenRazer deliberately never
    // switches this device into driver mode; OpenSnek likewise only reads device mode.
    // Analog actuation and key remap have no public protocol, so only lighting is
    // exposed.
    public static let tartarusProUSBLightingEffects: [LightingEffectKind] = [.off, .staticColor, .spectrum, .wave, .reactive, .pulseRandom, .pulseSingle, .pulseDual]

    public static let tartarusProUSBLightingZones: [USBLightingZoneDescriptor] = [USBLightingZoneDescriptor(id: "backlight", label: "Backlight", ledIDs: [0x05])]

    public static let tartarusProUSB = DeviceProfile(
        id: .tartarusPro, productName: "Tartarus Pro", transport: .usb, supportedProducts: [0x0244], usbTransactionID: 0x1F, buttonLayout: ButtonSlotLayout(visibleSlots: [], writableSlots: []), supportsAdvancedLightingEffects: true, supportedLightingEffects: tartarusProUSBLightingEffects,
        usbLightingLEDIDs: [0x05], usbLightingZones: tartarusProUSBLightingZones, supportsLightingBrightnessControls: true, formFactor: .keypad, supportsDPIControls: false, supportsPollRateControls: false, supportsPowerManagementControls: false, supportsButtonRemapControls: false,
        usbBrightnessLEDIDs: [0x00], isLocallyValidated: false)

    // MARK: - Razer Mouse Dock (accessory, 0x007E)

    // OpenRazer-backed lighting accessory (razeraccessory_driver.c): extended-matrix effects
    // on the single logo LED (0x00) plus brightness on 0x0F:0x04. Contributor hardware
    // validation confirmed static color, spectrum, and brightness writes with transaction
    // 0x1F; the dock does not answer the effect-state (0x0F:0x82) or brightness (0x0F:0x84)
    // reads, so effect state and brightness report unavailable after reconnect. OpenRazer
    // lists static, spectrum, breathing, and custom effects for this dock but no wave or
    // reactive effects, so only the supported subset is exposed.
    public static let mouseDockUSBLightingEffects: [LightingEffectKind] = [.off, .staticColor, .spectrum, .pulseRandom, .pulseSingle, .pulseDual]

    public static let mouseDockUSBLightingZones: [USBLightingZoneDescriptor] = [USBLightingZoneDescriptor(id: "logo", label: "Logo", ledIDs: [0x00])]

    public static let mouseDockUSB = DeviceProfile(
        id: .mouseDock, productName: "Mouse Dock", transport: .usb, supportedProducts: [0x007E], usbTransactionID: 0x1F, buttonLayout: ButtonSlotLayout(visibleSlots: [], writableSlots: []), supportsAdvancedLightingEffects: true, supportedLightingEffects: mouseDockUSBLightingEffects,
        usbLightingLEDIDs: [0x00], usbLightingZones: mouseDockUSBLightingZones, softwareLightingFrameLayout: .mouseDockUSB, supportedSoftwareLightingPresets: SoftwareLightingPresetID.batteryMeterAndAnimatedPresets, supportsLightingBrightnessControls: true, supportsLightingStateReads: false,
        formFactor: .accessory, supportsDPIControls: false, supportsPollRateControls: false, supportsPowerManagementControls: false, supportsButtonRemapControls: false, usbBrightnessLEDIDs: [0x00], isLocallyValidated: false)

    // MARK: - Razer Mouse Dock Pro (accessory, 0x00A4)

    // Contributor-validated single-zone lighting accessory. Unlike the original Mouse Dock, the
    // Mouse Dock Pro answers only transaction ID 0xFF: every request sent with 0x1F or 0x3F returns
    // status 0x04. Effects and brightness writes are addressed through LED 0x00 (OpenRazer's
    // ZERO_LED) and LED 0x01..0x08 are rejected. Brightness *reads* are the exception: 0F:84 always
    // reports 00 at LED 0x00 but tracks the written value at LED 0x0F, so the profile splits the
    // read address from the write address the same way the Naga V2 Pro does. The 0F:82 effect-state
    // read echoes LED 0x0F regardless of the requested LED, so callers must associate responses by
    // the requested LED instead of that echo. Static red and a wave effect were visually confirmed
    // on the owner's dock, and a breathing effect was visually confirmed separately. A 1x8 row
    // write (0F:03) is ACKed, but per-cell rendering is not mapped yet, so the dock ships without a
    // software-lighting frame layout. See captures/usb/2026-10-17-mouse-dock-pro/.
    public static let mouseDockProUSBLightingEffects: [LightingEffectKind] = [.off, .staticColor, .wave, .spectrum, .pulseRandom, .pulseSingle, .pulseDual]

    public static let mouseDockProUSBLightingZones: [USBLightingZoneDescriptor] = [USBLightingZoneDescriptor(id: "logo", label: "Logo", ledIDs: [0x00])]

    /// Brightness reads live at a different LED than writes on the Mouse Dock Pro.
    private static let mouseDockProUSBBrightnessReadLEDIDs: [UInt8] = [0x0F]

    public static let mouseDockProUSB = DeviceProfile(
        id: .mouseDockPro, productName: "Mouse Dock Pro", transport: .usb, supportedProducts: [0x00A4], usbTransactionID: 0xFF, buttonLayout: ButtonSlotLayout(visibleSlots: [], writableSlots: []), supportsAdvancedLightingEffects: true, supportedLightingEffects: mouseDockProUSBLightingEffects,
        usbLightingLEDIDs: [0x00], usbLightingZones: mouseDockProUSBLightingZones, supportsLightingBrightnessControls: true, formFactor: .accessory, supportsDPIControls: false, supportsPollRateControls: false, supportsPowerManagementControls: false, supportsButtonRemapControls: false,
        usbBrightnessLEDIDs: [0x00], usbBrightnessReadLEDIDs: mouseDockProUSBBrightnessReadLEDIDs, isLocallyValidated: false)

    public static let all: [DeviceProfile] = [
        basiliskV3XUSB, basiliskV3USB, basiliskV3ProUSB, basiliskV335KUSB, basiliskV3Pro35KPhantomGreenUSB, basiliskV3XBluetooth, basiliskV3ProBluetooth, basiliskV3Pro35KPhantomGreenBluetooth, orochiV2Bluetooth, nagaProUSB, nagaProBluetooth, nagaV2ProUSB, nagaV2ProBluetooth, nagaV2HyperspeedUSB,
        nagaV2HyperspeedBluetooth, nagaV3ProUSB, nagaV3ProBluetooth, basiliskV4HyperspeedBluetooth, basiliskV4HyperspeedUSB, basiliskV4HyperspeedWiredUSB, basiliskMobileBluetooth, basiliskMobileUSB, basiliskUSB, basiliskXHyperspeedUSB, lanceheadTEUSB, huntsmanMiniUSB, ornataV2USB, tartarusProUSB,
        mouseDockUSB, mouseDockProUSB
    ]

    public static func resolve(vendorID: Int, productID: Int, transport: DeviceTransportKind) -> DeviceProfile? { all.first(where: { $0.matches(vendorID: vendorID, productID: productID, transport: transport) }) }

    public static func resolveBluetoothFallback(name: String?) -> DeviceProfile? {
        // The most specific match wins so "BSKV3P 35K" is not claimed by "Basilisk V3 Pro"; ties keep `all` order.
        let ranked = all.filter { $0.transport == .bluetooth }.compactMap { profile in BluetoothNameMatcher.matchRank(name, profile.productName).map { (profile, $0) } }
        return ranked.max(by: { $0.1 < $1.1 })?.0
    }

    public static func maximumDPI(for profileID: DeviceProfileID?) -> Int {
        switch profileID {
        case .basiliskV4Hyperspeed, .basiliskV4HyperspeedWired: return 33_000
        case .basiliskV3XHyperspeed: return 18_000
        // Focus X 18K optical sensor.
        case .basiliskMobile: return 18_000
        case .basiliskV3: return 26_000
        case .basiliskV3Pro: return 30_000
        case .basiliskV335K: return 35_000
        case .basiliskV3Pro35K: return 35_000
        case .orochiV2: return 18_000
        case .nagaPro: return 20_000
        case .nagaV2Pro: return 30_000
        // Focus Pro 30K optical sensor.
        case .nagaV2Hyperspeed: return 30_000
        // Focus Pro 50K Optical Sensor Gen-3. The firmware stores any value without clamping, so the
        // published 50,000 DPI ceiling is the authoritative limit.
        case .nagaV3Pro: return 50_000
        case .basilisk: return 16_000
        case .basiliskXHyperspeed: return 16_000
        case .lanceheadTournamentEdition: return 16_000
        // The Huntsman Mini, Ornata V2, Tartarus Pro, and both Mouse Docks have no DPI hardware; their
        // profiles disable DPI controls, so this value is never surfaced.
        case .huntsmanMini, .ornataV2, .tartarusPro, .mouseDock, .mouseDockPro: return defaultMaximumDPI
        case nil: return defaultMaximumDPI
        }
    }

    public static func dpiRange(for profileID: DeviceProfileID?) -> ClosedRange<Int> { minimumDPI...maximumDPI(for: profileID) }

    public static func dpiRange(for device: MouseDevice?) -> ClosedRange<Int> {
        guard let device else { return minimumDPI...defaultMaximumDPI }
        let resolvedProfileID = resolve(vendorID: device.vendor_id, productID: device.product_id, transport: device.transport)?.id ?? device.profile_id
        return dpiRange(for: resolvedProfileID)
    }

    public static func sliderMaximumDPI(for profileID: DeviceProfileID?) -> Int { maximumDPI(for: profileID) }

    public static func sliderDpiRange(for profileID: DeviceProfileID?) -> ClosedRange<Int> { minimumDPI...sliderMaximumDPI(for: profileID) }

    public static func sliderFineMaximumDPI(for profileID: DeviceProfileID?) -> Int { min(maximumDPI(for: profileID), sliderLowAnchorDPI) }

    public static func sliderFineDpiRange(for profileID: DeviceProfileID?) -> ClosedRange<Int> { minimumDPI...sliderFineMaximumDPI(for: profileID) }

    public static func sliderScaleMarkerValues(for profileID: DeviceProfileID?) -> [Int] {
        let segments = sliderSegments(for: profileID)
        guard let first = segments.first else { return [minimumDPI] }

        var markers = [first.dpiRange.lowerBound]
        for segment in segments where markers.last != segment.dpiRange.upperBound { markers.append(segment.dpiRange.upperBound) }
        return markers
    }

    public static func clampDPI(_ value: Int, profileID: DeviceProfileID?) -> Int {
        let range = dpiRange(for: profileID)
        return max(range.lowerBound, min(range.upperBound, value))
    }

    public static func clampDPI(_ value: Int, device: MouseDevice?) -> Int {
        let range = dpiRange(for: device)
        return max(range.lowerBound, min(range.upperBound, value))
    }

    public static func clampDpiStageCount(_ count: Int) -> Int { max(minimumDpiStageCount, min(maximumDpiStageCount, count)) }

    public static func dpiSliderPosition(for value: Int, profileID: DeviceProfileID?) -> Double {
        let clamped = clampDPI(value, profileID: profileID)
        let segments = sliderSegments(for: profileID)
        guard let segment = segments.first(where: { clamped <= $0.dpiRange.upperBound }) ?? segments.last else { return 0 }
        guard segment.dpiRange.lowerBound < segment.dpiRange.upperBound else { return segment.positionRange.upperBound }

        let localFraction = Double(clamped - segment.dpiRange.lowerBound) / Double(segment.dpiRange.upperBound - segment.dpiRange.lowerBound)
        return segment.positionRange.lowerBound + (segment.positionRange.upperBound - segment.positionRange.lowerBound) * localFraction
    }

    public static func dpi(forSliderPosition position: Double, profileID: DeviceProfileID?) -> Int {
        let clampedPosition = max(0, min(1, position))
        let segments = sliderSegments(for: profileID)
        guard let segment = segments.first(where: { clampedPosition <= $0.positionRange.upperBound }) ?? segments.last else { return minimumDPI }

        guard segment.positionRange.lowerBound < segment.positionRange.upperBound else { return segment.dpiRange.upperBound }

        let localFraction = (clampedPosition - segment.positionRange.lowerBound) / (segment.positionRange.upperBound - segment.positionRange.lowerBound)
        let rawValue = Double(segment.dpiRange.lowerBound) + localFraction * Double(segment.dpiRange.upperBound - segment.dpiRange.lowerBound)
        return quantizedSliderDPI(rawValue, step: segment.step, within: segment.dpiRange)
    }

    private static func quantizedSliderDPI(_ value: Double, step: Int, within range: ClosedRange<Int>) -> Int {
        let quantized = Int(round(value / Double(step)) * Double(step))
        return max(range.lowerBound, min(range.upperBound, quantized))
    }

    private static func sliderSegments(for profileID: DeviceProfileID?) -> [DpiSliderSegment] {
        let maximum = sliderMaximumDPI(for: profileID)
        guard maximum > minimumDPI else { return [DpiSliderSegment(positionRange: 0...1, dpiRange: minimumDPI...maximum, step: sliderFineStepDPI)] }

        let lowUpper = min(maximum, sliderLowAnchorDPI)
        if maximum <= sliderLowAnchorDPI { return [DpiSliderSegment(positionRange: 0...1, dpiRange: minimumDPI...maximum, step: sliderFineStepDPI)] }

        var segments = [DpiSliderSegment(positionRange: 0...sliderLowAnchorPosition, dpiRange: minimumDPI...lowUpper, step: sliderFineStepDPI)]

        let midUpper = min(maximum, sliderMidAnchorDPI)
        if maximum <= sliderMidAnchorDPI {
            segments.append(DpiSliderSegment(positionRange: sliderLowAnchorPosition...1, dpiRange: lowUpper...maximum, step: sliderMidStepDPI))
            return segments
        }

        segments.append(DpiSliderSegment(positionRange: sliderLowAnchorPosition...sliderMidAnchorPosition, dpiRange: lowUpper...midUpper, step: sliderMidStepDPI))

        let highUpper = min(maximum, sliderHighAnchorDPI)
        if maximum <= sliderHighAnchorDPI {
            segments.append(DpiSliderSegment(positionRange: sliderMidAnchorPosition...1, dpiRange: midUpper...maximum, step: sliderHighStepDPI))
            return segments
        }

        segments.append(DpiSliderSegment(positionRange: sliderMidAnchorPosition...sliderHighAnchorPosition, dpiRange: midUpper...highUpper, step: sliderHighStepDPI))
        segments.append(DpiSliderSegment(positionRange: sliderHighAnchorPosition...1, dpiRange: highUpper...maximum, step: sliderExtremeStepDPI))
        return segments
    }

    /// Stores DPI slider segment data.
    private struct DpiSliderSegment {
        let positionRange: ClosedRange<Double>
        let dpiRange: ClosedRange<Int>
        let step: Int
    }

    public static func supportsIndependentXYDPI(for profileID: DeviceProfileID?) -> Bool {
        switch profileID {
        case .basiliskV4Hyperspeed, .basiliskMobile, .basiliskV3, .basiliskV3Pro, .basiliskV335K, .basiliskV3Pro35K, .nagaV3Pro, .basilisk, .lanceheadTournamentEdition: return true
        case .basiliskV4HyperspeedWired, .basiliskV3XHyperspeed, .basiliskXHyperspeed, .orochiV2, .nagaPro, .nagaV2Pro, .nagaV2Hyperspeed, .huntsmanMini, .ornataV2, .tartarusPro, .mouseDock, .mouseDockPro, nil: return false
        }
    }

    public static func supportsIndependentXYDPI(for device: MouseDevice?) -> Bool {
        guard let device else { return false }
        return resolve(vendorID: device.vendor_id, productID: device.product_id, transport: device.transport)?.supportsIndependentXYDPI ?? supportsIndependentXYDPI(for: device.profile_id)
    }
}
