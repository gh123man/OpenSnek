import AppKit
import OpenSnekAppSupport
import SwiftUI
import OpenSnekCore

/// Renders the button mapping table card UI.
struct ButtonMappingTableCard: View {
    let deviceStore: DeviceStore
    let editorStore: EditorStore
    let title: String

    @State private var edit: BindingEdit?

    private var isBusy: Bool { !deviceStore.selectedDeviceControlsEnabled || editorStore.isButtonProfileOperationInFlight || editorStore.isOnboardProfileLoadInFlight }

    private var sections: [(title: String, slots: [ButtonSlotDescriptor])] {
        let slots = deviceStore.visibleButtonSlots
        let groups = Dictionary(grouping: slots, by: \.locationGroup)
        var seen = Set<String>()
        return slots.map(\.locationGroup).filter { seen.insert($0).inserted }.map { ($0, groups[$0] ?? []) }
    }

    var body: some View {
        Card(title: title, accessibilityIdentifier: "button-mapping-card") {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(sections, id: \.title) { section in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(section.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary).padding(.leading, 2).accessibilityAddTraits(.isHeader)
                        VStack(spacing: 0) {
                            ForEach(section.slots) { slot in
                                if slot.id != section.slots.first?.id { Divider().padding(.horizontal, 12) }
                                bindingRow(slot)
                            }
                        }.background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
                if !deviceStore.hiddenUnsupportedButtonSlots.isEmpty { UnsupportedButtonsFootnote(entries: deviceStore.hiddenUnsupportedButtonSlots, profileID: editorStore.selectedDeviceProfileID) }
            }
        }.sheet(item: $edit) { request in
            ButtonBindingSheet(slot: request.slot, original: request.original, profileID: editorStore.selectedDeviceProfileID, supportsModifierChords: deviceStore.selectedDevice?.transport.supportsHIDBackedControls == true) { draft in
                if isCurrent(request) { editorStore.saveButtonBinding(draft, for: request.slot.slot) }
            }
        }.onChange(of: edit.map(isCurrent)) { _, current in if current == false { edit = nil } }
    }

    private func bindingRow(_ slot: ButtonSlotDescriptor) -> some View {
        let binding = editorStore.buttonBinding(for: slot.slot)
        let editable = deviceStore.isButtonSlotEditable(slot.slot)
        return ButtonBindingSummary(slot: slot, profileID: editorStore.selectedDeviceProfileID, binding: binding, notice: deviceStore.buttonSlotNotice(slot.slot), clutchDPI: editorStore.buttonBindingClutchDPI(for: slot.slot)) {
            guard let device = deviceStore.selectedDevice else { return }
            edit = BindingEdit(slot: slot, original: binding, deviceID: device.id, source: editorStore.currentButtonProfileSource, profile: editorStore.selectedOnboardProfileID)
        }.disabled(!editable || isBusy)
    }

    private func isCurrent(_ request: BindingEdit) -> Bool {
        deviceStore.selectedDevice?.id == request.deviceID && editorStore.currentButtonProfileSource == request.source && editorStore.selectedOnboardProfileID == request.profile && !isBusy && deviceStore.visibleButtonSlots.contains(request.slot) && deviceStore.isButtonSlotEditable(request.slot.slot)
            && editorStore.buttonBinding(for: request.slot.slot) == request.original
    }

    /// Captures the binding and its destination together so switching workspaces cannot redirect a save.
    private struct BindingEdit: Identifiable {
        let slot: ButtonSlotDescriptor
        let original: ButtonBindingDraft
        let deviceID: String
        let source: ButtonProfileSource?
        let profile: Int?
        var id: Int { slot.slot }
    }
}

/// Renders the onboard profile pill button UI.
struct OnboardProfilePillButton: View {
    let editorStore: EditorStore
    let action: () -> Void

    private var activeProfileID: Int { editorStore.activeOnboardProfile }

    private var activeSummary: OnboardProfileSummary? { editorStore.onboardProfileSummaries.first { $0.profileID == activeProfileID } }

    private var isLoadingProfiles: Bool {
        // On mapped devices the active slot id can arrive before the UUID-backed inventory.
        // Show loading here so the pill does not flash a fallback name like Base Profile.
        editorStore.isOnboardProfilePillLoading
    }

    private var profileName: String {
        if let activeSummary { return activeSummary.displayName }
        if activeProfileID == 1 { return "Base Profile" }
        return "Profile \(activeProfileID)"
    }

