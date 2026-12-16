import Foundation
import IOKit.hid
import OpenSnekCore
import OpenSnekHardware
import OpenSnekProtocols

/// Adds USB behavior to `BridgeClient`.
extension BridgeClient {
    /// Defines usbdpi stage declared count mode values.
    enum USBDPIStageDeclaredCountMode {
        case logical
        case fixedRowCount
    }

    /// Stores USB raw button binding write data.
    struct USBRawButtonBindingWrite {
        let profile: UInt8
        let slot: UInt8
        // Default and explicit actions both target the primary layer. A stored flag of 1
        // on the Essential does not select the primary action for a write.
        var hypershift: UInt8 = 0
        let functionBlock: [UInt8]

        var arguments: [UInt8] { [profile, slot, hypershift] + functionBlock }
    }

    /// Stores USB button binding write data.
    struct USBButtonBindingWrite {
        let slot: Int
        let kind: String
        let hidKey: Int
        let hidModifiers: Int
        let turboEnabled: Bool
        let turboRate: Int
        let clutchDPI: Int?
        let persistentProfile: Int
        let writePersistentLayer: Bool
        let writeDirectLayer: Bool
    }

    static func usbButtonWriteSucceeded(writePersistentLayer: Bool, writeDirectLayer: Bool, wrotePersistent: Bool, wroteDirect: Bool) -> Bool {
        if writePersistentLayer, !wrotePersistent { return false }
        if writeDirectLayer, !wroteDirect { return false }
        return writePersistentLayer || writeDirectLayer
    }

    func resolvedUSBStateCapabilities(profile: DeviceProfile?, stages: USBDpiStageSnapshot?, poll: Int?, sleepTimeout: Int?, led: Int?) -> Capabilities {
        if let profile { return Capabilities(dpi_stages: profile.supportsDPIControls, poll_rate: profile.supportsPollRateControls, power_management: profile.supportsPowerManagementControls, button_remap: profile.supportsButtonRemapControls, lighting: true) }

        return Capabilities(dpi_stages: stages != nil, poll_rate: poll != nil, power_management: sleepTimeout != nil, button_remap: false, lighting: led != nil)
    }

    func resolvedUSBStateCapabilities(profile: DeviceProfile?, stages: (Int, [Int])?, poll: Int?, sleepTimeout: Int?, led: Int?) -> Capabilities {
        resolvedUSBStateCapabilities(profile: profile, stages: stages.map { active, values in USBDpiStageSnapshot(active: active, values: values, pairs: values.map { DpiPair(x: $0, y: $0) }, stageIDs: Array(0..<values.count).map(UInt8.init)) }, poll: poll, sleepTimeout: sleepTimeout, led: led)
    }

    func debugUSBReadButtonBinding(device: MouseDevice, slot: Int, profile: Int = 0x01, hypershift: Int = 0x00) async throws -> [UInt8]? {
        guard device.transport != .bluetooth else { return nil }
        let sessions = sessionsFor(device: device)
        guard !sessions.isEmpty else { throw BridgeError.commandFailed("Device not available") }

        let clampedSlot = UInt8(max(0, min(255, slot)))
        let clampedProfile = UInt8(max(0, min(255, profile)))
        let clampedHypershift = UInt8(max(0, min(1, hypershift)))
        let session = sessions[0]
        if let block = try getButtonBindingUSBRaw(session, device, profile: clampedProfile, slot: clampedSlot, hypershift: clampedHypershift) {
            deviceSessions[device.id] = session
            return block
        }
        return nil
    }

    func debugUSBSetButtonBindingRaw(device: MouseDevice, slot: Int, profile: Int = 0x01, hypershift: Int = 0x00, functionBlock: [UInt8]) async throws -> Bool {
        guard device.transport != .bluetooth else { return false }
        guard functionBlock.count == 7 else { throw BridgeError.commandFailed("functionBlock must be exactly 7 bytes") }
        let sessions = sessionsFor(device: device)
        guard !sessions.isEmpty else { throw BridgeError.commandFailed("Device not available") }

        let clampedSlot = UInt8(max(0, min(255, slot)))
        let clampedProfile = UInt8(max(0, min(255, profile)))
        let clampedHypershift = UInt8(max(0, min(1, hypershift)))
        let session = sessions[0]
        if try setButtonBindingUSBRaw(session, device, request: USBRawButtonBindingWrite(profile: clampedProfile, slot: clampedSlot, hypershift: clampedHypershift, functionBlock: functionBlock)) {
            deviceSessions[device.id] = session
            return true
        }
        return false
    }

