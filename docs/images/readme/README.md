# README screenshots

Unless noted below, captured on 30 November 2026 from the Cloud Beta working tree based on
[`402f9cb`](https://github.com/charmmmz/tesserae-companion-ios/commit/402f9cb),
with the shared paper grid restored.

The four rows naming an `.xcresult` bundle were refreshed on 13 December
2026 from the development tree based on
[`e71430d`](https://github.com/charmmmz/tesserae-companion-ios/commit/e71430d0c4ee5a2c5489a7ce6427ac6401ad0f0c).
Dashboard settings, component settings and choices use the iPhone 17 Pro
simulator. Activity uses the iPhone 17 simulator. Both ran iOS 26.5.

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
| `dashboard-settings-preview.png` | Kitchen → Pantry settings, preview and Push without floating Send | `DashboardSettingsUITests.testDetailSaveAndPush` · Dashboard native settings · migration.xcresult |
| `lineup-editor-paper-grid.png` | New Manual Lineup → editor | `LineupsUITests.testCreateManualLineupFlow` · Manual Lineup Editor |
| `gallery-folder-paper-grid.png` | Library → family photo folder | `TesseraeCompanionUITests.testRootToolbarsKeepSettingsAndContextActionsConsistent` · Library folder shared toolbar |
| `send-photo-paper-grid.png` | Send → Use Sample → compact preview and display choices | `AdaptiveLayoutUITests.testPhotoFramingSurvivesDeviceTurn` · Photo composer compact targets |
| `activity-compact-summary.png` | Demo Mode → Activity, collapsed summary rows | `TesseraeCompanionUITests.testRootToolbarsKeepSettingsAndContextActionsConsistent` · Activity Root Toolbar · app-and-flow.xcresult |
| `picpak-bluetooth-change-server.png` | Simulated PicPak → authenticated Maintenance → Actions (2 December 2026, iPhone 17e, iOS 27.0, 1170 × 2532, local changes based on `30ac191`) | `TesseraeCompanionUITests.testPicPakChangesToSelfHostedOverSavedWiFiAndCanRetryRejectedCode` · PicPak Bluetooth Maintenance with Change Server |
| `dashboard-components-editor.png` | Pantry → Demo Reminders settings | `DashboardSettingsUITests.testCompactSettingsHierarchyAndFieldDetails` · Dashboard component paper background · more-dash.xcresult |
| `lineup-selection-paper-grid.png` | New Manual Lineup → Dashboard selection | `LineupsUITests.testCreateManualLineupFlow` · Lineup Dashboard selection paper background |
| `offline-album-paper-grid.png` | Library → Offline Album → readiness review | `AlbumsAndActivityUITests.testAlbumReviewBackSaveAndCleanReopen` · Album readiness paper background |
| `gallery-upload-details-paper-grid.png` | Library → simulated upload details | `TesseraeCompanionUITests.testDemoGalleryUploadStartsCollapsedAndOpensDetailsOnTap` · Upload details paper background |
| `dashboard-choices-editor.png` | Album widget → Media players | `DashboardSettingsUITests.testComponentChoicesAndPrioritySurviveNavigationAndSave` · Component media priority saved · more-dash.xcresult |
| `lineup-duration-paper-grid.png` | Cycle Lineup → Photo Frame duration (dark) | `LineupsUITests.testCycleSetupRevealsDashboardsAndPreservesTimingWhenChangingDisplay` · Duration sheet — compact, dark |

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
