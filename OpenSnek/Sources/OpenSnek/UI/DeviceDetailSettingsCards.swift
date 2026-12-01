import AppKit
import OpenSnekAppSupport
import SwiftUI
import OpenSnekCore

/// Renders the on connect behavior card UI.
struct OnConnectBehaviorCard: View {
    let editorStore: EditorStore
    @State private var showsExpandedInfo = false

    private var connectBehaviorBinding: Binding<DeviceConnectBehavior> { Binding(get: { editorStore.connectBehavior }, set: { behavior in Task { await editorStore.updateConnectBehavior(behavior) } }) }

    private var selectedDescription: String {
        switch editorStore.connectBehavior {
        case .useMouseSettings: return "OpenSnek reads the current settings from the device when it connects and does not rewrite them automatically."
        case .restoreOpenSnekSettings: return "OpenSnek reapplies the last profile you changed here when this device connects."
        }
    }

    var body: some View {
        Card(title: "On Connect", accessibilityIdentifier: "on-connect-card") {
            VStack(alignment: .leading, spacing: 12) {
                Picker("On Connect Behavior", selection: connectBehaviorBinding) {
                    Text("Use Device Settings").tag(DeviceConnectBehavior.useMouseSettings)
                    Text("Restore Last Profile").tag(DeviceConnectBehavior.restoreOpenSnekSettings)
                }.labelsHidden().pickerStyle(.segmented).accessibilityIdentifier("on-connect-picker")

                HStack(alignment: .top, spacing: 10) {
                    Text(selectedDescription).hintTextStyle().frame(maxWidth: .infinity, alignment: .leading)

                    Button {
                        showsExpandedInfo.toggle()
                    } label: {
                        Image(systemName: showsExpandedInfo ? "info.circle.fill" : "info.circle").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.72))
                    }.buttonStyle(.plain).accessibilityLabel(showsExpandedInfo ? "Hide on connect details" : "Show on connect details").accessibilityIdentifier("on-connect-details-button")
                }

                if showsExpandedInfo { Text("Choose Restore Last Profile if you use this device with another computer or with Synapse. Vendor software can overwrite the live settings on reconnect, and this restores your OpenSnek setup.").hintTextStyle() }
            }
        }
    }
}

/// Lists the settings exposed by the selected device and transport.
struct DeviceSettingsGroup: Hashable {
    let title: String
    let settings: [DeviceSetting]

    static func available(for device: MouseDevice, state: MouseState) -> [Self] {
        var groups: [Self] = []
        var power: [DeviceSetting] = []
        if state.capabilities.power_management { power.append(.sleepTimeout) }
        if device.supportsLowBatteryThresholdControls, state.low_battery_threshold_raw != nil { power.append(.lowBatteryThreshold) }
        if !power.isEmpty { groups.append(Self(title: "Power", settings: power)) }

        guard device.transport != .bluetooth else { return groups }
        if state.capabilities.poll_rate { groups.append(Self(title: "Performance", settings: [.pollRate])) }

        var scroll: [DeviceSetting] = []
        if state.scroll_mode != nil { scroll.append(.wheelMode) }
        if state.scroll_acceleration != nil { scroll.append(.acceleration) }
        if state.scroll_smart_reel != nil { scroll.append(.smartReel) }
        if !scroll.isEmpty { groups.append(Self(title: "Scrolling", settings: scroll)) }
        return groups
    }
}

/// Describes each inline device setting.
enum DeviceSetting: String, Identifiable {
    case sleepTimeout = "Sleep timeout"
    case lowBatteryThreshold = "Low battery threshold"
    case pollRate = "Polling rate"
    case wheelMode = "Wheel mode"
    case acceleration = "Acceleration"
    case smartReel = "Smart Reel"

    var id: Self { self }

    var symbol: String {
        switch self {
        case .sleepTimeout: "moon.zzz"
        case .lowBatteryThreshold: "battery.25percent"
        case .pollRate: "waveform.path.ecg"
        case .wheelMode: "computermouse"
        case .acceleration: "speedometer"
        case .smartReel: "arrow.triangle.2.circlepath"
        }
    }
}

/// Renders supported power, performance and scroll controls in grouped rows.
struct DeviceSettingsCard: View {
    let editorStore: EditorStore
    let groups: [DeviceSettingsGroup]

    var body: some View { Card(title: "Device Settings", accessibilityIdentifier: "device-settings-card") { VStack(alignment: .leading, spacing: 16) { ForEach(groups, id: \.title) { group in DeviceControlGroup(title: group.title, items: group.settings, row: settingRow) } } } }

