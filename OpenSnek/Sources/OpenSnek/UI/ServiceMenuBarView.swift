import AppKit
import OpenSnekCore
import SwiftUI

/// Stores battery icon presentation data.
struct BatteryIconPresentation: Equatable {
    /// Defines accent values.
    enum Accent: Equatable {
        case normal
        case low
    }

    let percent: Int
    let isCharging: Bool
    let accent: Accent

    var tier: Int { ((percent + 12) / 25) * 25 }
    var animatesCharging: Bool { isCharging && percent < 100 }
    var symbolName: String { isCharging && percent == 100 ? "battery.100percent.bolt" : "battery.\(tier)percent" }
}

/// Renders only the charging symbol on a periodic timeline. The percentage label always shows telemetry.
struct BatteryIconView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let icon: BatteryIconPresentation

    var body: some View { if icon.animatesCharging && !reduceMotion { ChargingBatteryIcon().accessibilityLabel("Charging") } else { Image(systemName: icon.symbolName).accessibilityLabel(icon.isCharging ? "Charging" : "Battery") } }
}

/// Starts a new empty-to-full cycle each time charging becomes visible.
private struct ChargingBatteryIcon: View {
    @State private var start = Date()

    var body: some View { TimelineView(.periodic(from: start, by: BatteryPresentation.frameInterval)) { context in Image(systemName: BatteryPresentation.chargingSymbol(elapsed: context.date.timeIntervalSince(start))) } }
}

/// Defines battery presentation values.
enum BatteryPresentation {
    static let lowBatteryNSColor = NSColor(calibratedRed: 1.0, green: 0.36, blue: 0.39, alpha: 1.0)
    static let lowBatteryColor = Color(nsColor: lowBatteryNSColor)
    static let frameInterval: TimeInterval = 0.5

    static func chargingSymbol(elapsed: TimeInterval) -> String {
        let frame = Int(max(0, elapsed) / frameInterval) % 5
        return "battery.\(frame * 25)percent"
    }

    static func icon(percent: Int, charging: Bool?, thresholdRaw: Int? = nil) -> BatteryIconPresentation {
        let clamped = max(0, min(100, percent))
        let isLow = isLowBattery(percent: clamped, charging: charging, thresholdRaw: thresholdRaw)
        return BatteryIconPresentation(percent: clamped, isCharging: charging == true, accent: isLow ? .low : .normal)
    }

    static func isLowBattery(percent: Int, charging: Bool?, thresholdRaw: Int?) -> Bool {
        guard charging != true, let thresholdPercent = approximateThresholdPercent(raw: thresholdRaw) else { return false }
        return max(0, min(100, percent)) <= thresholdPercent
    }

    static func approximateThresholdPercent(raw: Int?) -> Int? {
        guard let raw else { return nil }
        let clamped = max(0x0C, min(0x3F, raw))
        let ratio = Double(clamped - 0x0C) / Double(0x3F - 0x0C)
        return Int(round(5.0 + (ratio * 20.0)))
    }
}

/// Defines service menu bar presentation values.
enum ServiceMenuBarPresentation {
    /// Defines compact DPI control mode values.
    enum CompactDpiControlMode: Equatable {
        case scalar(Int)
        case split(DpiPair)
    }

    static func batteryIcon(percent: Int, charging: Bool?, thresholdRaw: Int? = nil) -> BatteryIconPresentation { BatteryPresentation.icon(percent: percent, charging: charging, thresholdRaw: thresholdRaw) }

    static func statusGlyphBatteryIcon(state: MouseState?) -> BatteryIconPresentation? {
        guard let state, let percent = state.battery_percent else { return nil }
        let icon = batteryIcon(percent: percent, charging: state.charging, thresholdRaw: state.low_battery_threshold_raw)
        return icon.accent == .low ? icon : nil
    }

    static func compactDpiText(for dpi: Int?) -> String? {
        guard let dpi, dpi > 0 else { return nil }
        guard dpi >= 1000 else { return "\(dpi)" }

        let thousands = Double(dpi) / 1000.0
        if dpi < 10_000 {
            let rounded = (thousands * 10).rounded() / 10
            if rounded == rounded.rounded() { return "\(Int(rounded))k" }
            return String(format: "%.1fk", rounded)
        }

        return "\(Int(thousands.rounded()))k"
    }

    static func compactDpiControlMode(for pair: DpiPair, supportsIndependentXYDPI: Bool) -> CompactDpiControlMode {
        guard supportsIndependentXYDPI, pair.x != pair.y else { return .scalar(pair.x) }
        return .split(pair)
    }
}