    func readUSBState(device: MouseDevice, session: USBHIDControlSession) async throws -> MouseState {
        try session.withExclusiveDeviceAccess {
            let statedProfile = usbDeviceProfile(for: device)
            let readsDPI = statedProfile?.supportsDPIControls ?? true
            let readsPowerManagement = statedProfile?.supportsPowerManagementControls ?? true
            let readsPollRate = statedProfile?.supportsPollRateControls ?? true
            let readsOnboardProfiles = (statedProfile?.formFactor ?? .mouse) == .mouse

            let dpi: (Int, Int)?
            if readsDPI {
                guard let read = try getDPI(session, device) else { throw BridgeError.usbMouseUnavailable }
                dpi = read
            } else {
                dpi = nil
            }

            let serial = try getSerial(session, device)
            let fw = try getFirmware(session, device)
            if !readsDPI, serial == nil, fw == nil { throw BridgeError.usbMouseUnavailable }
            let mode = try getDeviceMode(session, device)
            let battery = readsPowerManagement ? try getBattery(session, device) : nil
            let stages = readsDPI ? try getDPIStageSnapshot(session, device) : nil
            let poll = readsPollRate ? try getPollRate(session, device) : nil
            let sleepTimeout = readsPowerManagement ? try getIdleTime(session, device) : nil
            let onboardProfile = readsOnboardProfiles ? try getOnboardProfileInfo(session, device) : nil
            let scrollProfileID = onboardProfile?.active ?? 1
            let lowBatteryThreshold = readsPowerManagement ? try getLowBatteryThreshold(session, device) : nil
            let scrollMode: Int?
            let scrollAcceleration: Bool?
            let scrollSmartReel: Bool?
            if device.supportsScrollModeControls {
                scrollMode = try getScrollMode(session, device, profileID: scrollProfileID)
                scrollAcceleration = try getScrollAcceleration(session, device, profileID: scrollProfileID)
                scrollSmartReel = try getScrollSmartReel(session, device, profileID: scrollProfileID)
            } else {
                scrollMode = nil
                scrollAcceleration = nil
                scrollSmartReel = nil
            }
            let led = try getScrollLEDBrightness(session, device)
            let profile = statedProfile
            let capabilities = resolvedUSBStateCapabilities(profile: profile, stages: stages, poll: poll, sleepTimeout: sleepTimeout, led: led)

            let active: Int
            if let stages, let dpi { active = Self.resolvedUSBActiveStage(stages: stages, liveDpi: DpiPair(x: dpi.0, y: dpi.1)) } else { active = 0 }
            let values = stages?.values ?? dpi.map { [$0.0] } ?? []
            let pairs = stages?.pairs
            AppLog.debug("Bridge", "readUSBState dpi-active-resolve device=\(device.id) " + "tableActive=\(stages?.active.description ?? "nil") live=(\(dpi?.0.description ?? "nil"),\(dpi?.1.description ?? "nil")) " + "resolved=\(active) values=\(values.map(String.init).joined(separator: ","))")
            AppLog.debug("Bridge", "readUSBState scroll device=\(device.id) profile=\(scrollProfileID) " + "mode=\(scrollMode.map(String.init) ?? "nil") " + "accel=\(scrollAcceleration.map(String.init) ?? "nil") " + "smart=\(scrollSmartReel.map(String.init) ?? "nil")")

            return MouseState(
                device: DeviceSummary(id: device.id, product_name: device.product_name, serial: serial ?? device.serial, transport: device.transport, firmware: fw ?? device.firmware), connection: "USB", battery_percent: battery?.0, charging: battery?.1, dpi: dpi.map { DpiPair(x: $0.0, y: $0.1) },
                dpi_stages: DpiStages(active_stage: active, values: values, pairs: pairs), poll_rate: poll, sleep_timeout: sleepTimeout, device_mode: mode.map { DeviceMode(mode: $0.0, param: $0.1) }, low_battery_threshold_raw: lowBatteryThreshold, scroll_mode: scrollMode,
                scroll_acceleration: scrollAcceleration, scroll_smart_reel: scrollSmartReel, active_onboard_profile: onboardProfile?.active, onboard_profile_count: onboardProfile?.count ?? max(1, device.onboard_profile_count), led_value: led, capabilities: capabilities)
        }
    }

    func usbControlAvailability(device: MouseDevice) async throws -> USBControlAvailability {
        guard device.transport == .usb else { return .unknown }
        try requireHIDAccess()

        try await deferUSBReconnectReadIfNeeded(deviceID: device.id, operation: "usb-control-availability")

        let orderedSessions = sessionsFor(device: device)
        guard !orderedSessions.isEmpty else {
            if managerAccessDenied { throw BridgeError.commandFailed("USB HID access denied by macOS. Enable Input Monitoring for OpenSnek " + "(or Terminal/Xcode when running via swift run/Xcode), then relaunch.") }
            return .receiverAbsent
        }

        guard orderedSessions.contains(where: \.supportsControlReports) else { return .noControlInterface }

        var firstError: Error?
        for (index, session) in orderedSessions.enumerated() {
            do {
                let isReachable = try session.withExclusiveDeviceAccess { try usbTelemetryIsReachable(session, device) }
                if isReachable {
                    if index > 0 {
                        deviceSessions[device.id] = session
                        AppLog.debug("Bridge", "usbControlAvailability switched to alternate session index=\(index) device=\(device.id)")
                    }
                    return .receiverPresentMouseReachable
                }
            } catch {
                if firstError == nil { firstError = error }
                if let bridgeError = error as? BridgeError, case .commandFailed(let message) = bridgeError, message.contains("USB HID access denied") { throw error }
                AppLog.debug("Bridge", "usbControlAvailability candidate index=\(index) failed device=\(device.id): \(error.localizedDescription)")
            }
        }

        deviceSessions[device.id]?.invalidateCachedTransaction()
        if await usbDeviceIsAbsentAfterDiscoveryRefresh(device: device, operation: "usb-control-availability") { return .receiverAbsent }
        if let firstError, !Self.isUSBTelemetryUnavailableError(firstError) { AppLog.debug("Bridge", "usbControlAvailability treating feature-report failure as device unavailable " + "device=\(device.id): \(firstError.localizedDescription)") }
        return .receiverPresentMouseUnavailable
    }

    func sessionFor(device: MouseDevice) -> USBHIDControlSession? { deviceSessions[device.id] }

    func sessionsFor(device: MouseDevice) -> [USBHIDControlSession] {
        if let preferred = deviceSessions[device.id] {
            let rest = (deviceSessionCandidates[device.id] ?? []).filter { $0 !== preferred }
            return [preferred] + rest
        }
        return deviceSessionCandidates[device.id] ?? []
    }

    func perform(_ session: USBHIDControlSession, _ device: MouseDevice, classID: UInt8, cmdID: UInt8, size: UInt8, args: [UInt8] = [], transactionID: UInt8? = nil, responseAttempts: Int = 6, responseDelayUs: useconds_t = 30_000) throws -> [UInt8]? {
        guard usbReconnectSettleUntilByDeviceID[device.id] == nil else { throw BridgeError.usbMouseUnavailable }
        guard session.supportsControlReports else { return nil }
        return try performHIDOperation {
            #if DEBUG
                OpenSnekUITestSupport.recordUSBCommand(device: device, classID: classID, cmdID: cmdID, size: size, args: args)
            #endif
            return try session.perform(classID: classID, cmdID: cmdID, size: size, args: args, transactionID: transactionID ?? usbDeviceProfile(for: device)?.usbTransactionID(forClass: classID), responseAttempts: responseAttempts, responseDelayUs: responseDelayUs)
        }
    }

    // Devices without DPI hardware (keyboards, keypads) cannot answer the DPI read used
    // as the default reachability probe, so fall back to a serial read for them.
    func usbTelemetryIsReachable(_ session: USBHIDControlSession, _ device: MouseDevice) throws -> Bool {
        if usbDeviceProfile(for: device)?.supportsDPIControls ?? true { return try getDPI(session, device) != nil }
        return try getSerial(session, device) != nil || getFirmware(session, device) != nil
    }

