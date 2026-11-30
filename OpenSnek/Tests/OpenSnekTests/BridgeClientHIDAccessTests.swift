import Foundation
import XCTest
import OpenSnekHardware
@testable import OpenSnek

/// Exercises terminal permission denial without opening HID devices or BLE connections.
final class BridgeClientHIDAccessTests: XCTestCase {
    func testDenialIsTerminalUntilPermissionStatusChanges() async throws {
        let client = BridgeClient(startHIDMonitoring: false, inputMonitoringAccess: { false })
        let attempts = await client.exerciseDeniedHIDOperations()
        XCTAssertEqual(attempts, 1)

        let status = await client.hidAccessStatus(forceRefresh: true)
        XCTAssertTrue(status.isDenied)
        XCTAssertEqual(status.detail, PermissionSupport.hidAccessDeniedMessage)

        await client.refreshHIDAccessDenial(inputMonitoringGranted: false)
        let stillDenied = await client.inputMonitoringDenied
        XCTAssertTrue(stillDenied)
        await client.refreshHIDAccessDenial(inputMonitoringGranted: true)
        let response = try await client.performHIDOperation { 42 }
        XCTAssertEqual(response, 42)
        // A new denial after a grant is a new event, not a permanently disabled bridge.
        let nextAttempts = await client.exerciseDeniedHIDOperations()
        XCTAssertEqual(nextAttempts, 1)
    }

    func testRecoverableErrorsAndProtectedInterfaceRefusalsDoNotLatchDenial() async {
        let client = BridgeClient(startHIDMonitoring: false, inputMonitoringAccess: { true })
        let attempts = await client.exerciseDeniedHIDOperations()
        XCTAssertEqual(attempts, 3)
        let denied = await client.inputMonitoringDenied
        XCTAssertFalse(denied)

        let ungrantedClient = BridgeClient(startHIDMonitoring: false, inputMonitoringAccess: { false })
        let recoverableAttempts = await ungrantedClient.exerciseRecoverableHIDOperations()
        XCTAssertEqual(recoverableAttempts, 3)
        let recoverableDenied = await ungrantedClient.inputMonitoringDenied
        XCTAssertFalse(recoverableDenied)
    }

    func testDeniedUSBOperationNeverReachesBluetoothTransportOrDiscovery() async {
        let client = BridgeClient(startHIDMonitoring: false, inputMonitoringAccess: { false })
        _ = await client.exerciseDeniedHIDOperations()
        let exchanges = await client.exerciseBluetoothExchanges()
        XCTAssertEqual(exchanges, 0)
        do {
            _ = try await client.listDevices()
            XCTFail("Denied discovery must not fall back to Bluetooth")
        } catch { XCTAssertEqual(error.localizedDescription, PermissionSupport.hidAccessDeniedMessage) }
    }

    func testQueuedBluetoothExchangeChecksDenialAgainAfterAcquiringLock() async throws {
        let client = BridgeClient(startHIDMonitoring: false, inputMonitoringAccess: { false })
        await client.btAcquireExchangeLock()
        let queued = Task { await client.exerciseBluetoothExchanges() }
        for _ in 0..<1000 {
            if await !client.btExchangeWaiters.isEmpty { break }
            await Task.yield()
        }
        let hasWaiter = await !client.btExchangeWaiters.isEmpty
        XCTAssertTrue(hasWaiter)
        _ = await client.exerciseDeniedHIDOperations()
        await client.btReleaseExchangeLock()
        let exchanges = await queued.value
        XCTAssertEqual(exchanges, 0)
    }
}

/// Supplies hardware-free operations on the bridge actor.
private extension BridgeClient {
    func exerciseDeniedHIDOperations() -> Int {
        var attempts = 0
        for _ in 0..<3 {
            do {
                try performHIDOperation {
                    attempts += 1
                    throw BridgeError.commandFailed("USB HID access denied. Grant Input Monitoring and relaunch.")
                }
                XCTFail("Expected access denial")
            } catch { XCTAssertTrue(error.localizedDescription.contains("USB HID access denied")) }
        }
        return attempts
    }

    func exerciseRecoverableHIDOperations() -> Int {
        var attempts = 0
        for _ in 0..<3 {
            do {
                try performHIDOperation {
                    attempts += 1
                    throw BridgeError.commandFailed("Device not available")
                }
                XCTFail("Expected unavailable device")
            } catch { XCTAssertEqual(error.localizedDescription, "Device not available") }
        }
        return attempts
    }

    func exerciseBluetoothExchanges() async -> Int {
        var exchanges = 0
        for _ in 0..<3 {
            do {
                _ = try await performBluetoothExchange {
                    exchanges += 1
                    return []
                }
            } catch { XCTAssertEqual(error.localizedDescription, PermissionSupport.hidAccessDeniedMessage) }
        }
        return exchanges
    }
}
