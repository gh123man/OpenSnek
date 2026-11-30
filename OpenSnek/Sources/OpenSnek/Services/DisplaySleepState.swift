import CoreGraphics
import Foundation

/// Shares the runtime's display state with lighting actors without another power observer.
final class DisplaySleepState: @unchecked Sendable {
    /// A monotonic effect clock that excludes time spent with the displays asleep.
    struct Snapshot: Sendable {
        let isAsleep: Bool
        let hardwareAccessPaused: Bool
        let awakeTime: TimeInterval
    }

    private let lock = NSLock()
    private let uptime: @Sendable () -> TimeInterval
    private var permissionCheckBlocksHardware = false
    private var asleepSince: TimeInterval?
    private var elapsedSleep: TimeInterval = 0

    init(uptime: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) { self.uptime = uptime }

    static func allOnlineDisplaysAreAsleep() -> Bool {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return false }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(UInt32(displays.count), &displays, &count) == .success, count > 0 else { return false }
        return displays.prefix(Int(count)).allSatisfy { CGDisplayIsAsleep($0) != 0 }
    }

    func setAsleep(_ asleep: Bool) {
        lock.lock()
        defer { lock.unlock() }
        let now = uptime()
        if asleep {
            if asleepSince == nil { asleepSince = now }
        } else if let since = asleepSince {
            elapsedSleep += now - since
            asleepSince = nil
        }
    }

    func setPermissionCheckBlocksHardware(_ blocked: Bool) { lock.withLock { permissionCheckBlocksHardware = blocked } }

    func snapshot() -> Snapshot {
        lock.lock()
        defer { lock.unlock() }
        return Snapshot(isAsleep: asleepSince != nil, hardwareAccessPaused: asleepSince != nil || permissionCheckBlocksHardware, awakeTime: (asleepSince ?? uptime()) - elapsedSleep)
    }
}

/// Local lighting consumes the runtime's state; remote clients do not forward power events.
protocol DisplaySleepStateReceivingBackend: DeviceBackend { func setDisplaySleepState(_ state: DisplaySleepState) async }
