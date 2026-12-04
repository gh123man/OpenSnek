# DMG Release Setup

`OpenSnek` ships as a notarized GitHub Release DMG with a Finder install window (`OpenSnek.app` plus `/Applications` drag target).

## One-time Apple setup

1. In Apple Developer, confirm the bundle ID is `io.opensnek.OpenSnek`.
2. Create or download a `Developer ID Application` certificate for your team.
3. Export that certificate from Keychain Access as a password-protected `.p12`.
4. In App Store Connect, create an API key for notarization.

## GitHub secrets

Required repository secrets:

- `APPLE_DEVELOPER_ID_APP_CERT_BASE64`
- `APPLE_DEVELOPER_ID_APP_CERT_PASSWORD`
- `APPLE_DEVELOPER_TEAM_ID`
- `APPLE_NOTARY_KEY_ID`
- `APPLE_NOTARY_ISSUER_ID`
- `APPLE_NOTARY_API_KEY_P8`
- `OPEN_SNEK_SPARKLE_PUBLIC_ED_KEY`
- `OPEN_SNEK_SPARKLE_PRIVATE_ED_KEY`

Generate the Sparkle EdDSA key pair once with Sparkle's release tools:

```bash
gh release download 2.9.3 --repo sparkle-project/Sparkle --pattern Sparkle-2.9.3.tar.xz --dir /tmp/sparkle
tar -xf /tmp/sparkle/Sparkle-2.9.3.tar.xz -C /tmp/sparkle
/tmp/sparkle/bin/generate_keys
```

You can set them with:

```bash
./OpenSnek/scripts/prepare_release_secrets.sh \
  --cert /path/to/developer-id-application.p12 \
  --cert-password '<p12 password>' \
  --team-id '<APPLE_TEAM_ID>' \
  --notary-key /path/to/AuthKey_XXXX.p8 \
  --notary-key-id '<KEY_ID>' \
  --notary-issuer-id '<ISSUER_ID>' \
  --sparkle-public-key '<PUBLIC_ED_KEY>' \
  --sparkle-private-key '<PRIVATE_ED_KEY>' \
  --repo gh123man/OpenSnek \
  --apply
```

Without `--apply`, the script prints the `gh secret set ...` commands instead.

## Local release build

Build a signed DMG locally:

```bash
./OpenSnek/scripts/build_release_dmg.sh \
  --version 0.1.0 \
  --build-number 1 \
  --team-id '<APPLE_TEAM_ID>' \
  --notary-key-path /path/to/AuthKey_XXXX.p8 \
  --notary-key-id '<KEY_ID>' \
  --notary-issuer-id '<ISSUER_ID>'
```

Dry run without notarization:

```bash
./OpenSnek/scripts/build_release_dmg.sh \
  --version 0.1.0 \
  --build-number 1 \
  --team-id '<APPLE_TEAM_ID>' \
  --skip-notarize
```

Unsigned packaging-only dry run:

```bash
./OpenSnek/scripts/build_release_dmg.sh \
  --version 0.1.0 \
  --build-number 1 \
  --skip-sign \
  --skip-notarize
```

Output:

```text
OpenSnek/.release/artifacts/OpenSnek-<version>.dmg
OpenSnek/.release/artifacts/OpenSnek-<version>.zip
```

Logs and notarization output are written to:

```text
OpenSnek/.release/logs/
```

## GitHub Actions release flow

The workflow lives at `.github/workflows/release-dmg.yml`.
CI and release builds use the `opensnek-ci` runner label. Owner-triggered releases use the
`release` environment and start automatically. Other release runs require approval in
`release-reviewed`. External contributors’ fork workflows require approval before CI runs.

Before committing the release changes, refresh the README screenshot from the
current UI and review `docs/media/screenshots/desktop.webp`:

```bash
./OpenSnek/scripts/cut_release.sh --prepare
```

Commit the generated WebP and `screenshots.json` with the release changes. This
preparation mode does not switch branches, create tags, or push commits.

Preferred release entrypoint (after those changes are merged to `main`):

```bash
./OpenSnek/scripts/cut_release.sh --version <version>
```

Beta release entrypoint:

```bash
./OpenSnek/scripts/cut_release.sh --version <version>-beta.1
```

That script:
- fetches and fast-forwards `main`
- verifies that the committed screenshot matches the current source and image checksums
- runs `swift test --package-path OpenSnek`
- creates an annotated `v<version>` tag
- pushes `main` and the tag

The screenshot check also runs with `--skip-tests` and in GitHub Actions for
manually pushed tags. If it reports stale images, run `--prepare`, review and
commit the refreshed images, and merge them before tagging. The release workflow
retains its fresh render and manifest as artifacts; it never edits the tagged
source or pushes an automatic README commit.

### Nightly builds

At 07:17 UTC each day, with recovery checks at 09:17 and 11:17 UTC, a read-only job compares the checked-out `main` commit with the tag of the most recently published nightly. The first run builds the current commit. Subsequent runs start the macOS signing job only when the previous nightly is a strict ancestor. Failed builds and draft releases leave the last published baseline available for the next run. After a nightly is published, the remaining scheduled checks skip that UTC day, even if more commits land. To build a newer commit manually on the same day, dispatch **Release DMG** on `main` with the tag field empty.