    func getDPI(_ session: USBHIDControlSession, _ device: MouseDevice) throws -> (Int, Int)? {
        guard let r = try perform(session, device, classID: 0x04, cmdID: 0x85, size: 0x07, args: [0x00]), r[0] == 0x02 else { return nil }
        return (Int(r[9]) << 8 | Int(r[10]), Int(r[11]) << 8 | Int(r[12]))
    }

    func setDPI(_ session: USBHIDControlSession, _ device: MouseDevice, dpiX: Int, dpiY: Int, store: Bool) throws -> Bool {
        let x = DeviceProfiles.clampDPI(dpiX, device: device)
        let y = DeviceProfiles.clampDPI(dpiY, device: device)
        let storage: UInt8 = store ? 0x01 : 0x00
        let args: [UInt8] = [storage, UInt8((x >> 8) & 0xFF), UInt8(x & 0xFF), UInt8((y >> 8) & 0xFF), UInt8(y & 0xFF)]
        guard let r = try perform(session, device, classID: 0x04, cmdID: 0x05, size: 0x07, args: args), r[0] == 0x02 else { return false }
        return true
    }

    func getDPIStageSnapshot(_ session: USBHIDControlSession, _ device: MouseDevice) throws -> USBDpiStageSnapshot? {
        guard let r = try perform(session, device, classID: 0x04, cmdID: 0x86, size: 0x26), let snapshot = parseUSBDpiStageSnapshotResponse(r, device: device) else { return nil }
        if device.profile_id?.isBasiliskV4HyperspeedFamily == true {
            let key = USBHIDSupport.deviceIdentityToken(session.device)
            usbV4DPIBaselinesByHandle[key] = USBHIDProtocol.basiliskV4DPIBaseline(payload: Array(r[8..<46]), previous: usbV4DPIBaselinesByHandle[key])
        }
        return snapshot
    }

    func usbResolveStageIndex(activeRaw: Int, stageIDs: [UInt8], count: Int) -> Int {
        if let mapped = stageIDs.firstIndex(of: UInt8(activeRaw & 0xFF)) { return mapped }
        if activeRaw >= 1, activeRaw <= count { return activeRaw - 1 }
        return max(0, min(count - 1, activeRaw))
    }

    nonisolated static func usbStageIDsForWrite(count: Int, stageIDs: [UInt8]?) -> [UInt8] {
        let clippedCount = DeviceProfiles.clampDpiStageCount(count)
        let defaultStageIDs = (0..<DeviceProfiles.maximumDpiStageCount).map(UInt8.init)
        var ids = Array((stageIDs ?? defaultStageIDs).prefix(clippedCount))
        while ids.count < clippedCount { ids.append(ids.last.map { $0 &+ 1 } ?? UInt8(ids.count)) }
        return ids
    }

    func usbStageIDsForWrite(count: Int, stageIDs: [UInt8]?) -> [UInt8] { Self.usbStageIDsForWrite(count: count, stageIDs: stageIDs) }

    nonisolated static func usbDPIStageWriteArgs(profileID: UInt8, activeStage: Int, pairs: [DpiPair], stageIDs: [UInt8]?, device: MouseDevice, declaredCountMode: USBDPIStageDeclaredCountMode = .logical) -> [UInt8]? {
        guard !pairs.isEmpty else { return nil }
        let logicalCount = DeviceProfiles.clampDpiStageCount(pairs.count)
        let activeIndex = max(0, min(logicalCount - 1, activeStage))
        let rowCount = DeviceProfiles.maximumDpiStageCount
        let declaredCount: Int
        switch declaredCountMode {
        case .logical: declaredCount = logicalCount
        case .fixedRowCount: declaredCount = rowCount
        }
        let writeStageIDs = usbStageIDsForWrite(count: rowCount, stageIDs: stageIDs)
        guard writeStageIDs.count == rowCount else { return nil }

        // The command size is always 0x26. Live/single-slot writes can declare
        // the logical stage count, but mapped V3 Pro USB stored slots reject a
        // reduced declaration even when the payload includes all five rows.
        var rowPairs = Array(pairs.prefix(rowCount)).map { pair in DpiPair(x: DeviceProfiles.clampDPI(pair.x, device: device), y: DeviceProfiles.clampDPI(pair.y, device: device)) }
        while rowPairs.count < rowCount { rowPairs.append(rowPairs.last ?? DpiPair(x: 800, y: 800)) }

        var args = [UInt8](repeating: 0, count: 3 + rowCount * 7)
        args[0] = profileID
        args[1] = writeStageIDs[activeIndex]
        args[2] = UInt8(declaredCount)
        var offset = 3
        for index in 0..<rowCount {
            let pair = rowPairs[index]
            args[offset] = writeStageIDs[index]
            args[offset + 1] = UInt8((pair.x >> 8) & 0xFF)
            args[offset + 2] = UInt8(pair.x & 0xFF)
            args[offset + 3] = UInt8((pair.y >> 8) & 0xFF)
            args[offset + 4] = UInt8(pair.y & 0xFF)
            offset += 7
        }
        return args
    }

    nonisolated static func usbLogicalDPIForActiveLayer(dpi: OnboardDPIProfileSnapshot, device: MouseDevice) -> OnboardDPIProfileSnapshot? {
        var pairs = Array(dpi.pairs.prefix(DeviceProfiles.maximumDpiStageCount))
        if pairs.isEmpty, let scalar = dpi.scalar { pairs = [scalar] }
        guard !pairs.isEmpty else { return nil }

        pairs = pairs.map { pair in DpiPair(x: DeviceProfiles.clampDPI(pair.x, device: device), y: DeviceProfiles.clampDPI(pair.y, device: device)) }
        let logicalCount = DeviceProfiles.clampDpiStageCount(pairs.count)
        let activeStage = max(0, min(logicalCount - 1, dpi.activeStage ?? 0))
        let scalar = dpi.scalar.map { pair in DpiPair(x: DeviceProfiles.clampDPI(pair.x, device: device), y: DeviceProfiles.clampDPI(pair.y, device: device)) } ?? pairs[activeStage]
        return OnboardDPIProfileSnapshot(scalar: scalar, activeStage: activeStage, pairs: Array(pairs.prefix(logicalCount)), stageIDs: dpi.stageIDs, marker: dpi.marker)
    }

