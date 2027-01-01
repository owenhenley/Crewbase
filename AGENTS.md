# Crewbase

macOS SwiftUI contact tracker (Swift Package, Swift 6.4, macOS 27+) for crew follow-ups, importing XLSX/CSV and exporting CSV.

## Build, test, run
- Build: `swift build`
- Tests: `swift test` (Swift Testing, ViewInspector and swift-snapshot-testing)
- Coverage: `swift test --enable-code-coverage` then
  `xcrun llvm-cov report .build/out/Products/Debug/CrewbaseTests.xctest/Contents/MacOS/CrewbaseTests -instr-profile=.build/out/Products/Debug/codecov/default.profdata -ignore-filename-regex='(\.build|Tests/)'`
- App bundle: `./build_app.sh` builds `.build/release/Crewbase.app`, ad-hoc signs it (hardened runtime), and copies it to `dist/Crewbase.app` plus `dist/Crewbase-<version>.zip` (override with `DIST_DIR=...`). If the Swift command-line tools are selected instead of Xcode, prefix with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`.

## After code changes
- Whenever a batch of code changes is finished, leave the user testing the latest build: rebuild, quit the running copy, install it, and reopen it automatically.
  ```sh
  DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer ./build_app.sh
  pkill -f "Crewbase.app/Contents/MacOS/Crewbase" || true
  rm -rf /Applications/Crewbase.app
  ditto dist/Crewbase.app /Applications/Crewbase.app
  open -a /Applications/Crewbase.app
  ```

## Conventions
- Tests must pass legitimately and assert observable behavior.
- Tests are grouped under `Tests/CrewbaseTests/{Domain,ImportExport,Persistence,Settings,ViewModels,UI}`; shared in-memory fixtures live in `TestSupport.swift`.
- Snapshot images are a UI regression guard: only re-record when the UI intentionally changed, and inspect new PNGs.
- During normal changes, run only the tests related to the change (`swift test --filter ...`); run snapshot tests only for the UI that changed.
- Run the full regression suite (`swift test`, plus coverage and `./build_app.sh`) before any version bump.
- The populated-selected snapshot sets `usesSolidInspectorButtons` because in-process capture does not composite inspector glass vibrancy.
- Regenerate app icon assets with `scripts/make_icon.swift`; every new SwiftData schema version goes through `CrewbaseMigrationPlan`.
- Tests use in-memory SwiftData and `InMemorySettingsStore`; persistence tests may use only an explicitly injected temporary store URL. `UserDefaultsSettingsStore` tests use isolated suites with persistent-domain cleanup. Never touch the user's real Application Support store or `.standard` defaults.
- Sync and iCloud file-store tests must use temporary directories only; never read or write the user's real iCloud Drive.
- Keep the domain layer independent of SwiftUI and SwiftData.

## Versioning
- Current version: **1.0.0 (Build 64)**. Single source of truth: `Sources/Crewbase/App/AppInfo.swift` (`AppInfo.version` and `AppInfo.build`); `build_app.sh` writes them into `CFBundleShortVersionString` and `CFBundleVersion`.
- Standard semver: bump major for breaking changes or data migrations that cannot be reversed; minor for features; patch for fixes and UI tweaks.
- **Agents: after completing a batch of changes, tell the user whether a version bump is warranted and ask before bumping. Never bump without the user's OK.**
