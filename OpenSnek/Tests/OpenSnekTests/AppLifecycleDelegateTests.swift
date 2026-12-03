import SwiftUI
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

    @MainActor func testSettingsRestoresMinimizedEditorAndOpensNewEditorAfterClose() {
        let appState = AppState(launchRole: .app, backend: LocalBridgeBackend.shared, autoStart: false)
        let controller = appState.runtimeController
        /// SwiftUI's minimized editor cannot become main until it is restored.
        final class MinimizedEditor: NSWindow {
            private var minimized = true
            override var canBecomeMain: Bool { !minimized }
            override var isMiniaturized: Bool { minimized }
            override func deminiaturize(_ sender: Any?) { minimized = false }
        }

        let window = MinimizedEditor(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled, .miniaturizable, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        var openedCount = 0
        controller.openEditorWindow = { openedCount += 1 }

        window.contentView = NSHostingView(rootView: WindowChromeConfigurator(runtimeController: controller))
        window.orderFront(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        controller.requestSettingsInEditor()
        XCTAssertTrue(appState.runtimeStore.settingsRequested)
        XCTAssertFalse(window.isMiniaturized)
        XCTAssertEqual(openedCount, 0)

        window.close()
        controller.requestSettingsInEditor()
        XCTAssertEqual(openedCount, 1)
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