Nightlies go through the Swift tests, Developer ID signing, Apple notarization, stapling, and Sparkle signing used for tagged releases. Each GitHub prerelease has its own `nightly-<version>` tag at the tested commit, a DMG, a ZIP, and an appcast. GitHub’s Latest release continues to point to stable. The workflow run number supplies the Sparkle build number across all three channels.

After a stable tag such as `v1.5.1`, the nightly version is `1.5.2-nightly.<run>.<attempt>`. After `v1.5.2-rc.1`, it is `1.5.2-rc.1.nightly.<run>.<attempt>`, which sorts between RC 1 and RC 2. Release notes link to the source commit and, from the second nightly, the changes since the previous build.

### In-app release channels

Settings → Updates → Release channel controls both daily and manual checks.

| Channel | Eligible updates |
| --- | --- |
| Stable | Stable releases |
| RC | Release candidates and stable releases |
| Nightly | Nightlies, release candidates, and stable releases |

OpenSnek offers the highest eligible version newer than the installed version. Switching to a narrower channel waits for a qualifying upgrade. Until the user makes an explicit selection, the channel follows the installed build and honors the previous “Include release candidates” opt-in on stable builds. Beta releases, drafts, and releases missing their appcast or update ZIP are excluded.

The GitHub Actions workflow can also be triggered manually by pushing a version tag:

```bash
git tag v<version>
git push origin v<version>
```

The workflow will:

1. verify the tagged commit is reachable from `main`
2. verify the committed README screenshot, then run `swift test --package-path OpenSnek`
3. import the Developer ID certificate into a temporary keychain
4. archive/export the app with Xcode
5. notarize and staple the `.app`
6. create a Sparkle update ZIP from the notarized `.app`
7. create a styled drag-install DMG, then sign, notarize, and staple it
8. render a fresh desktop screenshot from the notarized release app, then generate a signed `appcast.xml` that points at the GitHub Release ZIP asset
9. publish the latest top section from `CHANGELOG.md` as the GitHub Release notes
10. upload `OpenSnek-<version>.dmg`, `OpenSnek-<version>.zip`, `appcast.xml`, `desktop.webp`, and `screenshots.json` to the matching GitHub Release
11. mark prerelease-suffix tags as GitHub prereleases instead of latest full releases

OpenSnek uses GitHub Releases as the Sparkle backend. The app feed URL is:

```text
https://github.com/gh123man/OpenSnek/releases/latest/download/appcast.xml
```

Stable releases are marked as GitHub's latest release, so existing users read the latest stable `appcast.xml`. The installer pins each suggestion to its exact tag using `/releases/download/<tag>/appcast.xml`.

Developer dry-run update checks use a stable GitHub prerelease appcast:

```text
https://github.com/gh123man/OpenSnek/releases/download/sparkle-dryrun/dryrun-appcast.xml
```

Debug builds can temporarily point dry-run checks at a branch-specific appcast without source edits:

```bash
defaults write io.opensnek.OpenSnek developer.releaseUpdateDryRunAppcastURL "https://example.com/appcast.xml"
```

Remove the override to return to the stable dry-run appcast:

```bash
defaults delete io.opensnek.OpenSnek developer.releaseUpdateDryRunAppcastURL
```

## Project generation check

The pull-request workflow installs XcodeGen and regenerates the Xcode project from `OpenSnek/project.yml` to catch spec regressions. The generated `OpenSnek/OpenSnek.xcodeproj` is not committed:

```bash
./OpenSnek/scripts/generate_xcodeproj.sh
```

## Validation

After a release build:

```bash
codesign --verify --deep --strict --verbose=2 "OpenSnek/.release/export/OpenSnek.app"
spctl -a -vv --type exec "OpenSnek/.release/export/OpenSnek.app"
xcrun stapler validate "OpenSnek/.release/export/OpenSnek.app"
xcrun stapler validate "OpenSnek/.release/artifacts/OpenSnek-<version>.dmg"
unzip -l "OpenSnek/.release/artifacts/OpenSnek-<version>.zip" | grep 'OpenSnek.app/Contents/Info.plist'
```

### Relaunch regression validation

Sparkle 2.9.3 monitors the first running process matching the application bundle.
OpenSnek's service and UI use the same bundle, so an update session must stop and
wait for all other instances **before** starting Sparkle. Stopping the service in
`willInstallUpdate` is too late: its exit can finish installation before Sparkle
receives the relaunch request. Keep service launches suspended through the relaunch
callback; a successful cycle callback during shutdown must not restart the service.

Validate a signed update (or a dev-signed dry-run update) locally:

1. Enable the menu bar service, quit the foreground app with Command-Q, then reopen it from the menu bar. This leaves
   the service older than the UI, matching the production failure.
2. Start an update. Confirm the `Update` log reports that other processes exited
   before Sparkle starts. Install and restart; verify the new version opens a main
   window and starts exactly one service, with device telemetry working again.
3. Repeat with the service disabled and with an extra UI instance running.
4. Cancel at the update prompt and during download, and exercise a download failure.
   Verify the main window reconnects to live telemetry, the menu bar returns when
   enabled, preferences remain unchanged, and a second update attempt works.
5. If another instance refuses to exit, verify preparation times out visibly and
   does not start Sparkle or replace the app.

Unit coverage simulates delayed service/UI exits, timeout, preparation cancellation,
repeated attempts, and completion/abort ordering around relaunch. A real signed
install/relaunch remains a manual gate; unit tests do not replace the production app.