/// Renders the service menu bar view UI.
struct ServiceMenuBarView: View {
    @Environment(\.isDocumentationPreview) private var isDocumentationPreview
    private static let detailColor = Color(hex: 0xD5DCE4)
    private static let menuActionRowHeight: CGFloat = 34

    let deviceStore: DeviceStore
    let editorStore: EditorStore
    let runtimeStore: RuntimeStore

    private var showsDeviceControls: Bool { deviceStore.selectedDevice != nil && deviceStore.state != nil && deviceStore.selectedDeviceSupportsDPIControls }

    private var controlsEnabled: Bool { deviceStore.selectedDeviceControlsEnabled }

    private var showsDevicePicker: Bool { deviceStore.devices.count > 1 }

    /// Renders menu message text that wraps to multiple lines instead of truncating inside the panel.
    private func menuMessage(_ message: String, weight: Font.Weight = .medium) -> some View { Text(message).font(.system(size: 11, weight: weight, design: .rounded)).foregroundStyle(Self.detailColor).fixedSize(horizontal: false, vertical: true) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            statusRow.zIndex(1)
            if showsDeviceControls {
                VStack(alignment: .leading, spacing: 10) {
                    if !controlsEnabled, let message = deviceStore.selectedDeviceInteractionMessage { menuMessage(message, weight: .bold) }

                    VStack(alignment: .leading, spacing: 14) {
                        stagePicker
                        dpiSlider
                    }.disabled(!controlsEnabled).opacity(controlsEnabled ? 1.0 : 0.45)

                    if let message = runtimeStore.compactStatusMessage { menuMessage(message, weight: .bold) }
                }
            } else if let message = deviceStore.selectedDeviceInteractionMessage {
                menuMessage(message)
            } else if deviceStore.selectedDeviceIsLightingOnly {
                VStack(alignment: .leading, spacing: 10) {
                    menuMessage("This device has lighting controls only. Open OpenSnek to edit its lighting.")
                    if let message = runtimeStore.compactStatusMessage { menuMessage(message, weight: .bold) }
                }
            } else {
                menuMessage("Connect a device with adjustable DPI to use these controls.")
            }
            Divider()
            actionRow("Show OpenSnek", systemImage: "rectangle.on.rectangle") { runtimeStore.openFullAppFromService() }
            actionRow("Settings…", systemImage: "gearshape") { runtimeStore.openSettingsFromService() }
            toggleRow("Start at login", systemImage: "checkmark.circle", isOn: Binding(get: { runtimeStore.launchAtStartupEnabled }, set: { runtimeStore.setLaunchAtStartupEnabled($0) }))
            actionRow("Quit", systemImage: "power") { runtimeStore.terminateServiceProcess() }
        }.padding(16).frame(width: 320).background(Color(hex: 0x202830)).task {
            guard !isDocumentationPreview else { return }
            await runtimeStore.start()
            await refreshCompactMenuDiagnostics()
        }.task(id: deviceStore.selectedDeviceID) { await refreshCompactMenuDiagnostics() }.onAppear {
            guard !isDocumentationPreview else { return }
            runtimeStore.setCompactMenuPresented(true)
            Task { await refreshCompactMenuDiagnostics() }
        }.onDisappear { if !isDocumentationPreview { runtimeStore.setCompactMenuPresented(false) } }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: showsDevicePicker ? 8 : 3) {
            if showsDevicePicker {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Device").font(.system(size: 10, weight: .bold, design: .rounded)).foregroundStyle(Self.detailColor)
                    Menu {
                        ForEach(deviceStore.devices) { device in
                            Button {
                                deviceStore.selectDevice(device.id)
                            } label: {
                                if device.id == deviceStore.selectedDeviceID { Label(devicePickerTitle(for: device), systemImage: "checkmark") } else { Text(devicePickerTitle(for: device)) }
                            }
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Text(selectedDevicePickerTitle).lineLimit(1).minimumScaleFactor(0.8)

                            Spacer(minLength: 8)

                            Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .black)).foregroundStyle(Self.detailColor)
                        }.font(.system(size: 15, weight: .black, design: .rounded)).padding(.horizontal, 12).padding(.vertical, 9).frame(maxWidth: .infinity, alignment: .leading).background(
                            RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)).overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.08), lineWidth: 1))
                        ).contentShape(RoundedRectangle(cornerRadius: 10))
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                Text(deviceStore.selectedDevice?.product_name ?? "No device connected").font(.system(size: 15, weight: .black, design: .rounded))
            }
            Text(deviceStore.selectedDevice?.connectionLabel ?? "Waiting for a supported device").font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(Self.detailColor)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var statusRow: some View {
        HStack(spacing: 10) {
            Label(deviceStore.currentDeviceStatusIndicator.label, systemImage: "circle.fill").foregroundStyle(deviceStore.currentDeviceStatusIndicator.color).font(.system(size: 11, weight: .bold, design: .rounded)).help(deviceStore.currentDeviceStatusTooltip ?? "")

            Spacer()

            if let battery = deviceStore.state?.battery_percent {
                let batteryIcon = ServiceMenuBarPresentation.batteryIcon(percent: battery, charging: controlsEnabled ? deviceStore.state?.charging : nil, thresholdRaw: deviceStore.state?.low_battery_threshold_raw)
                HStack(spacing: 4) {
                    BatteryIconView(icon: batteryIcon)
                    Text("\(battery)%")
                }.font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(batteryIcon.accent == .low ? BatteryPresentation.lowBatteryColor : Self.detailColor).batteryHoverTooltip(
                    deviceStore.batteryHelp(for: deviceStore.selectedDevice, percent: battery, charging: deviceStore.state?.charging), yOffset: 20)
            }
        }
    }

    private var stagePicker: some View { HStack(spacing: 8) { ForEach(0..<stagePickerCount, id: \.self) { index in stagePickerButton(index: index) } } }

    private var stagePickerCount: Int { max(1, editorStore.editableStageCount) }

    private func stagePickerButton(index: Int) -> some View {
        let stage = index + 1
        let stagePair = editorStore.stagePair(index)
        let isSelected = editorStore.editableActiveStage == stage
        return CompactStagePickerButton(title: stageDisplayText(stagePair), isSelected: isSelected) {
            guard !isSelected else { return }
            editorStore.setEditableActiveStage(stage, source: "ui.menu.stagePicker")
            editorStore.scheduleAutoApplyActiveStage()
        }
    }

    private var selectedDevicePickerTitle: String {
        guard let selected = deviceStore.selectedDevice else { return "No device connected" }
        return devicePickerTitle(for: selected)
    }

    private func devicePickerTitle(for device: MouseDevice) -> String { "\(device.product_name) (\(device.transport.shortLabel))" }

    private var dpiSlider: some View {
        let profileID = editorStore.selectedDeviceProfileID
        let activePair = editorStore.stagePair(editorStore.compactActiveStageIndex)
        let controlMode = ServiceMenuBarPresentation.compactDpiControlMode(for: activePair, supportsIndependentXYDPI: editorStore.selectedDeviceSupportsIndependentXYDPI)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(dpiSliderTitle(for: controlMode)).font(.system(size: 12, weight: .bold, design: .rounded))
                Spacer()
                Text(dpiSliderValueText(for: controlMode)).font(.system(size: 12, weight: .black, design: .monospaced)).foregroundStyle(Self.detailColor)
            }
            switch controlMode {
            case .scalar: compactDpiSlider(currentValue: { editorStore.stageValue(editorStore.compactActiveStageIndex) }, update: { value in editorStore.updateStage(editorStore.compactActiveStageIndex, value: value) }, profileID: profileID)
            case .split:
                VStack(alignment: .leading, spacing: 10) {
                    compactDpiAxisSlider(axisLabel: "X", currentValue: { editorStore.stagePair(editorStore.compactActiveStageIndex).x }, update: { value in editorStore.updateStageX(editorStore.compactActiveStageIndex, value: value) }, profileID: profileID)
                    compactDpiAxisSlider(axisLabel: "Y", currentValue: { editorStore.stagePair(editorStore.compactActiveStageIndex).y }, update: { value in editorStore.updateStageY(editorStore.compactActiveStageIndex, value: value) }, profileID: profileID)
                }
            }
        }
    }

    private func dpiSliderTitle(for mode: ServiceMenuBarPresentation.CompactDpiControlMode) -> String {
        switch mode {
        case .scalar: return "Stage \(editorStore.editableActiveStage) DPI"
        case .split: return "Stage \(editorStore.editableActiveStage) X/Y DPI"
        }
    }

    private func dpiSliderValueText(for mode: ServiceMenuBarPresentation.CompactDpiControlMode) -> String {
        switch mode {
        case .scalar(let value): return "\(value)"
        case .split(let pair): return stageDisplayText(pair)
        }
    }

    private func compactDpiAxisSlider(axisLabel: String, currentValue: @escaping () -> Int, update: @escaping (Int) -> Void, profileID: DeviceProfileID?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(axisLabel).font(.system(size: 10, weight: .black, design: .rounded)).foregroundStyle(Self.detailColor)
                Spacer()
                Text("\(currentValue())").font(.system(size: 11, weight: .black, design: .monospaced)).foregroundStyle(Self.detailColor)
            }
            compactDpiSlider(currentValue: currentValue, update: update, profileID: profileID)
        }
    }

    private func compactDpiSlider(currentValue: @escaping () -> Int, update: @escaping (Int) -> Void, profileID: DeviceProfileID?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Slider(
                value: Binding(
                    get: { DeviceProfiles.dpiSliderPosition(for: currentValue(), profileID: profileID) },
                    set: { newPosition in
                        update(DeviceProfiles.dpi(forSliderPosition: newPosition, profileID: profileID))
                        editorStore.scheduleAutoApplyDpi()
                    }), in: 0...1, onEditingChanged: { editing in editorStore.isEditingDpiControl = editing })
            DpiSliderScaleMarkers(profileID: profileID, markerColor: Self.detailColor, compact: true)
        }
    }

    private func stageDisplayText(_ pair: DpiPair) -> String {
        if editorStore.selectedDeviceSupportsIndependentXYDPI, pair.x != pair.y { return "\(pair.x)/\(pair.y)" }
        return "\(pair.x)"
    }

    private func actionRow(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage).font(.system(size: 12, weight: .semibold)).foregroundStyle(Self.detailColor)
                Text(title).font(.system(size: 12, weight: .bold, design: .rounded))
                Spacer()
            }.padding(.horizontal, 10).frame(height: Self.menuActionRowHeight).frame(maxWidth: .infinity, alignment: .leading).background(
                RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)).overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.08), lineWidth: 1))
            ).contentShape(RoundedRectangle(cornerRadius: 10))
        }.buttonStyle(.plain)
    }

    private func toggleRow(_ title: String, systemImage: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 10) {
                Image(systemName: systemImage).font(.system(size: 12, weight: .semibold)).foregroundStyle(Self.detailColor)
                Text(title).font(.system(size: 12, weight: .bold, design: .rounded))
                Spacer()
            }
        }.toggleStyle(.switch).padding(.horizontal, 10).frame(height: Self.menuActionRowHeight).frame(maxWidth: .infinity, alignment: .leading).background(
            RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)).overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.08), lineWidth: 1)))
    }

    private func refreshCompactMenuDiagnostics() async {
        guard !isDocumentationPreview else { return }
        // Reopening the compact menu should not tear down the shared HID discovery
        // manager; that can interrupt a passive stream when polling is disabled.
        await runtimeStore.refreshHIDAccessStatus(forceRefresh: false)
        guard let device = deviceStore.selectedDevice else { return }
        await deviceStore.refreshConnectionDiagnostics(for: device)
    }
}

