# README screenshots

Unless noted below, captured on 30 November 2026 from the Cloud Beta working tree based on
[`402f9cb`](https://github.com/charmmmz/tesserae-companion-ios/commit/402f9cb),
with the shared paper grid restored.

The three-line Activity summary was captured on 15 December 2026 on the
iPhone 17 simulator running iOS 26.5, from the development tree based on
[`91f85b4`](https://github.com/charmmmz/tesserae-companion-ios/commit/91f85b46a08ac42dc8de6dfab4c44ed132c75a96).

Upload Details was captured on 30 December 2026 on the iPhone 17 Pro
simulator running iOS 26.5, from local changes based on
[`409e133`](https://github.com/charmmmz/tesserae-companion-ios/commit/409e13394c9879b642e4d3dcbdd404a99b213c55).

PicPak Maintenance was captured on 29 December 2026 from local changes based on
[`03f2bbc`](https://github.com/charmmmz/tesserae-companion-ios/commit/03f2bbc33b46a623f3afe9a726efdc4dd1aafe5d).

The Lineup editor, selection and duration pages and Offline Album display
check were captured on 16 December 2026 from local changes
based on `e71430d`. The Dashboard settings, component and choice pages were
captured on 20 December 2026 after integrating the settings redesign with
[`91f85b4`](https://github.com/charmmmz/tesserae-companion-ios/commit/91f85b46a08ac42dc8de6dfab4c44ed132c75a96).

- iPhone 18 Pro Simulator, iOS 27.0, in English and light appearance unless
  noted. Rows marked iPhone 17 Pro use iOS 26.5.
- Original PNGs exported from XCTest, 1206 × 2622 unless noted. The app uses
  demo content and simulated Bluetooth data.
- These show the development UI. They are not captures from TestFlight or
  acceptance tests on physical displays.

| File | Screen | XCTest capture |
| --- | --- | --- |
| `displays-paper-grid.png` | Demo Mode → Displays | `TesseraeCompanionUITests.testRootToolbarsKeepSettingsAndContextActionsConsistent` · Displays Root Toolbar |
| `dashboards-native-title.png` | Demo Mode → Dashboards at the top of the list (iPhone 17 Pro, iOS 26.5) | `TesseraeCompanionUITests.testDashboardLargeTitleCollapsesWhileScrolling` · Dashboards Large Title |
| `dashboard-settings-paper-sections.png` | Pantry → Dashboard settings, preview and inline name | `DashboardSettingsUITests.testDetailSaveAndPush` · Dashboard native settings |
| `lineup-editor-dashboard-thumbnails.png` | New Manual Lineup → editor with two Dashboard previews | `LineupsUITests.testCreateManualLineupFlow` · Manual Lineup Editor |
| `gallery-folder-paper-grid.png` | Library → family photo folder | `TesseraeCompanionUITests.testRootToolbarsKeepSettingsAndContextActionsConsistent` · Library folder shared toolbar |
| `send-photo-paper-grid.png` | Send → Use Sample → compact preview and display choices | `AdaptiveLayoutUITests.testPhotoFramingSurvivesDeviceTurn` · Photo composer compact targets |
| `activity-three-line-summary.png` | Demo Mode → Activity, separate content, display and status rows | `TesseraeCompanionUITests.testRootToolbarsKeepSettingsAndContextActionsConsistent` · Activity Root Toolbar · activityRows.xcresult |
| `picpak-connection-mode-and-server.png` | Simulated PicPak → Maintenance → Connection Mode set to Automatic, before opening Change Server | `TesseraeCompanionUITests.testPicPakChangesToSelfHostedOverSavedWiFiAndCanRetryRejectedCode` · PicPak Bluetooth Maintenance with Change Server |
| `dashboard-component-paper-sections.png` | Pantry → Reminders component settings | `DashboardSettingsUITests.testCompactSettingsHierarchyAndFieldDetails` · Dashboard component paper background |
| `lineup-selection-paper-sections.png` | Manual Lineup → selected Dashboards in playback order | `LineupsUITests.testCreateManualLineupFlow` · Lineup Dashboard selection paper background |
| `offline-album-display-check.png` | Library → Offline Album → display capacity and storage | `AlbumsAndActivityUITests.testAlbumReviewBackSaveAndCleanReopen` · Album readiness paper background |
| `gallery-upload-details-clear-title.png` | Displays → tap the simulated upload circle beside Send (iPhone 17 Pro) | `TesseraeCompanionUITests.testDemoGalleryUploadStartsCollapsedAndOpensDetailsOnTap` · Upload details paper background |
| `dashboard-choices-collapsed-help.png` | Album widget → Media players with the field description collapsed | `DashboardSettingsUITests.testComponentChoicesAndPrioritySurviveNavigationAndSave` · Component media priority saved |
| `lineup-duration-presets.png` | Cycle Lineup → Photo Frame duration over the compact playback list (dark) | `LineupsUITests.testCycleSetupRevealsDashboardsAndPreservesTimingWhenChangingDisplay` · Duration sheet — compact, dark |

To refresh, build the app and use its demo journey or the corresponding existing
UI flows in `App/UITests/`. Set a consistent simulator status bar before capturing:

```sh
xcrun simctl status_bar <simulator-udid> override --time '9:41' \
  --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode active --cellularBars 4 \
  --batteryState charged --batteryLevel 100
xcrun simctl io <simulator-udid> screenshot <output.png>
xcrun simctl status_bar <simulator-udid> clear
```

XCTest captures can be exported with `xcrun xcresulttool export attachments`.
Keep sample content visibly distinct from live personal data, avoid keyboards,
transient sheets and mid-gesture frames, and verify each selected image before
replacing the files. Give visibly changed captures a new descriptive filename,
update both `href` and `src` in the root README, and remove unused older assets.
See the root [README](../../../README.md) for server and
firmware capability requirements.
