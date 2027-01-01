# Crewbase

<img src="Resources/AppIcon-1024.png" alt="Crewbase app icon" width="128" align="right">

Crewbase is a macOS app for keeping track of your crew connections: who they are, how to reach them, what categories they work in, and when you last got in touch. It flags anyone you're overdue to follow up with, and imports straight from an existing spreadsheet.

**Version 1.0.0 (Build 64)** · macOS 27 or later · Apple Silicon

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshot-dark.png">
  <img src="docs/screenshot-light.png" alt="Crewbase main window showing the toolbar, contacts table and details panel">
</picture>

## Screenshots

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/grouped-by-priority-dark.png">
  <img src="docs/grouped-by-priority-light.png" alt="Contacts grouped by priority in the Crewbase table">
</picture>
<sub><b>Group by</b> — group contacts by priority or follow-up status.</sub>

<table>
  <tr>
    <td width="42%">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/editor-dark.png">
        <img src="docs/editor-light.png" alt="Contact editor sheet with details, categories and follow-up date">
      </picture>
      <br><sub><b>Contact editor</b> — edit details, categories and follow-up date in one sheet.</sub>
    </td>
    <td width="58%">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/settings-dark.png">
        <img src="docs/settings-light.png" alt="Settings sheet showing appearance, categories and follow-up intervals">
      </picture>
      <br><sub><b>Settings</b> — appearance, categories, follow-up intervals and sync.</sub>
    </td>
  </tr>
</table>

## Features

- **Contacts table.** Columns for name, Instagram, email, phone, category, priority, last contacted and status, with circular profile photos in the table and details panel. Click a header to sort. By default, contacts are sorted by priority (High → Medium → Low), then by name.
- **Edit in place.** Change a contact's priority from the coloured dropdown in each row, pick a last contacted date from the calendar popover, and double-click a status to mark the contact as contacted today. Press **1**, **2** or **3** to set the selected contact's priority.
- **Profile photos.** Existing and newly added contacts with an Instagram handle have their public profile photo fetched automatically and stored locally. Photos are refreshed every six months, and a missing or failed fetch is retried on the next launch. If no photo is available, the contact shows initials instead. Use **Refresh All Photos** in Settings to re-fetch every contact with a handle on demand, with progress shown on the button.
- **Choose your columns.** Pick which columns to show from the column header menu; Name is always shown. The remaining columns widen to fill the table, and on a narrow window the table scrolls sideways instead of squashing them.
- **Group by.** Group contacts by priority or follow-up status from the **Group** toolbar menu. Search and filters are applied first, and the current sort is kept within each non-empty group.
- **Categories.** A contact can have several categories, shown as tags. Add, rename and delete categories in Settings.
- **Reorder categories.** Drag categories into the order you want in Settings; accessible Move Up and Move Down actions are also available.
- **Search and filters.** Search by name, Instagram handle or email, ignoring case and accents. You can also filter by category or priority, or show only overdue contacts.
- **Details panel.** Select a contact to see their details, with one-click buttons to open their Instagram or to email, call or FaceTime them, plus **Contacted Today**, Edit and Delete.
- **Quick actions.** Press **⌘K** for a sheet with the selected contact's follow-ups and links — mark contacted today, edit, set priority, open Instagram, email, call or FaceTime — plus shortcuts for creating a contact, searching and opening Settings.
- **Follow-up reminders.** A contact is overdue once their priority's interval has passed:

  | Priority | Follow up every (default) |
  |---|---|
  | **High** | 30 days |
  | **Medium** | 60 days |
  | **Low** | 90 days |

  Anyone never contacted is overdue too. You can change the intervals in Settings and reset them to the defaults at any time.