/// Renders the compact stage picker button UI.
private struct CompactStagePickerButton: View {
    @Environment(\.isDocumentationPreview) private var isDocumentationPreview
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            // cacheDisplay leaves vertical fragments beside the capsule's curved
            // border. Flatten this SwiftUI-only label before offscreen capture.
            if isDocumentationPreview { stageLabel.drawingGroup() } else { stageLabel }
        }.buttonStyle(.plain)
    }

    private var stageLabel: some View {
        Text(title).font(.system(size: 11, weight: .black, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(isSelected ? Color.accentColor : .primary).frame(maxWidth: .infinity, minHeight: 34).background(stageBackground).overlay(stageBorder).contentShape(Capsule())
    }

    private var stageBackground: some View { Capsule().fill(isSelected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.06)) }

    private var stageBorder: some View { Capsule().stroke(isSelected ? Color.accentColor : Color.primary.opacity(0.10), lineWidth: 1) }
}

/// Stores service menu bar status item label data.
struct ServiceMenuBarStatusItemLabel: View {
    let deviceStore: DeviceStore
    let editorStore: EditorStore
    let runtimeStore: RuntimeStore

    private var currentDpi: Int? {
        guard deviceStore.state != nil else { return nil }

        if let liveDpi = deviceStore.state?.dpi?.x, liveDpi > 0 { return liveDpi }

        let fallback = editorStore.compactActiveStageValue
        return fallback > 0 ? fallback : nil
    }

