# README screenshots

Unless noted below, captured on 24 October 2026 from app source
[`79e6d18367e946b237cc0c14569781541d4c5a74`](https://github.com/charmmmz/tesserae-companion-ios/commit/79e6d18367e946b237cc0c14569781541d4c5a74).

`bluetooth-maintenance.png` uses the simple-action icons
from [`45f6c07f013e60c8ad3946a6ed7c7e0d6ad4b3db`](https://github.com/charmmmz/tesserae-companion-ios/commit/45f6c07f013e60c8ad3946a6ed7c7e0d6ad4b3db).
The Offline Album and upload-detail screenshots show the nested-page paper
background fix. The Lineup editor, selection, and duration captures accompany
the full UI conventions audit. The source revision and capture
refreshes are recorded in Git history. Changed captures use new filenames for
both README thumbnails and their links.

`send-photo-compact-fit-toggle.png` was refreshed on 28 October 2026 from the
working tree based on `73e282c`. The separate Image Fit card is removed.
The preview's compact upper-right button switches directly between Fill Display
and Show Entire Photo, without opening a menu. Compact display choices and the
upper-right Send action are retained.
It is the original `Photo composer compact targets` attachment from
`AdaptiveLayoutUITests.testPhotoFramingSurvivesDeviceTurn` in
`output/companion-photo-framing-20261028/Compact-Fit-Toggle.xcresult`, captured on the
`Live Photo Share QA 20261028` simulator (iPhone 17 Pro, iOS 26.5), with the demo
framing reset to 1.0×. App, Share and nearby Bluetooth mode switching, retained
cropping, Live Photo frame selection and Chinese accessibility text were also
checked in targeted UI flows on the same simulator.

`dashboards-floating-send.png` was refreshed on 26 October 2026 from the working
tree based on `830c083`, with the independent Send button and top-message layout.
It is the original `Dashboards Root Toolbar` attachment from
`TesseraeCompanionUITests.testRootToolbarsKeepSettingsAndContextActionsConsistent`
in `/tmp/tesserae-floating-send/phone-unified.xcresult`, on the
`Tesserae Adaptive iPhone` simulator. The navigation title, bottom tabs and Send
placement were checked before replacing the superseded captures.

`activity-compact-resend.png` shows the shared Activity action with a compact
Resend label and a larger tap target. It is the original `Activity Root Toolbar`
attachment from `TesseraeCompanionUITests.testRootToolbarsKeepSettingsAndContextActionsConsistent`
in `self-hosted-activity-final.xcresult`, captured on 29 November 2026 on the
`Tesserae Dashboard Push QA` simulator (iPhone 18 Pro, iOS 27.0), in English
and light appearance, from the working tree based on `d2fb65b`.

`gallery-folder-floating-send.png` shows the shared Send button inside the
Library's family folder. It is the original `Library folder shared toolbar`
attachment from `TesseraeCompanionUITests.testRootToolbarsKeepSettingsAndContextActionsConsistent`,
captured on 28 November 2026 on an iPhone 17 Pro Simulator with iOS 27.0,
in English and light appearance, from the working tree based on `fbd614e`.

The three `dashboard-*-floating-send.png` captures use the same revision,
device, date, and appearance. They are the original `Dashboard native settings`,
`Dashboard component paper background`, and `Component media priority saved`
attachments from `DashboardSettingsUITests`.

`displays-battery-levels.png` was refreshed on 3 November 2026 from the
working tree based on `c1254af`, with battery symbols selected from the same
latest percentage shown in the label. It is the original `Displays Root Toolbar`
attachment from
`TesseraeCompanionUITests.testRootToolbarsKeepSettingsAndContextActionsConsistent`
in `.audit/display-status-fix/phone.xcresult`, on the
`Tesserae Lineups Review` simulator (iPhone 18 Pro, iOS 27.0), in English and
light appearance. The 61% and 86% readings, shared toolbar and Send placement
were inspected before replacing the previous capture.

- iPhone 18 Pro Simulator, iOS 27.0, English, light appearance except the dark
  duration picker.
- Original 1206 × 2622 PNG captures; no resizing, compositing or image retouching.
- Demo content and simulated authenticated Bluetooth devices; no live server,
  household content, credentials or real device identifiers are shown.
- These illustrate the current development UI, rather than a released
  TestFlight build or physical-device/firmware acceptance.

| File | Screen / capture point |
| --- | --- |
| `displays-battery-levels.png` | Demo Mode → Displays, server-matched Lineups toolbar icon |
| `dashboards-floating-send.png` | Demo Mode → Dashboards, expanded display groups |
| `dashboard-settings-floating-send.png` | Pantry → native settings, preview Push icon and shared Send button, before editing |
| `lineup-editor-actions.png` | New Manual Lineup, native icon actions, selected display and two Dashboards |
| `gallery-folder-floating-send.png` | Library → family folder, square image grid, More/Add capsule, and floating Send button |
| `send-photo-compact-fit-toggle.png` | Send → Use Sample → reset framing, centered Fill at 1.0×, compact one-tap fit button and display choices |
| `activity-compact-resend.png` | Demo Mode → Activity |
| `bluetooth-maintenance.png` | Simulated PicPak → authenticated Maintenance, current battery status |
| `dashboard-components-floating-send.png` | Pantry → Demo Reminders settings, before searching or editing a field |
| `lineup-selection-actions.png` | New Manual Lineup → two selected Dashboards and shared Done capsule |
| `offline-album.png` | Library → family → Offline Album → display readiness review |
| `gallery-upload-details.png` | Simulated uploads → individual photo statuses |
| `dashboard-choices-floating-send.png` | Album widget → Media players, with saved priority and shared Refresh/Done capsule |
| `lineup-duration.png` | Cycle Lineup → Photo Frame duration, ten minutes, dark paper backdrop |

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