- **Overdue badges.** The overdue count appears next to the clock in the toolbar and on the Dock icon. In Settings, choose **Dock and app**, **App only** or **Off**. Never-contacted contacts are included in the count.
- **Appearance.** Choose **System**, **Light** or **Dark** in Settings.
- **Settings.** Settings (⌘,) opens as a sheet with appearance, category chips, grouped follow-up interval cards, overdue badge options, iCloud Drive sync, profile-photo refresh, Recently Deleted and keyboard shortcuts.
- **Recently Deleted.** Deleted contacts can be restored from Settings. Deletion records older than 180 days are pruned when syncing.
- **Free iCloud sync.** When enabled, contacts, categories and follow-up intervals sync through a JSON file in iCloud Drive. The newest edit to a contact wins; same-name imports from separate Macs are deduplicated. Both Macs need iCloud Drive and a compatible Crewbase version. Deletions are retained for 180 days, and device-specific display preferences and profile photos are not synced.
- **Automatic refresh.** Contact rows update when changes arrive from another context or finish syncing; there is no need to reload the list.
- **Import.** Reads `.xlsx` and `.csv`. Columns are matched by header (`Name`, `IG`, `Email`, `Phone`, `Category`, `Priority`, `Last contacted`) in any order; `Style` is still accepted for older files. Several categories can share one cell, separated by commas or semicolons. Rows with no name are skipped, as are names already in the app. Unknown categories are added automatically, and you get a summary when the import finishes.
- **Export.** Saves every contact as a CSV file that opens in Excel or Numbers.
- **Keyboard shortcuts.** **⌘N** new contact, **⌘F** search, **⌘E** edit selected contact, **⌘K** quick actions, **⌘,** settings, **1**/**2**/**3** set priority, **⌘Q** quit.
- **Tooltips** on every button, and a toolbar that shows icons with text by default (right-click it to switch to icons only).

The local working copy is stored in `~/Library/Application Support/Crewbase/Crewbase.store`. When iCloud sync is enabled and iCloud Drive is available, the shared sync file is `~/Library/Mobile Documents/com~apple~CloudDocs/Crewbase/Crewbase.json`. Appearance, badge, column, grouping and toolbar display preferences remain local to each Mac, and profile photos are stored locally only — they are never written to iCloud. Data from earlier versions is migrated automatically on first launch.

## Installing

1. Download or build `Crewbase.app` (see below).
2. Drag it into **Applications**.
3. The current build isn't notarized yet, so the first launch needs approval: right-click the app → **Open**, or go to **System Settings → Privacy & Security → Open Anyway**.

## Building from source

Requires Xcode with Swift 6.4 on macOS 27 or later.

```sh
swift build          # debug build
swift test           # run the test suite
./build_app.sh       # release build → dist/Crewbase.app and dist/Crewbase-<version>.zip
open dist/Crewbase.app
```

`build_app.sh` signs the app locally (ad hoc, with hardened runtime). Distributing it publicly requires a Developer ID certificate and Apple notarization.

## Project layout

```
Sources/Crewbase/
  App/              App entry point, dependency wiring, name and version
  Domain/           Priorities, follow-up rules, columns, Instagram handles (no UI or storage code)
  Persistence/      SwiftData models, versioned schemas, migration plan, repositories
  Settings/         Settings storage and the category catalogue
  Sync/             iCloud Drive file sync and merge service
  ImportExport/     XLSX/CSV import and CSV export
  Actions/          Instagram, mail, phone and FaceTime links
  Photos/           Instagram profile photo fetching and parsing
  ViewModels/       UI state
  Views/            SwiftUI views
Tests/CrewbaseTests/  Unit, persistence, import, UI and snapshot tests
Resources/          App icon (regenerate with scripts/make_icon.swift)
scripts/            Icon and test-fixture generators
```

## Testing

The test suite uses Swift Testing, [ViewInspector](https://github.com/nalexn/ViewInspector) and [swift-snapshot-testing](https://github.com/pointfreeco/swift-snapshot-testing), with light and dark snapshots of every screen. Tests run against in-memory databases, isolated settings and temporary sync directories, so they never touch your real data or iCloud Drive. Spreadsheet fixtures are generated by `scripts/make_fixtures.py` and contain only made-up contacts.

To measure coverage:

```sh
swift test --enable-code-coverage
xcrun llvm-cov report .build/out/Products/Debug/CrewbaseTests.xctest/Contents/MacOS/CrewbaseTests \
  -instr-profile=.build/out/Products/Debug/codecov/default.profdata \
  -ignore-filename-regex='(\.build|Tests/)'
```

## Credits

- [ZIPFoundation](https://github.com/weichsel/ZIPFoundation) by Thomas Zoechling, MIT licence, used to read `.xlsx` files.