    var body: some View {
        Group {
            if runtimeStore.isServiceProcess {
                serviceLabel
            } else {
                // Workaround: MenuBarExtra(isInserted: .constant(false)) still
                // creates a visible NSStatusItem on some macOS versions (see
                // FB10185325, orchetect/MenuBarExtraAccess#1). Suppress it.
                SpuriousStatusItemSuppressor()
            }
        }.help(helpText).accessibilityLabel(helpText).accessibilityValue(deviceStore.state?.battery_percent.map { "Battery \($0)%" } ?? "")
    }

    private var serviceLabel: some View {
        Group {
            if let transientDpi = runtimeStore.statusItemTransientDpi {
                ServiceMenuBarStatusDpiBadge(dpi: transientDpi).frame(width: OpenSnekBranding.menuBarIconSide, height: OpenSnekBranding.menuBarIconSide)
            } else {
                ServiceMenuBarStatusGlyph(isConnected: deviceStore.selectedDevice != nil, batteryPresentation: ServiceMenuBarPresentation.statusGlyphBatteryIcon(state: deviceStore.state)).frame(height: OpenSnekBranding.menuBarIconSide).fixedSize()
            }
        }
    }

    private var helpText: String {
        guard let device = deviceStore.selectedDevice else { return "OpenSnek" }
        let title = currentDpi.map { "\(device.product_name), \($0) DPI" } ?? device.product_name
        guard let percent = deviceStore.state?.battery_percent, let batteryHelp = deviceStore.batteryHelp(for: device, percent: percent, charging: deviceStore.state?.charging) else { return title }
        return title + "\n" + batteryHelp
    }
}