    var body: some View {
        Button(action: action) { OnboardProfilePillLabel(profileID: activeProfileID, profileName: isLoadingProfiles ? "Loading profiles" : profileName, isLoading: isLoadingProfiles) }.buttonStyle(.plain).accessibilityIdentifier("onboard-profile-pill-button").accessibilityLabel(
            isLoadingProfiles ? "Onboard profile Loading profiles" : "Onboard profile \(profileName)"
        ).help("Manage onboard profiles")
    }
}

/// Stores onboard profile pill label data.
private struct OnboardProfilePillLabel: View {
    let profileID: Int
    let profileName: String
    let isLoading: Bool

    var body: some View {
        HStack(spacing: 8) {
            leadingIndicator

            profileNameText

            chevron
        }.padding(.horizontal, 10).padding(.vertical, 6).background(pillBackground).contentShape(Capsule())
    }

    @ViewBuilder private var leadingIndicator: some View { if isLoading { ProgressView().controlSize(.small).scaleEffect(0.62).frame(width: 9, height: 9).accessibilityHidden(true) } else { profileDot } }

    private var profileNameText: some View { Text(profileName).font(.system(size: 11, weight: .black, design: .rounded)).foregroundStyle(.white.opacity(0.92)).lineLimit(1).truncationMode(.tail).frame(maxWidth: 128, alignment: .leading) }

    private var chevron: some View { Image(systemName: "chevron.down").font(.system(size: 9, weight: .black)).foregroundStyle(.white.opacity(0.54)).accessibilityHidden(true) }

    private var pillBackground: some View { Capsule().fill(Color.white.opacity(0.08)).overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1)) }

    private var profileDot: some View {
        let color = onboardProfileSlotColor(profileID)
        return Circle().fill(color).frame(width: 9, height: 9).overlay(Circle().stroke(Color.white.opacity(0.38), lineWidth: 1)).shadow(color: color.opacity(0.45), radius: 6, y: 0).accessibilityHidden(true)
    }
}

private func onboardProfileSlotColor(_ profileID: Int) -> Color {
    switch profileID {
    case 1: Color.white
    case 2: Color(hex: 0xFF3B30)
    case 3: Color(hex: 0x30D158)
    case 4: Color(hex: 0x0A84FF)
    case 5: Color(hex: 0x64D2FF)
    default: Color.white.opacity(0.65)
    }
}

/// Renders the profile picker popover UI.
struct ProfilePickerPopover: View {
    @Environment(\.isDocumentationPreview) private var isDocumentationPreview
    let editorStore: EditorStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Profiles").font(.system(size: 17, weight: .black, design: .rounded)).foregroundStyle(.white).accessibilityIdentifier("onboard-profiles-card")

            ProfilePickerPanel(editorStore: editorStore)
        }.padding(14).frame(width: 680, alignment: .leading).fixedSize(horizontal: false, vertical: true).background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x111820)).overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.16), lineWidth: 1))).task {
            guard !isDocumentationPreview else { return }
            await editorStore.refreshOnboardProfiles()
        }
    }
}

/// Renders the profile picker panel UI.
private struct ProfilePickerPanel: View {
    let editorStore: EditorStore

    @State private var renameName = ""
    @State private var hoveredProfileID: Int?
    @State private var newLocalProfileName = ""
    @State private var localProfileRenameNames: [UUID: String] = [:]
    private let slotColumnWidth: CGFloat = 188
    private let connectorWidth: CGFloat = 14
    private let slotRowHeight: CGFloat = 48
    private let slotRowSpacing: CGFloat = 8
    private let columnSpacing: CGFloat = 10
    private let actionPanelCornerRadius: CGFloat = 8

    private var isBusy: Bool { editorStore.isButtonProfileOperationInFlight || editorStore.isOnboardProfileLoadInFlight }

    private var isRefreshing: Bool { editorStore.isOnboardProfileRefreshInFlight }

    private var selectedProfileID: Int? { editorStore.selectedOnboardProfileID }

    private var selectedSummary: OnboardProfileSummary? {
        guard let selectedProfileID else { return nil }
        return editorStore.onboardProfileSummaries.first(where: { $0.profileID == selectedProfileID })
    }