    nonisolated static func usbActiveLayerDPIStageWriteArgs(dpi: OnboardDPIProfileSnapshot, device: MouseDevice) -> [UInt8]? {
        guard let logicalDPI = usbLogicalDPIForActiveLayer(dpi: dpi, device: device) else { return nil }
        return usbDPIStageWriteArgs(profileID: 0x00, activeStage: logicalDPI.activeStage ?? 0, pairs: logicalDPI.pairs, stageIDs: logicalDPI.stageIDs, device: device)
    }

    nonisolated static func usbStoredProfileDPIWriteSnapshot(requested dpi: OnboardDPIProfileSnapshot, slotContext context: OnboardDPIProfileSnapshot?) -> OnboardDPIProfileSnapshot {
        guard let context, dpi.pairs.count < DeviceProfiles.maximumDpiStageCount, context.pairs.count == DeviceProfiles.maximumDpiStageCount else { return dpi }

        let rowCount = DeviceProfiles.maximumDpiStageCount
        var pairs = Array(dpi.pairs.prefix(rowCount))
        let hiddenRowPair = pairs.last ?? context.pairs.first ?? DpiPair(x: 800, y: 800)
        while pairs.count < rowCount { pairs.append(hiddenRowPair) }
        let stageIDs = context.stageIDs.isEmpty ? dpi.stageIDs : context.stageIDs
        let contextActive = context.activeStage.map { max(0, min(rowCount - 1, $0)) }
        let requestedActive = dpi.activeStage.map { max(0, min(max(0, dpi.pairs.count - 1), $0)) }
        let requestedScalar = dpi.scalar ?? requestedActive.flatMap { dpi.pairs.indices.contains($0) ? dpi.pairs[$0] : nil }

        // USB create/assign gives the slot a firmware stage table before we rewrite
        // content. V3 Pro USB rejects reduced local profiles if that rewrite resets
        // the stored active token, so keep the slot token and IDs while replacing all
        // physical rows. Hidden rows duplicate the last logical stage so stale slot
        // values cannot reappear if the device cycles through the fixed stored table.
        return OnboardDPIProfileSnapshot(scalar: requestedScalar ?? pairs.first, activeStage: contextActive ?? requestedActive, pairs: pairs, stageIDs: stageIDs, marker: dpi.marker ?? context.marker)
    }

    func setDPIStages(_ session: USBHIDControlSession, _ device: MouseDevice, stages: [Int], activeStage: Int, stagePairs: [DpiPair]? = nil, stageIDs: [UInt8]? = nil) throws -> Bool {
        let pairs = stagePairs ?? stages.map { DpiPair(x: $0, y: $0) }
        if device.profile_id?.isBasiliskV4HyperspeedFamily == true { return try setBasiliskV4USBStages(session, device, active: activeStage, pairs: pairs) }
        guard let args = Self.usbDPIStageWriteArgs(profileID: 0x01, activeStage: activeStage, pairs: pairs, stageIDs: stageIDs, device: device) else { return false }

        guard let r = try perform(session, device, classID: 0x04, cmdID: 0x06, size: 0x26, args: args) else { return false }
        return r[0] == 0x02
    }

    private func setBasiliskV4USBStages(_ session: USBHIDControlSession, _ device: MouseDevice, active: Int, pairs: [DpiPair]) throws -> Bool {
        let key = USBHIDSupport.deviceIdentityToken(session.device)
        guard let read = try perform(session, device, classID: 4, cmdID: 0x86, size: 38, args: [1]), read[0] == 2, let baseline = USBHIDProtocol.basiliskV4DPIBaseline(payload: Array(read[8..<46]), previous: usbV4DPIBaselinesByHandle[key]),
            let args = USBHIDProtocol.basiliskV4DPIWriteArgs(baseline: baseline, active: active, pairs: pairs)
        else { throw BridgeError.commandFailed("A complete USB DPI baseline is required before changing this device") }
        guard let reply = try perform(session, device, classID: 4, cmdID: 6, size: 38, args: args), reply[0] == 2 else { return false }
        usbV4DPIBaselinesByHandle[key] = args
        guard let readback = try perform(session, device, classID: 4, cmdID: 0x86, size: 38, args: [1]), readback[0] == 2 else { return false }
        return Array(readback[8..<(11 + pairs.count * 7)]) == Array(args.prefix(3 + pairs.count * 7))
    }

    func parseUSBDpiStageSnapshotResponse(_ response: [UInt8], device: MouseDevice? = nil) -> USBDpiStageSnapshot? {
        guard response.count >= 12, response[0] == 0x02 else { return nil }

        // USB response layout for 0x04:0x86:
        //   response[8]  = storage
        //   response[9]  = active stage ID token
        //   response[10] = stage count
        //   response[11...] = stage rows (7 bytes each)
        let activeRaw = Int(response[9])
        let count = DeviceProfiles.clampDpiStageCount(Int(response[10]))
        var values: [Int] = []
        var pairs: [DpiPair] = []
        var stageIDs: [UInt8] = []

        for index in 0..<count {
            let offset = 11 + (index * 7)
            guard offset + 6 < response.count else { break }
            let stageID = response[offset]
            let dpiX = (Int(response[offset + 1]) << 8) | Int(response[offset + 2])
            let dpiY = (Int(response[offset + 3]) << 8) | Int(response[offset + 4])
            stageIDs.append(stageID)
            values.append(DeviceProfiles.clampDPI(dpiX, device: device))
            pairs.append(DpiPair(x: DeviceProfiles.clampDPI(dpiX, device: device), y: DeviceProfiles.clampDPI(dpiY, device: device)))
        }

        guard !values.isEmpty else { return nil }

        while values.count < count {
            let fallback = pairs.last ?? DpiPair(x: values.last ?? 800, y: values.last ?? 800)
            values.append(fallback.x)
            pairs.append(fallback)
            stageIDs.append(stageIDs.last.map { $0 &+ 1 } ?? UInt8(stageIDs.count))
        }

        let active = usbResolveStageIndex(activeRaw: activeRaw, stageIDs: Array(stageIDs.prefix(count)), count: count)
        return USBDpiStageSnapshot(active: active, values: Array(values.prefix(count)), pairs: Array(pairs.prefix(count)), stageIDs: Array(stageIDs.prefix(count)))
    }

