import OpenSnekCore
import SwiftUI

/// Compact, location-stable summary of a physical button and its assigned action.
struct ButtonBindingSummary: View {
    let slot: ButtonSlotDescriptor
    let profileID: DeviceProfileID?
    let binding: ButtonBindingDraft
    let notice: String?
    let clutchDPI: Int
    let action: () -> Void
    @State private var isHovered = false

    private var assignment: String {
        switch binding.kind {
        case .keyboardSimple: AppStateKeyboardSupport.keyboardDisplayLabel(forHidKey: binding.hidKey, hidModifiers: binding.hidModifiers)
        case .dpiClutch: "DPI Clutch · \(clutchDPI) DPI"
        default: binding.kind.label
        }
    }

    private var turboSummary: String? {
        guard binding.kind.supportsTurbo, binding.turboEnabled else { return nil }
        return "Turbo · \(ButtonBindingSupport.turboRawToPressesPerSecond(binding.turboRate))/s"
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    MouseBindingLabel(text: slot.friendlyName, icon: MouseBindingIcon.position(for: slot.slot, profile: profileID)).fontWeight(.medium)
                    Spacer(minLength: 10)
                    if let turboSummary { Text(turboSummary).font(.caption).foregroundStyle(.secondary) }
                    if binding.kind == .keyboardSimple {
                        Text(assignment).font(.system(size: 12, weight: .medium)).padding(.horizontal, 6).padding(.vertical, 2).background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
                    } else {
                        MouseBindingLabel(text: assignment, icon: MouseBindingIcon.action(for: binding.kind), size: 18).foregroundStyle(binding.kind == .default ? .secondary : .primary)
                    }
                }
                if let notice { Text(notice).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            }.font(.system(size: 13)).padding(.horizontal, 12).padding(.vertical, 5).frame(minHeight: 34).background(isHovered ? Color.primary.opacity(0.07) : .clear, in: RoundedRectangle(cornerRadius: 6)).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { isHovered = $0 }.accessibilityLabel(slot.friendlyName).accessibilityValue([assignment, turboSummary, notice].compactMap { $0 }.joined(separator: ", ")).accessibilityIdentifier("button-binding-row-\(slot.slot)")
    }
}

/// Edits a local copy, including selections made by the existing keyboard recorder.
struct ButtonBindingSheet: View {
    let slot: ButtonSlotDescriptor
    let original: ButtonBindingDraft
    let profileID: DeviceProfileID?
    let supportsModifierChords: Bool
    let onSave: (ButtonBindingDraft) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft: ButtonBindingDraft
    @State private var clutchText: String