    private var selectedNameIsEmpty: Bool { renameName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var baseNameIsReadOnly: Bool { editorStore.selectedOnboardProfileID == 1 && editorStore.connectBehavior == .useMouseSettings }

    private var connectBehaviorBinding: Binding<DeviceConnectBehavior> { Binding(get: { editorStore.connectBehavior }, set: { behavior in Task { await editorStore.updateConnectBehavior(behavior) } }) }

    private var profileListHeight: CGFloat {
        let count = max(1, editorStore.onboardProfileSummaries.count)
        return CGFloat(count) * slotRowHeight + CGFloat(max(0, count - 1)) * slotRowSpacing
    }

    private var selectedProfileIndex: Int {
        guard let selectedProfileID, let index = editorStore.onboardProfileSummaries.firstIndex(where: { $0.profileID == selectedProfileID }) else { return 0 }
        return index
    }

    private var selectedArrowCenterY: CGFloat { CGFloat(selectedProfileIndex) * (slotRowHeight + slotRowSpacing) + (slotRowHeight / 2) }

    var body: some View { VStack(alignment: .leading, spacing: 12) { if editorStore.onboardProfileSummaries.isEmpty { if isRefreshing { loadingRow } else { emptyRefreshState } } else { profileLayout } } }

    private var loadingRow: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("Reading onboard profiles").font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(0.58))
        }
    }

    private var emptyRefreshState: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Profiles unavailable").font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.78))
                Text(editorStore.onboardProfileRefreshErrorMessage ?? "Profile inventory has not loaded yet.").font(.system(size: 10, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(0.48)).lineLimit(2)
            }
            Spacer(minLength: 0)
            Button {
                Task { await editorStore.refreshOnboardProfiles() }
            } label: {
                Image(systemName: "arrow.clockwise").font(.system(size: 13, weight: .bold)).frame(width: 28, height: 28)
            }.buttonStyle(.plain).help("Refresh profiles").accessibilityIdentifier("onboard-profiles-refresh-button")
        }
    }

    private var profileLayout: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Onboard Profiles").font(.system(size: 11, weight: .black, design: .rounded)).foregroundStyle(.white.opacity(0.74))

            HStack(alignment: .top, spacing: columnSpacing) {
                VStack(alignment: .leading, spacing: slotRowSpacing) { ForEach(editorStore.onboardProfileSummaries) { profile in profileSlotRow(profile).frame(width: slotColumnWidth, height: slotRowHeight) } }

                actionPanel.frame(maxWidth: .infinity, minHeight: profileListHeight, alignment: .topLeading)
            }
        }
    }

    private func profileSlotRow(_ profile: OnboardProfileSummary) -> some View {
        let isSelected = profile.profileID == selectedProfileID
        let isEmptySlot = !profile.isAssigned
        let isHovered = hoveredProfileID == profile.profileID
        let titleOpacity = profileTitleOpacity(profile: profile, isSelected: isSelected, isHovered: isHovered)
        let subtitleOpacity = profileSubtitleOpacity(profile: profile, isSelected: isSelected, isHovered: isHovered)
        let fillOpacity = profileFillOpacity(profile: profile, isSelected: isSelected, isHovered: isHovered)
        let strokeOpacity = profileStrokeOpacity(profile: profile, isSelected: isSelected, isHovered: isHovered)
        let plusOpacity = isEmptySlot && isHovered ? 0.82 : 0.0
        let slotColor = onboardProfileSlotColor(profile.profileID)

        return OnboardProfileSlotRowButton(
            profile: profile, style: OnboardProfileSlotRowStyle(slotColor: slotColor, titleOpacity: titleOpacity, subtitleOpacity: subtitleOpacity, fillOpacity: fillOpacity, strokeOpacity: strokeOpacity, plusOpacity: plusOpacity, isSelected: isSelected), isBusy: isBusy,
            accessibilityLabel: profileAccessibilityLabel(profile), select: { Task { await editorStore.selectOnboardProfile(profile.profileID) } },
            setHovered: { isHovered in if isHovered { hoveredProfileID = profile.profileID } else if hoveredProfileID == profile.profileID { hoveredProfileID = nil } })
    }

    private func profileAccessibilityLabel(_ profile: OnboardProfileSummary) -> String {
        var parts = [profile.isAssigned ? profile.displayName : "None", profile.profileID == 1 ? "Base" : "Slot \(profile.profileID)"]
        if profile.isActive { parts.append("active") }
        if !profile.isAssigned { parts.append("Load profile") }
        return parts.joined(separator: ", ")
    }

    private func profileTitleOpacity(profile: OnboardProfileSummary, isSelected: Bool, isHovered: Bool) -> Double {
        if profile.isActive || isSelected { return 1.0 }
        if profile.isAssigned { return isHovered ? 0.88 : 0.72 }
        return isHovered ? 0.54 : 0.22
    }

    private func profileSubtitleOpacity(profile: OnboardProfileSummary, isSelected: Bool, isHovered: Bool) -> Double {
        if profile.isActive || isSelected { return 0.56 }
        if profile.isAssigned { return isHovered ? 0.54 : 0.42 }
        return isHovered ? 0.34 : 0.18
    }

    private func profileFillOpacity(profile: OnboardProfileSummary, isSelected: Bool, isHovered: Bool) -> Double {
        if isSelected { return 0.12 }
        if profile.isAssigned { return isHovered ? 0.065 : 0.040 }
        return isHovered ? 0.034 : 0.010
    }

    private func profileStrokeOpacity(profile: OnboardProfileSummary, isSelected: Bool, isHovered: Bool) -> Double {
        if isSelected { return 0.18 }
        if profile.isAssigned { return isHovered ? 0.14 : 0.085 }
        return isHovered ? 0.10 : 0.025
    }

    @ViewBuilder private var actionPanel: some View {
        if let selectedProfileID, let selectedSummary {
            actionPanelContent(selectedProfileID: selectedProfileID, selectedSummary: selectedSummary).frame(maxWidth: .infinity, minHeight: max(0, profileListHeight - 24), alignment: .topLeading).padding(.leading, connectorWidth + 10).padding(.trailing, 12).padding(.vertical, 12).frame(
                maxWidth: .infinity, minHeight: profileListHeight, alignment: .topLeading
            ).background(actionPanelBackground)
        } else {
            Color.clear.frame(height: slotRowHeight)
        }
    }

    @ViewBuilder private func actionPanelContent(selectedProfileID: Int, selectedSummary: OnboardProfileSummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if editorStore.supportsOnboardProfileCRUD {
                if selectedSummary.isAssigned {
                    actionPanelNameField(selectedProfileID: selectedProfileID, selectedSummary: selectedSummary).disabled(baseNameIsReadOnly)
                    assignedActions(selectedProfileID: selectedProfileID)
                }
            }

            if selectedSummary.profileID == 1 { onConnectActions }

            LocalProfileLibraryPanel(editorStore: editorStore, isBusy: isBusy, selectedSlotIsAssigned: selectedSummary.isAssigned, newLocalProfileName: $newLocalProfileName, localProfileRenameNames: $localProfileRenameNames)
        }
    }

    private func actionPanelNameField(selectedProfileID: Int, selectedSummary: OnboardProfileSummary) -> some View {
        TextField(selectedSummary.isAssigned ? "Profile name" : "Name this profile", text: $renameName).textFieldStyle(.roundedBorder).accessibilityIdentifier("onboard-profile-name-field").onAppear { resetNameField(forProfileID: selectedProfileID) }.onChange(of: selectedProfileID) { _, newValue in
            resetNameField(forProfileID: newValue)
        }.onChange(of: editorStore.selectedOnboardProfileName) { _, newValue in resetNameFieldFromSelectedProfileName(newValue) }
    }

    private var actionPanelBackground: some View {
        ProfileActionPanelShape(arrowCenterY: selectedArrowCenterY, arrowWidth: connectorWidth, arrowHeight: 20, cornerRadius: actionPanelCornerRadius).fill(Color.white.opacity(0.06)).overlay(
            ProfileActionPanelShape(arrowCenterY: selectedArrowCenterY, arrowWidth: connectorWidth, arrowHeight: 20, cornerRadius: actionPanelCornerRadius).stroke(Color.white.opacity(0.12), lineWidth: 1))
    }

    private var baseProfileWarning: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(Color(hex: 0xFFD166)).frame(width: 14, height: 14)
            Text("Synapse can overwrite slot 1. Choose Restore Last Profile to recover your OpenSnek settings on reconnect.").font(.system(size: 10, weight: .semibold, design: .rounded)).foregroundStyle(Color(hex: 0xFFD166).opacity(0.92)).frame(maxWidth: .infinity, alignment: .leading).fixedSize(
                horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.vertical, 8).background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0xFFD166).opacity(0.10))).overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(hex: 0xFFD166).opacity(0.22), lineWidth: 1))
            .accessibilityIdentifier("base-profile-synapse-warning")
    }

    private func assignedActions(selectedProfileID: Int) -> some View {
        HStack(spacing: 8) {
            Button {
                Task { await editorStore.renameSelectedOnboardProfile(name: renameName) }
            } label: {
                Label("Rename", systemImage: "pencil")
            }.buttonStyle(.borderedProminent).disabled(isBusy || selectedNameIsEmpty || baseNameIsReadOnly).accessibilityIdentifier("onboard-profile-rename-button")

            Button {
                Task { await editorStore.deleteSelectedOnboardProfile() }
            } label: {
                Label("Delete From Slot", systemImage: "trash")
            }.buttonStyle(.bordered).help("Delete this onboard slot without deleting local profile backups").disabled(isBusy || selectedProfileID <= 1).accessibilityIdentifier("onboard-profile-delete-button")
        }.controlSize(.small)
    }

    private var onConnectActions: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("On Connect").font(.system(size: 11, weight: .black, design: .rounded)).foregroundStyle(.white.opacity(0.74))

            Picker("On Connect Behavior", selection: connectBehaviorBinding) {
                Text("Use Device Settings").tag(DeviceConnectBehavior.useMouseSettings)
                Text("Restore Last Profile").tag(DeviceConnectBehavior.restoreOpenSnekSettings)
            }.labelsHidden().pickerStyle(.segmented).disabled(isBusy).accessibilityIdentifier("profile-on-connect-picker")

            if editorStore.supportsOnboardProfileCRUD {
                if editorStore.connectBehavior == .useMouseSettings { baseProfileWarning } else { Text("This name is saved on this Mac. OpenSnek restores these settings when the device reconnects with slot 1 active.").hintTextStyle() }
            } else if editorStore.connectBehavior == .useMouseSettings {
                singleSlotSynapseWarning
            }
        }
    }

    private var singleSlotSynapseWarning: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(Color(hex: 0xFFD166)).frame(width: 14, height: 14)
            Text("Synapse can overwrite this profile when OpenSnek uses device settings on connect.").font(.system(size: 10, weight: .semibold, design: .rounded)).foregroundStyle(Color(hex: 0xFFD166).opacity(0.92)).frame(maxWidth: .infinity, alignment: .leading).fixedSize(
                horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.vertical, 8).background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0xFFD166).opacity(0.10))).overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(hex: 0xFFD166).opacity(0.22), lineWidth: 1))
            .accessibilityIdentifier("single-slot-synapse-warning")
    }

    private func resetNameField(forProfileID profileID: Int?) {
        guard let profileID, let summary = editorStore.onboardProfileSummaries.first(where: { $0.profileID == profileID }) else { return }
        renameName = summary.isAssigned ? summary.displayName : ""
    }

    private func resetNameFieldFromSelectedProfileName(_ name: String) {
        guard let selectedProfileID, let summary = editorStore.onboardProfileSummaries.first(where: { $0.profileID == selectedProfileID }) else { return }
        renameName = summary.isAssigned ? name : ""
    }
}