    func getPollRate(_ session: USBHIDControlSession, _ device: MouseDevice) throws -> Int? {
        let encoding = usbDeviceProfile(for: device)?.usbPollRateProtocol ?? .standard
        let command = USBHIDProtocol.pollRateReadCommand(encoding: encoding)
        guard let response = try perform(session, device, classID: 0, cmdID: command.commandID, size: command.size, args: command.args) else { return nil }
        return USBHIDProtocol.pollRate(from: response, encoding: encoding)
    }

    func setPollRate(_ session: USBHIDControlSession, _ device: MouseDevice, value: Int) throws -> Bool {
        let profile = usbDeviceProfile(for: device)
        let encoding = profile?.usbPollRateProtocol ?? .standard
        guard (profile?.supportedPollRates ?? [125, 500, 1000]).contains(value), let command = USBHIDProtocol.pollRateWriteCommand(hz: value, encoding: encoding) else { return false }
        guard let response = try perform(session, device, classID: 0, cmdID: command.commandID, size: command.size, args: command.args), response[0] == 2 else { return false }
        return profile?.verifiesUSBPollRateWrite == true ? try getPollRate(session, device) == value : true
    }

    func getIdleTime(_ session: USBHIDControlSession, _ device: MouseDevice) throws -> Int? {
        guard let r = try perform(session, device, classID: 0x07, cmdID: 0x83, size: 0x02), r[0] == 0x02 else { return nil }
        return (Int(r[8]) << 8) | Int(r[9])
    }

    func setIdleTime(_ session: USBHIDControlSession, _ device: MouseDevice, seconds: Int) throws -> Bool {
        let clamped = max(60, min(900, seconds))
        let args: [UInt8] = [UInt8((clamped >> 8) & 0xFF), UInt8(clamped & 0xFF)]
        guard let r = try perform(session, device, classID: 0x07, cmdID: 0x03, size: 0x02, args: args), r[0] == 2 else { return false }
        return device.profile_id?.isBasiliskV4HyperspeedFamily == true ? try getIdleTime(session, device) == clamped : true
    }

    func readUSBBattery(device: MouseDevice) async throws -> BatteryTelemetry? {
        guard device.transport == .usb else { return nil }
        try await deferUSBReconnectReadIfNeeded(deviceID: device.id, operation: "battery")
        guard let session = sessionFor(device: device) else { throw BridgeError.commandFailed("Device not available") }
        return try session.withExclusiveDeviceAccess {
            guard let battery = try getBattery(session, device) else { return nil }
            return BatteryTelemetry(percent: battery.0, charging: battery.1)
        }
    }

    func getBattery(_ session: USBHIDControlSession, _ device: MouseDevice) throws -> (Int, Bool?)? {
        let response = try perform(session, device, classID: 0x07, cmdID: 0x80, size: 0x02)
        let percent = response.flatMap(USBHIDProtocol.parseBatteryLevelPercent)
        logUSBPowerResponse(device: device, command: "07:80", response: response, value: percent.map(String.init))
        guard let percent else { return nil }
        let charging = try getChargingStatus(session, device)
        return (percent, charging)
    }

    /// Charging is reported by a separate misc command (`0x07:0x84`). The battery-level response's
    /// first argument is unused on modern mice, so reading it always returned "not charging".
    /// Returns nil when the device rejects the command.
    func getChargingStatus(_ session: USBHIDControlSession, _ device: MouseDevice) throws -> Bool? {
        let response = try perform(session, device, classID: 0x07, cmdID: 0x84, size: 0x02)
        let charging = response.flatMap(USBHIDProtocol.parseChargingStatus)
        logUSBPowerResponse(device: device, command: "07:84", response: response, value: charging.map(String.init))
        return charging
    }

    private func logUSBPowerResponse(device: MouseDevice, command: String, response: [UInt8]?, value: String?) {
        guard AppLog.currentLevel == .debug else { return }
        let headerLength = 8
        let powerPayloadLength = 2
        let report = response.map { $0.prefix(headerLength + powerPayloadLength).map { String(format: "%02x", $0) }.joined(separator: " ") } ?? "nil"
        AppLog.debug("Bridge", "usbBattery device=\(device.id) command=\(command) report=\(report) value=\(value ?? "nil")")
    }

    func getSerial(_ session: USBHIDControlSession, _ device: MouseDevice) throws -> String? {
        guard let r = try perform(session, device, classID: 0x00, cmdID: 0x82, size: 0x16), r[0] == 0x02 else { return nil }
        let raw = Data(r[8..<30])
        let s = String(data: raw, encoding: .ascii)?.trimmingCharacters(in: .controlCharacters.union(.whitespacesAndNewlines))
        return s?.isEmpty == false ? s : nil
    }

    func getFirmware(_ session: USBHIDControlSession, _ device: MouseDevice) throws -> String? {
        guard let r = try perform(session, device, classID: 0x00, cmdID: 0x81, size: 0x02), r[0] == 0x02 else { return nil }
        return "\(r[8]).\(r[9])"
    }

    func getDeviceMode(_ session: USBHIDControlSession, _ device: MouseDevice) throws -> (Int, Int)? {
        guard let r = try perform(session, device, classID: 0x00, cmdID: 0x84, size: 0x02), r[0] == 0x02 else { return nil }
        return (Int(r[8]), Int(r[9]))
    }

    func setDeviceMode(_ session: USBHIDControlSession, _ device: MouseDevice, mode: Int, param: Int = 0x00) throws -> Bool {
        let modeRaw: UInt8 = mode == 0x03 ? 0x03 : 0x00
        let args: [UInt8] = [modeRaw, UInt8(param & 0xFF)]
        guard let r = try perform(session, device, classID: 0x00, cmdID: 0x04, size: 0x02, args: args) else { return false }
        return r[0] == 0x02
    }

    func getLowBatteryThreshold(_ session: USBHIDControlSession, _ device: MouseDevice) throws -> Int? {
        guard let r = try perform(session, device, classID: 0x07, cmdID: 0x81, size: 0x01), r[0] == 0x02 else { return nil }
        return Int(r[8])
    }