    init(slot: ButtonSlotDescriptor, original: ButtonBindingDraft, profileID: DeviceProfileID?, supportsModifierChords: Bool, onSave: @escaping (ButtonBindingDraft) -> Void) {
        self.slot = slot
        self.original = original
        self.profileID = profileID
        self.supportsModifierChords = supportsModifierChords
        self.onSave = onSave
        _draft = State(initialValue: original)
        _clutchText = State(initialValue: String(original.clutchDPI ?? ButtonBindingSupport.defaultDPIClutchDPI(for: profileID) ?? 400))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                MouseBindingLabel(text: slot.friendlyName, icon: MouseBindingIcon.position(for: slot.slot, profile: profileID), size: 32).font(.title2.weight(.semibold))
                Text("\(slot.locationGroup) · Edit binding").font(.subheadline).foregroundStyle(.secondary)
            }.padding([.horizontal, .top], 20)

            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 14) {
                GridRow {
                    Text("Action").foregroundStyle(.secondary).frame(minWidth: 68, alignment: .leading)
                    actionPicker
                }
                if draft.kind == .keyboardSimple {
                    GridRow {
                        Text("Shortcut").foregroundStyle(.secondary)
                        KeyboardBindingEditor(hidKey: draft.hidKey, hidModifiers: draft.hidModifiers, supportsModifierChords: supportsModifierChords, isEditable: true) { selection in
                            draft.hidKey = selection.hidKey
                            draft.hidModifiers = selection.hidModifiers
                        }
                    }
                }
                if draft.kind == .dpiClutch { clutchControls }
                if draft.kind.supportsTurbo {
                    GridRow {
                        Text("Turbo").foregroundStyle(.secondary)
                        turboControls
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.vertical, 22)

            Divider()
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction).accessibilityIdentifier("button-binding-cancel")
                Button("Save binding") { save() }.keyboardShortcut(.defaultAction).disabled(!canSave).accessibilityIdentifier("button-binding-save")
            }.padding(.horizontal, 20).padding(.vertical, 12)
        }.frame(width: 366)
    }

    private var actionPicker: some View {
        let available = ButtonBindingSupport.availableButtonBindingKinds(for: slot.slot, profileID: profileID)
        return Picker("Action", selection: $draft.kind) {
            ForEach(ButtonActionGroup.allCases, id: \.self) { group in
                let kinds = available.filter { ButtonActionGroup(kind: $0) == group }
                if !kinds.isEmpty { Section(group.rawValue) { ForEach(kinds) { kind in actionLabel(for: kind).tag(kind) } } }
            }
        }.labelsHidden().pickerStyle(.menu).frame(maxWidth: .infinity, alignment: .leading).accessibilityIdentifier("button-binding-kind-picker-\(slot.slot)")
    }

    @ViewBuilder private func actionLabel(for kind: ButtonBindingKind) -> some View { if kind == .keyboardSimple { Label(kind.label, systemImage: "keyboard").labelStyle(.titleAndIcon) } else { MouseBindingLabel(text: kind.label, icon: MouseBindingIcon.action(for: kind), size: nil) } }

    private var clutchControls: some View {
        let range = DeviceProfiles.dpiRange(for: profileID)
        let position = Binding<Double>(get: { DeviceProfiles.dpiSliderPosition(for: Int(clutchText) ?? range.lowerBound, profileID: profileID) }, set: { clutchText = String(DeviceProfiles.dpi(forSliderPosition: $0, profileID: profileID)) })
        return GridRow {
            Text("Clutch DPI").foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 6) {
                TextField("DPI", text: $clutchText).textFieldStyle(.roundedBorder).accessibilityIdentifier("button-binding-clutch-dpi-field-\(slot.slot)")
                Slider(value: position, in: 0...1).accessibilityLabel("Clutch DPI").accessibilityIdentifier("button-binding-clutch-dpi-slider-\(slot.slot)")
                Text("\(range.lowerBound)–\(range.upperBound) DPI").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var turboControls: some View {
        let rate = Binding<Int>(get: { ButtonBindingSupport.turboRawToPressesPerSecond(draft.turboRate) }, set: { draft.turboRate = ButtonBindingSupport.turboPressesPerSecondToRaw($0) })
        return HStack(spacing: 12) {
            Toggle("Turbo", isOn: $draft.turboEnabled).labelsHidden().toggleStyle(.switch).controlSize(.small).accessibilityIdentifier("button-binding-turbo-toggle-\(slot.slot)")
            if draft.turboEnabled { Stepper("\(rate.wrappedValue) presses/sec", value: rate, in: 1...20).monospacedDigit() }
        }
    }

    private var canSave: Bool {
        guard draft.kind == .dpiClutch else { return true }
        guard let value = Int(clutchText) else { return false }
        return DeviceProfiles.dpiRange(for: profileID).contains(value)
    }

    private func save() {
        var binding = draft
        if binding.kind == .dpiClutch { binding.clutchDPI = Int(clutchText) }
        if binding.kind != .keyboardSimple && binding.kind != original.kind {
            binding.hidKey = 4
            binding.hidModifiers = 0
        }
        if !binding.kind.supportsTurbo { binding.turboEnabled = false }
        onSave(binding)
        dismiss()
    }
}

/// Action menu families are independent of the location of the physical button.
private enum ButtonActionGroup: String, CaseIterable {
    case keyboard = "Keyboard", clicks = "Clicks", wheel = "Wheel", navigation = "Navigation", sensitivity = "Sensitivity", device = "Device"

    init(kind: ButtonBindingKind) {
        switch kind {
        case .keyboardSimple: self = .keyboard
        case .leftClick, .middleClick, .rightClick: self = .clicks
        case .scrollUp, .scrollDown, .scrollLeft, .scrollRight: self = .wheel
        case .mouseBack, .mouseForward: self = .navigation
        case .dpiCycle, .dpiClutch: self = .sensitivity
        case .default, .clearLayer: self = .device
        }
    }
}
