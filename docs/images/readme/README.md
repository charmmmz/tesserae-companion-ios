# README screenshots

Captured on 30 November 2026 from the Cloud Beta working tree based on
[`402f9cb`](https://github.com/charmmmz/tesserae-companion-ios/commit/402f9cb),
with the shared paper grid restored.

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
| `dashboard-settings-paper-grid.png` | Pantry → native Dashboard settings | `DashboardSettingsUITests.testDetailSaveAndPush` · Dashboard native settings |
| `lineup-editor-paper-grid.png` | New Manual Lineup → editor | `LineupsUITests.testCreateManualLineupFlow` · Manual Lineup Editor |
| `gallery-folder-paper-grid.png` | Library → family photo folder | `TesseraeCompanionUITests.testRootToolbarsKeepSettingsAndContextActionsConsistent` · Library folder shared toolbar |
| `send-photo-paper-grid.png` | Send → Use Sample → compact preview and display choices | `AdaptiveLayoutUITests.testPhotoFramingSurvivesDeviceTurn` · Photo composer compact targets |
| `activity-paper-grid.png` | Demo Mode → Activity | `TesseraeCompanionUITests.testRootToolbarsKeepSettingsAndContextActionsConsistent` · Activity Root Toolbar |
| `picpak-bluetooth-change-server.png` | Simulated PicPak → authenticated Maintenance → Actions (2 December 2026, iPhone 17e, iOS 27.0, 1170 × 2532, local changes based on `30ac191`) | `TesseraeCompanionUITests.testPicPakChangesToSelfHostedOverSavedWiFiAndCanRetryRejectedCode` · PicPak Bluetooth Maintenance with Change Server |
| `dashboard-components-paper-grid.png` | Pantry → Demo Reminders settings (iPhone 17 Pro, iOS 26.5) | `DashboardSettingsUITests.testCompactSettingsHierarchyAndFieldDetails` · Dashboard component paper background |
| `lineup-selection-paper-grid.png` | New Manual Lineup → Dashboard selection | `LineupsUITests.testCreateManualLineupFlow` · Lineup Dashboard selection paper background |
| `offline-album-paper-grid.png` | Library → Offline Album → readiness review | `AlbumsAndActivityUITests.testAlbumReviewBackSaveAndCleanReopen` · Album readiness paper background |
| `gallery-upload-details-paper-grid.png` | Library → simulated upload details | `TesseraeCompanionUITests.testDemoGalleryUploadStartsCollapsedAndOpensDetailsOnTap` · Upload details paper background |
| `dashboard-choices-paper-grid.png` | Album widget → Media players (iPhone 17 Pro, iOS 26.5) | `DashboardSettingsUITests.testComponentChoicesAndPrioritySurviveNavigationAndSave` · Component media priority saved |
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