    func setLowBatteryThreshold(_ session: USBHIDControlSession, _ device: MouseDevice, thresholdRaw: Int) throws -> Bool {
        let clamped = UInt8(max(0x0C, min(0x3F, thresholdRaw)))
        guard let r = try perform(session, device, classID: 0x07, cmdID: 0x01, size: 0x01, args: [clamped]), r[0] == 2 else { return false }
        return device.profile_id?.isBasiliskV4HyperspeedFamily == true ? try getLowBatteryThreshold(session, device) == Int(clamped) : true
    }

    func getScrollMode(_ session: USBHIDControlSession, _ device: MouseDevice, profileID: Int = 1) throws -> Int? {
        let args: [UInt8] = [UInt8(max(0, min(255, profileID))), 0x00]
        guard let r = try perform(session, device, classID: 0x02, cmdID: 0x94, size: 0x02, args: args), r[0] == 0x02 else { return nil }
        return Int(r[9])
    }

    func setScrollMode(_ session: USBHIDControlSession, _ device: MouseDevice, mode: Int, profileID: Int = 1) throws -> Bool {
        let modeRaw: UInt8 = mode == 1 ? 0x01 : 0x00
        let args: [UInt8] = [UInt8(max(0, min(255, profileID))), modeRaw]
        guard let r = try perform(session, device, classID: 0x02, cmdID: 0x14, size: 0x02, args: args) else { return false }
        return r[0] == 0x02
    }

    func getScrollAcceleration(_ session: USBHIDControlSession, _ device: MouseDevice, profileID: Int = 1) throws -> Bool? {
        let args: [UInt8] = [UInt8(max(0, min(255, profileID))), 0x00]
        guard let r = try perform(session, device, classID: 0x02, cmdID: 0x96, size: 0x02, args: args), r[0] == 0x02 else { return nil }
        return r[9] != 0
    }

    func setScrollAcceleration(_ session: USBHIDControlSession, _ device: MouseDevice, enabled: Bool, profileID: Int = 1) throws -> Bool {
        let args: [UInt8] = [UInt8(max(0, min(255, profileID))), enabled ? 0x01 : 0x00]
        guard let r = try perform(session, device, classID: 0x02, cmdID: 0x16, size: 0x02, args: args) else { return false }
        return r[0] == 0x02
    }

    func getScrollSmartReel(_ session: USBHIDControlSession, _ device: MouseDevice, profileID: Int = 1) throws -> Bool? {
        let args: [UInt8] = [UInt8(max(0, min(255, profileID))), 0x00]
        guard let r = try perform(session, device, classID: 0x02, cmdID: 0x97, size: 0x02, args: args), r[0] == 0x02 else { return nil }
        return r[9] != 0
    }

    func getOnboardProfileInfo(_ session: USBHIDControlSession, _ device: MouseDevice) throws -> (active: Int, count: Int)? {
        guard device.onboard_profile_count > 1 else { return (active: 1, count: 1) }
        if let profile = usbDeviceProfile(for: device), profile.supportsMappedOnboardProfileCRUD {
            guard let inventoryResponse = try perform(session, device, classID: 0x05, cmdID: 0x81, size: 0x00), let inventory = USBHIDProtocol.onboardProfileInventory(from: inventoryResponse) else { return nil }
            guard let active = try usbReadActiveOnboardProfileID(session, device), (1...profile.onboardProfileCount).contains(active) else { return nil }
            return (active: active, count: max(Int(inventory.maxProfileID), profile.onboardProfileCount))
        }
        guard let summary = try perform(session, device, classID: 0x00, cmdID: 0x87, size: 0x00), summary[0] == 0x02 else { return nil }
        return (active: max(1, Int(summary[8])), count: max(1, Int(summary[10])))
    }

    func setScrollSmartReel(_ session: USBHIDControlSession, _ device: MouseDevice, enabled: Bool, profileID: Int = 1) throws -> Bool {
        let args: [UInt8] = [UInt8(max(0, min(255, profileID))), enabled ? 0x01 : 0x00]
        guard let r = try perform(session, device, classID: 0x02, cmdID: 0x17, size: 0x02, args: args) else { return false }
        return r[0] == 0x02
    }

    nonisolated func usbDeviceProfile(for device: MouseDevice) -> DeviceProfile? { DeviceProfiles.resolve(vendorID: device.vendor_id, productID: device.product_id, transport: device.transport) }

    nonisolated func usbLightingLEDIDs(for device: MouseDevice, override: [UInt8]? = nil) -> [UInt8] {
        let ids = override ?? usbDeviceProfile(for: device)?.allUSBLightingLEDIDs ?? [0x01]
        return ids.isEmpty ? [0x01] : ids
    }

    nonisolated func usbBrightnessLEDIDs(for device: MouseDevice) -> [UInt8] {
        guard let profile = usbDeviceProfile(for: device) else { return usbLightingLEDIDs(for: device) }
        return profile.allUSBBrightnessLEDIDs
    }

    nonisolated func usbBrightnessReadLEDIDs(for device: MouseDevice) -> [UInt8] {
        guard let profile = usbDeviceProfile(for: device) else { return usbLightingLEDIDs(for: device) }
        return profile.allUSBBrightnessReadLEDIDs
    }

    func getScrollLEDBrightness(_ session: USBHIDControlSession, _ device: MouseDevice) throws -> Int? { try readUSBBrightness(device: device) { ledID in try perform(session, device, classID: 0x0F, cmdID: 0x84, size: 0x03, args: [0x01, ledID]) } }

    nonisolated func readUSBBrightness(device: MouseDevice, readResponse: (UInt8) throws -> [UInt8]?) rethrows -> Int? {
        var values: [Int] = []
        for ledID in usbBrightnessReadLEDIDs(for: device) {
            guard let response = try readResponse(ledID), response[0] == 0x02 else { continue }
            values.append(Int(response[10]))
        }
        return values.max()
    }

    func setScrollLEDBrightness(_ session: USBHIDControlSession, _ device: MouseDevice, value: Int) throws -> Bool {
        let v = UInt8(max(0, min(255, value)))
        var wroteAny = false
        for ledID in usbBrightnessLEDIDs(for: device) {
            let args: [UInt8] = [0x01, ledID, v]
            guard let r = try perform(session, device, classID: 0x0F, cmdID: 0x04, size: 0x03, args: args), r[0] == 0x02 else { return false }
            wroteAny = true
        }
        if wroteAny, usbDeviceProfile(for: device)?.verifiesUSBBrightnessWrite == true { return try getScrollLEDBrightness(session, device) == Int(v) }
        return wroteAny
    }

