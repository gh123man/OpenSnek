import XCTest
@testable import OpenSnek

/// Exercises app lifecycle delegate behavior.
final class AppLifecycleDelegateTests: XCTestCase {
    func testServiceLaunchUsesAccessoryActivationPolicy() { XCTAssertEqual(AppLifecycleDelegate.launchActivationPolicy(launchRole: .service), .accessory) }

    func testForegroundLaunchUsesRegularActivationPolicy() { XCTAssertEqual(AppLifecycleDelegate.launchActivationPolicy(launchRole: .app), .regular) }

    func testServiceReopenLaunchesFullApp() {
        XCTAssertEqual(AppLifecycleDelegate.reopenBehavior(launchRole: .service, hasVisibleWindows: false), .launchFullApp)
        XCTAssertEqual(AppLifecycleDelegate.reopenBehavior(launchRole: .service, hasVisibleWindows: true), .launchFullApp)
    }

    func testWindowedAppReopenRestoresHiddenWindowsOnlyWhenNeeded() {
        XCTAssertEqual(AppLifecycleDelegate.reopenBehavior(launchRole: .app, hasVisibleWindows: false), .reopenWindows)
        XCTAssertEqual(AppLifecycleDelegate.reopenBehavior(launchRole: .app, hasVisibleWindows: true), .noop)
    }

    @MainActor func testShouldTerminateAfterLastWindowClosedDefaultsTrueWithoutResidentReopen() {
        let delegate = AppLifecycleDelegate()
        XCTAssertTrue(delegate.applicationShouldTerminateAfterLastWindowClosed(NSApplication.shared))

        let appState = AppState(launchRole: .app, backend: LocalBridgeBackend.shared, autoStart: false)
        delegate.runtimeController = appState.runtimeController
        XCTAssertFalse(appState.runtimeController.keepEditorForReopen())
        XCTAssertTrue(delegate.applicationShouldTerminateAfterLastWindowClosed(NSApplication.shared))
    }

    @MainActor func testRequestSettingsInEditorFallsBackToOpenEditorWindowWhenNoMainWindowExists() {
        let appState = AppState(launchRole: .app, backend: LocalBridgeBackend.shared, autoStart: false)
        var openedCount = 0
        appState.runtimeController.openEditorWindow = { openedCount += 1 }

        appState.runtimeController.requestSettingsInEditor()

        XCTAssertTrue(appState.runtimeStore.settingsRequested)
        XCTAssertEqual(openedCount, 1)
    }
}