/// Stores onboard profile slot row style data.
private struct OnboardProfileSlotRowStyle {
    let slotColor: Color
    let titleOpacity: Double
    let subtitleOpacity: Double
    let fillOpacity: Double
    let strokeOpacity: Double
    let plusOpacity: Double
    let isSelected: Bool
}

/// Renders the onboard profile slot row button UI.
private struct OnboardProfileSlotRowButton: View {
    let profile: OnboardProfileSummary
    let style: OnboardProfileSlotRowStyle
    let isBusy: Bool
    let accessibilityLabel: String
    let select: () -> Void
    let setHovered: (Bool) -> Void

    var body: some View { Button(action: select) { rowContent }.buttonStyle(.plain).disabled(isBusy).accessibilityIdentifier("onboard-profile-row-\(profile.profileID)").accessibilityLabel(accessibilityLabel).accessibilityValue(accessibilityLabel).onHover(perform: setHovered) }

    private var rowContent: some View {
        mainContent.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(style.fillOpacity))).overlay(rowBorder).shadow(
            color: profile.isActive ? Color(hex: 0x30D158).opacity(0.35) : .clear, radius: profile.isActive ? 8 : 0, x: 0, y: 0)
    }

    private var mainContent: some View {
        HStack(alignment: .center, spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(style.slotColor.opacity(profile.isAssigned || style.isSelected ? 0.95 : 0.45)).frame(width: 4, height: 30)

            VStack(alignment: .leading, spacing: 4) {
                Text(profile.isAssigned ? profile.displayName : "None").font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(Color.white.opacity(style.titleOpacity)).lineLimit(1)
                Text(profile.profileID == 1 ? "Base" : "Slot \(profile.profileID)").font(.system(size: 10, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(style.subtitleOpacity))
            }.frame(maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: 0)
            trailingAccessory
        }.padding(.leading, 8).padding(.trailing, 10).padding(.vertical, 7)
    }

    @ViewBuilder private var trailingAccessory: some View {
        if profile.isActive { activeBadge } else if !profile.isAssigned { Image(systemName: "plus.circle.fill").font(.system(size: 18, weight: .bold)).foregroundStyle(Color.white.opacity(style.plusOpacity)).frame(width: 22, height: 22).accessibilityLabel("Load profile") }
    }

    private var activeBadge: some View {
        Text("active").font(.system(size: 9, weight: .bold, design: .rounded)).foregroundStyle(Color(hex: 0x30D158)).padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(Color(hex: 0x30D158).opacity(0.14))).accessibilityIdentifier(
            "onboard-profile-row-\(profile.profileID)-active-badge")
    }

    private var rowBorder: some View { RoundedRectangle(cornerRadius: 8).stroke(profile.isActive ? Color(hex: 0x30D158).opacity(0.95) : Color.white.opacity(style.strokeOpacity), lineWidth: profile.isActive ? 2 : 1) }
}