    private func settingRow(_ setting: DeviceSetting) -> some View {
        let label = HStack(spacing: 8) {
            Image(systemName: setting.symbol).foregroundStyle(.secondary).frame(width: 18).accessibilityHidden(true)
            Text(setting.rawValue).fontWeight(.medium)
        }.fixedSize()
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                label
                Spacer(minLength: 0)
                control(for: setting)
            }
            VStack(alignment: .leading, spacing: 5) {
                label
                control(for: setting)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.font(.system(size: 13)).padding(.horizontal, 12).padding(.vertical, 5).frame(minHeight: 34)
    }

    @ViewBuilder private func control(for setting: DeviceSetting) -> some View {
        switch setting {
        case .sleepTimeout: sleepTimeout
        case .lowBatteryThreshold: lowBatteryThreshold
        case .pollRate: pollRate
        case .wheelMode: wheelMode
        case .acceleration:
            Toggle(
                "Acceleration",
                isOn: Binding(
                    get: { editorStore.editableScrollAcceleration },
                    set: {
                        editorStore.editableScrollAcceleration = $0
                        editorStore.scheduleAutoApplyScrollAcceleration()
                    })
            ).labelsHidden().toggleStyle(.switch).accessibilityIdentifier("scroll-acceleration-toggle")
        case .smartReel:
            Toggle(
                "Smart Reel",
                isOn: Binding(
                    get: { editorStore.editableScrollSmartReel },
                    set: {
                        editorStore.editableScrollSmartReel = $0
                        editorStore.scheduleAutoApplyScrollSmartReel()
                    })
            ).labelsHidden().toggleStyle(.switch).accessibilityIdentifier("scroll-smart-reel-toggle")
        }
    }

    private var sleepTimeout: some View {
        let seconds = max(0, editorStore.editableSleepTimeout)
        let value = "\(seconds / 60)m \(String(format: "%02d", seconds % 60))s"
        return HStack(spacing: 8) {
            Slider(
                value: Binding(
                    get: { Double(editorStore.editableSleepTimeout) },
                    set: {
                        editorStore.editableSleepTimeout = max(60, min(900, Int(round($0 / 15) * 15)))
                        editorStore.scheduleAutoApplySleepTimeout()
                    }), in: 60...900
            ).accessibilityLabel("Sleep timeout").accessibilityValue(value).accessibilityIdentifier("sleep-timeout-slider")
            Text(value).monospacedDigit().fixedSize()
        }.frame(minWidth: 150, maxWidth: 220)
    }

    private var lowBatteryThreshold: some View {
        let raw = max(0x0C, min(0x3F, editorStore.editableLowBatteryThresholdRaw))
        let percent = BatteryPresentation.approximateThresholdPercent(raw: raw) ?? 5
        return HStack(spacing: 8) {
            Slider(
                value: Binding(
                    get: { Double(raw) },
                    set: {
                        editorStore.editableLowBatteryThresholdRaw = max(0x0C, min(0x3F, Int(round($0))))
                        editorStore.scheduleAutoApplyLowBatteryThreshold()
                    }), in: Double(0x0C)...Double(0x3F)
            ).accessibilityLabel("Low battery threshold").accessibilityValue("Approximately \(percent) percent").accessibilityIdentifier("low-battery-threshold-slider")
            Text("~\(percent)%").monospacedDigit().fixedSize()
        }.frame(minWidth: 150, maxWidth: 220)
    }

    private var pollRate: some View {
        Picker("Polling Rate", selection: Binding(get: { editorStore.editablePollRate }, set: { editorStore.editablePollRate = $0 })) { ForEach(editorStore.supportedPollRates, id: \.self) { rate in Text("\(rate) Hz").tag(rate).accessibilityIdentifier("poll-rate-option-\(rate)") } }.labelsHidden()
            .pickerStyle(.segmented).fixedSize(horizontal: true, vertical: false).accessibilityIdentifier("poll-rate-picker").onChange(of: editorStore.editablePollRate) { _, _ in editorStore.scheduleAutoApplyPollRate() }
    }

    private var wheelMode: some View {
        Picker(
            "Wheel mode",
            selection: Binding(
                get: { editorStore.editableScrollMode },
                set: {
                    editorStore.editableScrollMode = $0 == 1 ? 1 : 0
                    editorStore.scheduleAutoApplyScrollMode()
                })
        ) {
            Text("Tactile").tag(0)
            Text("Free Spin").tag(1)
        }.labelsHidden().pickerStyle(.segmented).frame(width: 180).accessibilityIdentifier("scroll-mode-picker")
    }
}