    func setScrollLEDEffect(_ session: USBHIDControlSession, _ device: MouseDevice, effect: LightingEffectPatch, ledIDs: [UInt8]? = nil) throws -> Bool {
        if device.profile_id?.isBasiliskV4HyperspeedFamily == true, usbDeviceProfile(for: device)?.supportedLightingEffects.contains(effect.kind) != true { return false }
        var wroteAny = false
        let targets = usbLightingLEDIDs(for: device, override: ledIDs)
        AppLog.debug("Bridge", "setScrollLEDEffect device=\(device.id) kind=\(effect.kind.rawValue) requested=\(ledIDs.map { $0.map(String.init).joined(separator: ",") } ?? "nil") targets=\(targets.map(String.init).joined(separator: ","))")
        for target in targets {
            let ledID = usbDeviceProfile(for: device)?.usbEffectLEDID(for: effect.kind, target: target) ?? target
            let args = BLEVendorProtocol.buildScrollLEDEffectArgs(effect: effect, ledID: ledID)
            guard let r = try perform(session, device, classID: 0x0F, cmdID: 0x02, size: UInt8(max(0, min(255, args.count))), args: args), r[0] == 0x02 else {
                AppLog.debug("Bridge", "setScrollLEDEffect led=0x\(String(format: "%02x", ledID)) FAILED args=\(args.map { String(format: "%02x", $0) }.joined(separator: " "))")
                return false
            }
            if device.profile_id?.isBasiliskV4HyperspeedFamily == true { guard let readback = try perform(session, device, classID: 15, cmdID: 0x82, size: 12, args: [1, ledID]), USBHIDProtocol.basiliskV4LightingWriteMatches(response: readback, args: args) else { return false } }
            AppLog.debug("Bridge", "setScrollLEDEffect led=0x\(String(format: "%02x", ledID)) ok")
            wroteAny = true
        }
        return wroteAny
    }

    func setUSBLightingCustomFrame(_ session: USBHIDControlSession, _ device: MouseDevice, frame: USBLightingFramePatch) throws -> Bool {
        let args = USBHIDProtocol.lightingCustomFrameArgs(storage: frame.storage, row: frame.row, startColumn: frame.startColumn, colors: frame.colors)
        guard let r = try perform(session, device, classID: 0x0F, cmdID: 0x03, size: UInt8(max(0, min(255, args.count))), args: args, responseAttempts: 8, responseDelayUs: 1_000) else { return false }
        return r[0] == 0x02
    }

    // All frame sources pass here, including auto-start, wake recovery and an already running animation.
    func writeReachableUSBLightingFrame(deviceID: String, interfaceID: String, probe: () throws -> Bool, write: () throws -> Bool) throws -> Bool {
        guard usbReconnectSettleUntilByDeviceID[deviceID] == nil else { throw BridgeError.usbMouseUnavailable }
        do {
            let needsVerification = verifiedLightingInterfaceByDeviceID[deviceID] != interfaceID
            if needsVerification { guard try probe() else { throw BridgeError.usbMouseUnavailable } }
            let accepted = try write()
            if accepted && needsVerification { AppLog.debug("Bridge", "software lighting first frame accepted device=\(deviceID) interface=\(interfaceID)") }
            verifiedLightingInterfaceByDeviceID[deviceID] = accepted ? interfaceID : nil
            return accepted
        } catch {
            verifiedLightingInterfaceByDeviceID.removeValue(forKey: deviceID)
            throw error
        }
    }

    func writeSoftwareLightingFrame(device: MouseDevice, frame: USBLightingFramePatch) async throws {
        guard device.transport == .usb, let layout = device.softwareLightingFrameLayout else { throw BridgeError.commandFailed("Software lighting frames are not supported for this device") }
        guard !frame.colors.isEmpty, frame.colors.count <= layout.cellCount else { throw BridgeError.commandFailed("Software lighting frame must contain 1...\(layout.cellCount) cells") }

        try requireHIDAccess()
        guard usbReconnectSettleUntilByDeviceID[device.id] == nil else { throw BridgeError.usbMouseUnavailable }
        let orderedSessions = sessionsFor(device: device).filter(\.supportsControlReports)
        guard !orderedSessions.isEmpty else {
            if managerAccessDenied { throw BridgeError.commandFailed("USB HID access denied by macOS. Enable Input Monitoring for OpenSnek " + "(or Terminal/Xcode when running via swift run/Xcode), then relaunch.") }
            throw BridgeError.commandFailed("Device not available")
        }

        var firstError: Error?
        var sawRejectedWrite = false
        for (index, session) in orderedSessions.enumerated() {
            do {
                let succeeded = try session.withExclusiveDeviceAccess {
                    try writeReachableUSBLightingFrame(deviceID: device.id, interfaceID: USBHIDSupport.deviceIdentityToken(session.device), probe: { try usbTelemetryIsReachable(session, device) }, write: { try setUSBLightingCustomFrame(session, device, frame: frame) })
                }
                guard succeeded else {
                    sawRejectedWrite = true
                    session.invalidateCachedTransaction()
                    continue
                }
                if index > 0 { AppLog.debug("Bridge", "software lighting switched to alternate USB session index=\(index) device=\(device.id)") }
                deviceSessions[device.id] = session
                return
            } catch {
                if firstError == nil { firstError = error }
                AppLog.debug("Bridge", "software lighting USB session failed device=\(device.id): \(error.localizedDescription)")
            }
        }

        deviceSessions[device.id]?.invalidateCachedTransaction()
        if let firstError {
            if Self.isUSBTelemetryUnavailableError(firstError), await usbDeviceIsAbsentAfterDiscoveryRefresh(device: device, operation: "software-lighting-frame") { throw BridgeError.commandFailed("Device not available") }
            throw firstError
        }
        if sawRejectedWrite {
            let availability = try await usbControlAvailability(device: device)
            switch availability {
            case .receiverPresentMouseReachable, .unknown: break
            case .receiverPresentMouseUnavailable: throw BridgeError.usbMouseUnavailable
            case .receiverAbsent: throw BridgeError.commandFailed("Device not available")
            case .noControlInterface: throw BridgeError.usbNoControlInterface
            }
        }
        throw BridgeError.commandFailed("Failed to write software lighting frame")
    }