/// Stores profile action panel shape data.
private struct ProfileActionPanelShape: Shape {
    let arrowCenterY: CGFloat
    let arrowWidth: CGFloat
    let arrowHeight: CGFloat
    let cornerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        let bodyMinX = rect.minX + max(0, arrowWidth)
        let radius = min(max(0, cornerRadius), min((rect.maxX - bodyMinX) / 2, rect.height / 2))
        let halfArrowHeight = max(0, arrowHeight / 2)
        let minArrowCenterY = rect.minY + radius + halfArrowHeight
        let maxArrowCenterY = rect.maxY - radius - halfArrowHeight
        let resolvedArrowCenterY = min(max(rect.minY + arrowCenterY, minArrowCenterY), maxArrowCenterY)

        var path = Path()
        path.move(to: CGPoint(x: bodyMinX + radius, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + radius), control: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - radius, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: bodyMinX + radius, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: bodyMinX, y: rect.maxY - radius), control: CGPoint(x: bodyMinX, y: rect.maxY))
        path.addLine(to: CGPoint(x: bodyMinX, y: resolvedArrowCenterY + halfArrowHeight))
        path.addLine(to: CGPoint(x: rect.minX, y: resolvedArrowCenterY))
        path.addLine(to: CGPoint(x: bodyMinX, y: resolvedArrowCenterY - halfArrowHeight))
        path.addLine(to: CGPoint(x: bodyMinX, y: rect.minY + radius))
        path.addQuadCurve(to: CGPoint(x: bodyMinX + radius, y: rect.minY), control: CGPoint(x: bodyMinX, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

/// Stores unsupported buttons footnote data.
private struct UnsupportedButtonsFootnote: View {
    let entries: [DocumentedButtonSlot]
    let profileID: DeviceProfileID?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header

            Text("OpenSnek can still use the rest of the device normally.").font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(0.60))

            unsupportedRows
        }.padding(10).frame(maxWidth: .infinity, alignment: .leading).background(footnoteBackground)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.white.opacity(0.72))
            Text("Some buttons can't be changed yet").font(.system(size: 12, weight: .bold, design: .rounded)).foregroundStyle(.white.opacity(0.8))
        }
    }

    private var unsupportedRows: some View { VStack(alignment: .leading, spacing: 6) { ForEach(entries) { entry in UnsupportedButtonFootnoteRow(entry: entry, profileID: profileID) } } }

    private var footnoteBackground: some View { RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.035)).overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08), lineWidth: 1)) }
}

/// Renders the unsupported button footnote row UI.
private struct UnsupportedButtonFootnoteRow: View {
    let entry: DocumentedButtonSlot
    let profileID: DeviceProfileID?

    var body: some View {
        MouseBindingLabel(text: "\(entry.descriptor.friendlyName): \(entry.note ?? entry.access.defaultNotice ?? "Unsupported")", icon: MouseBindingIcon.position(for: entry.slot, profile: profileID), size: 20).font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(
            .white.opacity(0.62)
        ).fixedSize(horizontal: false, vertical: true)
    }
}

/// Renders the labeled control row UI.
struct LabeledControlRow<Control: View>: View {
    let title: String
    @ViewBuilder let control: () -> Control

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(title).font(.system(size: 13, weight: .bold, design: .rounded)).foregroundStyle(.white.opacity(0.82))

            Spacer(minLength: 12)

            control().frame(maxWidth: .infinity, alignment: .trailing)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