/// Stores service menu bar status DPI badge data.
private struct ServiceMenuBarStatusDpiBadge: View {
    let dpi: Int

    var body: some View { Image(nsImage: OpenSnekBranding.menuBarDpiBadge(dpi: dpi)).interpolation(.high).antialiased(true) }
}

/// Hides the status-item window that SwiftUI's MenuBarExtra erroneously
/// creates when `isInserted` is `.constant(false)` on some macOS versions.
///
/// This is a known class of SwiftUI MenuBarExtra bugs: the scene machinery
/// eagerly instantiates the underlying NSStatusItem regardless of the
/// `isInserted` binding value. Related reports include FB10185325 (MenuBarExtra
/// needs a non-presenting style) and orchetect/MenuBarExtraAccess discussions
/// #1 and #10 which document phantom status items and inverted state. No
/// first-party fix exists as of macOS 15.
///
/// When the label view is rendered inside the spurious status item, this
/// NSViewRepresentable walks up the view hierarchy to the containing
/// NSStatusBarButton and hides its window, making the item invisible.
/// If the status item is never created (bug doesn't manifest), this view
/// is never rendered, so it's a no-op in that case.
private struct SpuriousStatusItemSuppressor: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { SuppressorView() }

    func updateNSView(_ nsView: NSView, context: Context) {}

    /// Coordinates suppressor view behavior.
    final class SuppressorView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            suppress()
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            guard newWindow != nil else { return }
            suppress()
        }

        private func suppress() {
            var current: NSView? = self
            while let view = current {
                if view is NSStatusBarButton {
                    view.window?.orderOut(nil)
                    view.isHidden = true
                    return
                }
                current = view.superview
            }
        }
    }
}

/// Stores service menu bar status glyph data.
private struct ServiceMenuBarStatusGlyph: View {
    let isConnected: Bool
    let batteryPresentation: BatteryIconPresentation?

    private var iconOpacity: Double { isConnected ? 0.88 : 0.46 }

    private var statusImage: NSImage? {
        if let batteryPresentation { return OpenSnekBranding.menuBarSymbolIcon(symbolName: batteryPresentation.symbolName, color: BatteryPresentation.lowBatteryNSColor) }
        return OpenSnekBranding.menuIcon
    }

    private var statusImageID: String {
        if let batteryPresentation { return "battery:\(batteryPresentation.symbolName)" }
        return "menu"
    }

    private var statusImageWidth: CGFloat {
        if let batteryPresentation { return OpenSnekBranding.menuBarSymbolWidth(symbolName: batteryPresentation.symbolName) }
        return OpenSnekBranding.menuBarIconSide
    }

    var body: some View {
        Group {
            if let statusImage {
                Image(nsImage: statusImage).interpolation(.high).antialiased(true).id(statusImageID)
            } else {
                ZStack {
                    Circle().stroke(Color.primary.opacity(iconOpacity), lineWidth: 1.2)

                    Rectangle().fill(Color.primary.opacity(iconOpacity)).frame(width: 1, height: 11)

                    Rectangle().fill(Color.primary.opacity(iconOpacity)).frame(width: 11, height: 1)

                    Circle().fill(Color.primary.opacity(iconOpacity)).frame(width: 3.5, height: 3.5)
                }
            }
        }.opacity(iconOpacity).frame(width: statusImageWidth, height: OpenSnekBranding.menuBarIconSide)
    }
}