    func writableUSBButtonSlots(for device: MouseDevice) -> [UInt8] {
        let layout = device.button_layout
        let slots = layout?.writableSlots ?? ButtonSlotDescriptor.defaults.map(\.slot)
        return slots.map { UInt8(max(0, min(255, $0))) }
    }

    func projectUSBButtonProfileToDirectLayer(_ session: USBHIDControlSession, _ device: MouseDevice, profile: UInt8) throws -> Bool {
        let slots = writableUSBButtonSlots(for: device)
        guard !slots.isEmpty else { return false }

        for slot in slots {
            guard let block = try getButtonBindingUSBRaw(session, device, profile: profile, slot: slot, hypershift: 0x00) else { return false }
            guard try setButtonBindingUSBRaw(session, device, request: USBRawButtonBindingWrite(profile: 0x00, slot: slot, hypershift: 0x00, functionBlock: block)) else { return false }
        }

        return true
    }

    func duplicateUSBButtonProfile(_ session: USBHIDControlSession, _ device: MouseDevice, sourceProfile: UInt8, targetProfile: UInt8) throws -> Bool {
        let slots = writableUSBButtonSlots(for: device)
        guard !slots.isEmpty else { return false }

        for slot in slots {
            guard let block = try getButtonBindingUSBRaw(session, device, profile: sourceProfile, slot: slot, hypershift: 0x00) else { return false }
            guard try setButtonBindingUSBRaw(session, device, request: USBRawButtonBindingWrite(profile: targetProfile, slot: slot, hypershift: 0x00, functionBlock: block)) else { return false }
        }

        return true
    }

    func resetUSBButtonProfile(_ session: USBHIDControlSession, _ device: MouseDevice, profile: UInt8) throws -> Bool {
        let slots = writableUSBButtonSlots(for: device)
        guard !slots.isEmpty else { return false }

        let defaultBlocks = ButtonBindingSupport.completeDefaultUSBFunctionBlocks(for: slots.map(Int.init), profileID: device.profile_id)
        guard let defaultBlocks else { return false }

        for slot in slots {
            guard let block = defaultBlocks[Int(slot)] else { return false }
            guard try setButtonBindingUSBRaw(session, device, request: USBRawButtonBindingWrite(profile: profile, slot: slot, functionBlock: block)) else { return false }
        }

        return true
    }

    func setButtonBindingUSBRaw(_ session: USBHIDControlSession, _ device: MouseDevice, request: USBRawButtonBindingWrite) throws -> Bool {
        guard request.functionBlock.count == 7 else { return false }
        let args = request.arguments
        let transactionID = usbDeviceProfile(for: device)?.usbButtonWriteTransactionID(forSlot: Int(request.slot))
        guard let r = try perform(session, device, classID: 0x02, cmdID: 0x0C, size: UInt8(args.count), args: args, transactionID: transactionID, responseAttempts: 12, responseDelayUs: 40_000) else { return false }
        guard r[0] == 2 else { return false }
        if let profile = usbDeviceProfile(for: device), profile.verifiesUSBButtonWrite {
            let readLayer: UInt8 = profile.readsUSBButtonFlagFromPrimaryLayer ? 0 : request.hypershift
            return try getButtonBindingUSBRaw(session, device, profile: request.profile, slot: request.slot, hypershift: readLayer, expectedStoredFlag: request.hypershift) == request.functionBlock
        }
        return true
    }

    func setButtonBindingUSB(_ session: USBHIDControlSession, _ device: MouseDevice, request: USBButtonBindingWrite) throws -> Bool {
        let profile = usbDeviceProfile(for: device)
        if let profile, !profile.buttonLayout.isEditable(request.slot) { return false }
        guard let bindingKind = ButtonBindingKind(rawValue: request.kind) else { return false }
        guard bindingKind != .default || ButtonBindingSupport.supportsDefaultRestore(for: request.slot, profileID: device.profile_id) else { return false }
        let draft = ButtonBindingDraft(kind: bindingKind, hidKey: request.hidKey, hidModifiers: request.hidModifiers, turboEnabled: request.turboEnabled && bindingKind.supportsTurbo, turboRate: request.turboRate, clutchDPI: request.clutchDPI)
        let functionBlock = ButtonBindingSupport.usbFunctionBlockForWrite(slot: request.slot, draft: draft, profileID: device.profile_id)
        let clampedSlot = UInt8(max(0, min(255, request.slot)))

        let clampedPersistentProfile = UInt8(OnboardProfileLimits.clampPersistentProfileID(request.persistentProfile))

        let wrotePersistent: Bool
        if request.writePersistentLayer {
            wrotePersistent = try setButtonBindingUSBRaw(session, device, request: USBRawButtonBindingWrite(profile: clampedPersistentProfile, slot: clampedSlot, functionBlock: functionBlock))
            guard wrotePersistent else { return false }
        } else {
            wrotePersistent = false
        }
        let wroteDirect: Bool
        if request.writeDirectLayer { wroteDirect = try setButtonBindingUSBRaw(session, device, request: USBRawButtonBindingWrite(profile: 0x00, slot: clampedSlot, functionBlock: functionBlock)) } else { wroteDirect = false }
        return Self.usbButtonWriteSucceeded(writePersistentLayer: request.writePersistentLayer, writeDirectLayer: request.writeDirectLayer, wrotePersistent: wrotePersistent, wroteDirect: wroteDirect)
    }

    func getButtonBindingUSBRaw(_ session: USBHIDControlSession, _ device: MouseDevice, profile: UInt8, slot: UInt8, hypershift: UInt8, expectedStoredFlag: UInt8? = nil) throws -> [UInt8]? {
        var args: [UInt8] = [profile, slot, hypershift]
        args.append(contentsOf: [UInt8](repeating: 0x00, count: 7))
        guard let response = try perform(session, device, classID: 0x02, cmdID: 0x8C, size: UInt8(args.count), args: args, responseAttempts: 12, responseDelayUs: 40_000), response[0] == 0x02 else { return nil }

        return ButtonBindingSupport.extractUSBFunctionBlock(response: response, profile: profile, slot: slot, hypershift: hypershift, profileID: usbDeviceProfile(for: device)?.id ?? device.profile_id, expectedStoredFlag: expectedStoredFlag)
    }
}
