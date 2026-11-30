import Foundation
import XCTest
@testable import OpenSnek

/// Exercises channel selection and installation feeds for release candidates.
final class ReleaseCandidateUpdateTests: XCTestCase {
    func testChannelDefaultsMigrationAndExplicitOverrides() throws {
        let suite = "OpenSnek.Channel.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func channel(_ version: String, _ preference: String? = nil) -> ReleaseChannel { ReleaseChannel.selected(currentVersion: version, preference: preference, defaults: defaults) }

        XCTAssertEqual(channel("1.4.0"), .stable)
        XCTAssertEqual(channel("1.4.1-rc.1"), .rc)
        XCTAssertEqual(channel("1.4.1-nightly.8.1"), .nightly)
        defaults.set(true, forKey: "updates.includeReleaseCandidates")
        XCTAssertEqual(channel("1.4.0"), .rc)
        XCTAssertEqual(channel("1.4.1-nightly.8.1", "stable"), .stable)
        XCTAssertEqual(channel("1.4.1-rc.1", "nightly"), .nightly)
        XCTAssertEqual(channel("1.4.1-rc.1.nightly.9.1", "rc"), .rc)
    }

    func testNightlyChannelOrdersBuildsAcrossRCsAndUsesExactFeed() {
        let nightly = "1.4.1-rc.1.nightly.21.1"
        let options = [release("1.4.0"), release("1.4.1-nightly.9.1"), release("1.4.1-rc.1"), release(nightly), release("1.4.1-rc.1.nightly.22.1", complete: false)]
        let selected = ReleaseUpdateChecker.selectUpdate(releases: options, currentVersion: "1.4.1-rc.1", mode: .channel(.nightly))
        XCTAssertEqual(selected?.latestVersion, nightly)
        XCTAssertEqual(selected?.appcastURL.lastPathComponent, "appcast.xml")
        XCTAssertEqual(selected?.appcastURL.deletingLastPathComponent().lastPathComponent, "nightly-\(nightly)")
        XCTAssertNil(ReleaseUpdateChecker.selectUpdate(releases: options, currentVersion: "1.4.1-rc.1", mode: .channel(.rc)))
        XCTAssertNil(ReleaseUpdateChecker.selectUpdate(releases: options, currentVersion: nightly, mode: .channel(.stable)))
        XCTAssertEqual(ReleaseUpdateChecker.selectUpdate(releases: options + [release("1.4.1-rc.2")], currentVersion: nightly, mode: .channel(.nightly))?.latestVersion, "1.4.1-rc.2")
        XCTAssertEqual(ReleaseUpdateChecker.selectUpdate(releases: [release("1.4.1")], currentVersion: nightly, mode: .channel(.stable))?.latestVersion, "1.4.1")
    }

    func testSelectsNewestRCNumericallyRegardlessOfPublicationOrder() {
        let releases = [release("1.4.1-rc.2"), release("1.4.0"), release("1.4.1-rc.10"), release("1.4.1-rc.1")]
        let selected = ReleaseUpdateChecker.selectUpdate(releases: releases, currentVersion: "1.4.1-rc.2", mode: .channel(.rc))
        XCTAssertEqual(selected?.latestVersion, "1.4.1-rc.10")
        XCTAssertEqual(selected?.appcastURL.absoluteString, "https://github.com/gh123man/OpenSnek/releases/download/v1.4.1-rc.10/appcast.xml")
    }

    func testStableUsersStayStableUnlessOptedIn() {
        let releases = [release("1.4.1-rc.1"), release("1.4.0")]
        XCTAssertNil(ReleaseUpdateChecker.selectUpdate(releases: releases, currentVersion: "1.4.0", mode: .channel(.stable)))
        XCTAssertEqual(ReleaseUpdateChecker.selectUpdate(releases: releases, currentVersion: "1.4.0", mode: .channel(.rc))?.latestVersion, "1.4.1-rc.1")
    }

    func testStableGraduationAndNoDowngrades() {
        let releases = [release("1.4.1-rc.10"), release("1.4.1")]
        XCTAssertEqual(ReleaseUpdateChecker.selectUpdate(releases: releases, currentVersion: "1.4.1-rc.10", mode: .channel(.rc))?.latestVersion, "1.4.1")
        XCTAssertNil(ReleaseUpdateChecker.selectUpdate(releases: releases, currentVersion: "1.4.1", mode: .channel(.rc)))
        XCTAssertNil(ReleaseUpdateChecker.selectUpdate(releases: releases, currentVersion: "1.5.0-rc.1", mode: .channel(.rc)))
    }

    func testSkipsDraftsOtherPrereleasesAndIncompleteUploads() {
        let releases = [release("1.5.0-rc.1", draft: true), release("1.5.0-beta.1"), release("1.5.0-rc.2", complete: false), release("1.4.1-rc.1")]
        XCTAssertEqual(ReleaseUpdateChecker.selectUpdate(releases: releases, currentVersion: "1.4.0", mode: .channel(.rc))?.latestVersion, "1.4.1-rc.1")
    }

    func testReleaseAPIResponseDecodesAndSelectsRC() throws {
        let data = Data(
            """
            [{"tag_name":"v1.4.1-rc.2","html_url":"https://github.com/gh123man/OpenSnek/releases/tag/v1.4.1-rc.2",
              "draft":false,"prerelease":true,"assets":[{"name":"appcast.xml"},{"name":"OpenSnek-1.4.1-rc.2.zip"}]}]
            """.utf8)
        let releases = try JSONDecoder().decode([ReleaseUpdateChecker.LatestReleaseResponse].self, from: data)
        let selected = ReleaseUpdateChecker.selectUpdate(releases: releases, currentVersion: "1.4.1-rc.1", mode: .channel(.rc))
        XCTAssertEqual(selected?.latestVersion, "1.4.1-rc.2")
    }

    private func release(_ version: String, draft: Bool = false, complete: Bool = true) -> ReleaseUpdateChecker.LatestReleaseResponse {
        let tag = (version.contains("nightly") ? "nightly-" : "v") + version
        return ReleaseUpdateChecker.LatestReleaseResponse(tag_name: tag, html_url: "https://github.com/gh123man/OpenSnek/releases/tag/\(tag)", draft: draft, prerelease: version.contains("-"), assets: complete ? [.init(name: "appcast.xml"), .init(name: "OpenSnek-\(version).zip")] : [])
    }
}
