import XCTest
import OpenSnekHardware
@testable import OpenSnek

/// Exercises permission-status publication without HID opens or Bluetooth connections.
final class LocalBridgeBackendHIDAccessTests: XCTestCase {
    func testHeartbeatMakesNoAttemptWhileDeniedAndResumesOnlyAfterStatusRearm() async throws {
        let client = BridgeClient(startHIDMonitoring: false, inputMonitoringAccess: { false })
        let backend = LocalBridgeBackend(client: client)
        await client.recordHIDAccessDenial()
        let deniedAttempts = try await backend.exerciseHeartbeatProbes()
        XCTAssertEqual(deniedAttempts, 0)
        await client.refreshHIDAccessDenial(inputMonitoringGranted: false)
        let unchangedAttempts = try await backend.exerciseHeartbeatProbes()
        XCTAssertEqual(unchangedAttempts, 0)
        await client.refreshHIDAccessDenial(inputMonitoringGranted: true)
        let resumedAttempts = try await backend.exerciseHeartbeatProbes()
        XCTAssertEqual(resumedAttempts, 3)

        let terminalResult = try await backend.readSoftwareLightingUSBHeartbeatAvailability {
            await client.recordHIDAccessDenial()
            throw BridgeError.commandFailed(PermissionSupport.hidAccessDeniedMessage)
        }
        XCTAssertNil(terminalResult)
        await client.refreshHIDAccessDenial(inputMonitoringGranted: true)
        do {
            _ = try await backend.readSoftwareLightingUSBHeartbeatAvailability { throw BridgeError.commandFailed("Receiver absent") }
            XCTFail("Recoverable errors must not be swallowed")
        } catch { XCTAssertEqual(error.localizedDescription, "Receiver absent") }
    }

    func testStatusPublicationIsAdditiveAndIdenticalStatusIsANoOp() async throws {
        let client = BridgeClient(startHIDMonitoring: false, inputMonitoringAccess: { false })
        await client.recordHIDAccessDenial()
        let backend = LocalBridgeBackend(client: client)
        let stream = await backend.stateUpdates()
        var updates = stream.makeAsyncIterator()

        let denied = await backend.hidAccessStatus(forceRefresh: false)
        let duplicateDenied = await backend.publishHIDAccessStatusIfChanged(denied)
        XCTAssertFalse(duplicateDenied)
        let first = await updates.next()
        guard case .hidAccessStatus(let receivedDenied) = first else {
            XCTFail("Expected permission status update")
            return
        }
        XCTAssertEqual(receivedDenied, denied)

        let granted = HIDAccessStatus(authorization: .granted, hostLabel: denied.hostLabel, bundleIdentifier: denied.bundleIdentifier, detail: nil)
        let changed = await backend.publishHIDAccessStatusIfChanged(granted)
        let duplicateGranted = await backend.publishHIDAccessStatusIfChanged(granted)
        XCTAssertTrue(changed)
        XCTAssertFalse(duplicateGranted)
        let second = await updates.next()
        guard case .hidAccessStatus(let receivedGranted) = second else {
            XCTFail("Expected changed permission status update")
            return
        }
        XCTAssertEqual(receivedGranted, granted)

        let data = try BackendCodec.encode(BackendStateUpdate.hidAccessStatus(granted))
        guard case .hidAccessStatus(let decoded) = try BackendCodec.decode(BackendStateUpdate.self, from: data) else {
            XCTFail("Expected permission status wire round trip")
            return
        }
        XCTAssertEqual(decoded, granted)
    }
}

/// Supplies hardware-free heartbeat probes on the backend actor.
private extension LocalBridgeBackend {
    func exerciseHeartbeatProbes() async throws -> Int {
        var attempts = 0
        for _ in 0..<3 {
            _ = try await readSoftwareLightingUSBHeartbeatAvailability {
                attempts += 1
                return .receiverPresentMouseReachable
            }
        }
        return attempts
    }
}
