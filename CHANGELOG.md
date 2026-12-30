# Changelog

All notable product, contract, design, and implementation changes to
Tesserae Companion are recorded here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).
App releases follow [Semantic Versioning](https://semver.org/) where
practical. The planned App Store release 1.0.0 focuses on the accepted native
Companion surface; History and resend remain optional, server-gated
capabilities.

## [Unreleased]

### Added

- Display cards now identify 17 more models, including the Fraimic canvases,
  Joan and Visionect displays, LILYGO T5 boards and M5Stack PaperDIY. Avalue,
  Fraimic, Huessen, LILYGO, Joan, Visionect, Samsung and NETGEAR have brand
  artwork in light and dark appearances.
- Send a photo directly to a nearby Bluetooth display while using Cloud.
  A linked display appears once. Choosing Bluetooth clears the Cloud targets
  and keeps the photo on the local Bluetooth path.
- Bluetooth Maintenance on reTerminal E1003 and Sticky now separates the
  Bluetooth/Wi-Fi connection from Wi-Fi content. Choose Photo Frame or Native
  Screen on compatible self-hosted servers. Maintenance also explains when
  Bluetooth photo transfer requires different firmware.
- Display cards and details align the Guition wordmark with the model name
  and identify Seeed Studio, Waveshare and Elecrow LCDs, Samsung The Frame
  and NETGEAR Meural.
- Square screens keep their shape. Full-colour displays show their RGB
  depth and omit missing battery readings.
- **Native Screen** identifies previews of panels drawn on the display.
  Compatible self-hosted servers provide the active panel’s first page
  with recent values for both LCD and e-paper displays.
- Send Chroma 16 photos over Bluetooth from Send, Nearby Devices and the
  Share extension. Choose profile A, B or C in Maintenance for each compatible
  PicPak. Stock v0.9.22 and older firmware keep four colours.
- Both in-app Bluetooth photo editors close on Send. Companion waits for
  the display's receipt before reporting success. Manual mode hides
  Wi-Fi and server settings.

### Fixed

- The Send spinner now turns smoothly on self-hosted servers and Cloud,
  including while waiting for a Bluetooth receipt. Display details update
  the Next in Line countdown without redrawing the entire card each frame.
- The floating Send button expands and contracts smoothly while the text
  and progress bar fade in and out, including when a result expires.
  With Reduce Motion enabled, only the fade remains.
- Nearby Displays now identifies reTerminal Sticky, EE05 2.13″, PaperMono,
  PaperDIY, Good Display ESP32-133C02 and Inkplate 13SPECTRA during discovery.
  Setup and Maintenance also recognize the model names reported by the
  displays after connection.
- Avoid a Swift 6.1.2 compiler crash in Xcode 16.4 when building the display
  picker for Cloud Dashboard pushes.
- Fix an Xcode 16.4 build error in the background fade when dismissing a
  full-screen Library photo.
- Displays no longer flashes “No Displays” while a connection is opening.
- Library photos keep expanding from their thumbnails after switching grid
  layouts or changing the number of columns.
- Dashboard settings keep the preview of the display group you opened.
  Previewing a display leaves the Dashboard's bindings and Push selection intact.
- The floating Send button no longer covers Dashboard settings. Display
  details scroll behind Send without a hard cut across the page.
- Displays with no scheduled updates no longer briefly show an empty
  Next in Line card when opened or refreshed.
- Self-hosted sends distinguish ready, partial, quiet and unconfirmed
  results. An unconfirmed send offers View in Activity to avoid duplicate
  submissions. A confirmed retryable failure still offers Retry.

### Changed

- Gallery uploads, pairing, Cloud access and sign-out notices now appear
  beside Send or on their own at the bottom right. They no longer cover
  navigation or move the page. Tap a notice to see its details or options.
- Activity now shows data errors on the affected task, even when it is
  collapsed. If an entire queue cannot load, Activity names the affected
  queue without interrupting other screens.
- Self-hosted and Cloud connection problems now appear on the Send button.
  Open Send as usual to choose an available Bluetooth display. Server
  targets become selectable again when the connection recovers.
- While Displays is active, Companion checks Cloud display status every
  15 seconds. The Share Sheet follows the saved display order for each
  Cloud workspace without changing the default recipient.
- Cloud now uses the same connection controls, scrolling titles and display
  cards as self-hosted servers. Long-press and drag displays or use VoiceOver
  to reorder them. Each Cloud workspace remembers its order on this device.
- Self-hosted Dashboard Push closes the sheet on submission. Follow progress
  in the bottom-right Send button, check uncertain results in Activity, or
  retry a confirmed failure.
- Self-hosted and Cloud sends now show a spinner in the bottom-right Send
  button when no percentage is available. Tap it to expand the status to the
  left. Results, Retry and View in Activity appear there too, leaving the
  navigation bar clear.
- Bluetooth photo transfers to reTerminal E1001, E1003, E1004 and Sticky can
  use lossless compression and a larger send window when the experimental
  firmware advertises support. Older firmware keeps the original transfer path.
- Choosing Manual (Bluetooth) under Connection Mode hides Wi-Fi content and
  connection settings in Maintenance and shows how to send a photo. Switching
  back to Automatic (Wi-Fi) brings the saved settings back into view.
- Activity puts the content name, display names and status with time on
  separate lines on Cloud and self-hosted servers. Expand multiple entries
  at once without repeating the title or adding a caption to Dashboard previews.
- Dashboard groups fade their cards in and out as the next group moves.
  Switching saved connections fades in the new workspace.
- Pinching a Library grid keeps the touched photo at the same height
  where scrolling allows. Send opens with the prepared photo and uses
  automatic framing immediately when ready.
- Bluetooth photo transfers turn the floating Send button into a percentage
  ring without moving the page. Tap the ring to expand the display name and
  progress bar to the left. Receipt and recovery appear in the same place.
- When opening or closing a Dashboard, a Library photo or a display on a
  compact screen, only the preview moves. Lists and controls fade in place.
  Tap an expanded Dashboard image to collapse it.
  After paging through Library photos, returning targets the current photo
  when its thumbnail is visible. Reduce Motion uses system navigation.
- Open a Library photo full screen directly from its preview. Drag down to
  return to the current photo or release a short drag to stay in full screen.
- Cloud and self-hosted Activity keep the summary and thumbnail in place
  as details, larger previews and actions appear below. Cloud keeps per-display
  outcomes and confirmation before a possible duplicate send.
- Lineups show the reported schedule step in the list and detail. Previous
  and Next operate on the selected displays when supported.
- Saved connections show progress or a retry hint on the selected row.
  Reminders settings show the current selection count alongside sync status.
- Settings now separates connection details from switching. Saved servers and
  Cloud workspaces appear together, with a checkmark on the current connection.
- Settings opens full screen and stays open when you swipe down. Server
  Details groups Disconnect and Unpair in matching rows. Disconnect keeps
  the pairing, and Unpair still asks for confirmation.
- Configuration pages use lighter section headings and the shared paper
  background. Lineups show Dashboard thumbnails and cycle duration, and
  Offline Albums preview the selected photo order.
- Display maintenance puts common controls first and groups diagnostics and
  reset options separately. Health and Reminders show pending sync changes
  alongside the selected data.

## [0.9.0] - 2026-12-02

### Fixed

- Cloud Dashboards keeps showing loaded thumbnails when returning to the tab,
  going back from a dashboard, or refreshing.
- Restored the fine paper grid across Cloud and self-hosted screens in light
  and dark appearance.
- Bluetooth maintenance lets supported displays choose a saved Cloud workspace
  or self-hosted server without changing the app's connection. The current Cloud
  workspace is shown as already registered when it already holds the display.
- Pressing **Continue with Apple** dims the whole button evenly.
- **Saved Servers** and **Continue with Email** line up when switching between
  Self-Hosted and Cloud on the welcome screen with Apple sign-in available.
- Display battery icons follow the latest reported percentage in list and detail
  views. Unknown readings show a question mark. Wi-Fi labels use neutral styling.

### Added

- Existing Cloud accounts can sign in with Apple on iOS when the service offers it.
  If Apple shares a different or private email address, verify the existing Cloud
  email with a six-digit code before choosing a workspace.
- Cloud Dashboards can push to displays. Cloud display details show upcoming
  screens, and Activity shows Cloud and self-hosted results with per-display
  retry when available.
- On PicPak with compatible firmware, use **Change Server** in Bluetooth
  diagnostics to connect the display to a self-hosted Tesserae server.

- Cloud photos can be sent from Photos sharing or a fixed-device Shortcuts action
  without opening the main App first. A separate shortcut refreshes the current
  page. Persisted unsent photos and work refused by the system raster budget
  are kept for explicit App review and Continue; uncertain results never send again automatically. Account switching
  cannot redirect a saved target, and expired pending photos disappear from
  recovery views. Existing local and nearby Bluetooth sending are preserved.
- Native Cloud photo sending preserves per-screen framing and saves each display's
  generated, refused, unknown or unstarted result. Interrupted sends do not resume
  automatically; selected resend requires an explicit decision and warns when a
  display may already have received the image. Saved photos can be deleted and
  expire independently of the 30-day result history. Refresh Current Page does not change
  dashboard bindings or Lineup definitions.
- Cloud sign-in and read-only display and dashboard browsing, with saved
  connections, tenant selection, existing previews and explicit recovery for
  expired sessions or unavailable access. Switching back to a paired local
  server preserves its credentials. Cloud requests keep private previews out
  of the shared HTTP cache. This requires the Cloud native authorization API;
  System sharing uses the same saved identity and authorization.
- Native Dashboard configuration now supports conditional visibility, sliders
  with exact numeric entry, place search and manual coordinates, and color
  pickers with six-digit hex input and preserved legacy CSS/theme values.
  Hidden values, location time zones, revision conflicts and explicit Save
  retain their existing protection.

### Changed

- Welcome and Settings share the Nearby Displays layout with a compact logo
  and a centered empty state. Tap the exclamation mark on the logo for the
  **Maintenance Mode** guide, then tap outside to dismiss it. Maintenance
  devices show their name and model in the list. **Known Networks** is under
  **Settings → Displays**. The list uses compact grouped rows, and you can
  swipe a saved network to forget it.

- Cloud and self-hosted Dashboards share navigation, search, grouping, card and
  list behavior. The large title collapses while scrolling. Cloud remembers
  group collapse and dashboard order per connection, and Push from a display
  group targets that display.

- Disconnecting from a self-hosted server keeps it paired. Tap the saved server
  in **Saved Servers** to reconnect without a new code. Use **Unpair** in
  Server Details to revoke this device’s access.
- The welcome screen and **Choose Connection** show **Saved Servers** for
  paired self-hosted servers. **Saved Workspaces** appears on both screens
  when you can open a Cloud workspace without signing in again.
- The welcome screen uses shorter Cloud sign-in and **Enter Server Address**
  buttons with a shared text size. The email button is labeled **Continue with
  Email**.
- The Lineups list returns to the layout used on 29 October, with display
  headings, intent icons, compact status dots and Dashboard counts. Per-row
  planned-update messages and enabled/disabled badges are removed.
- Display details return to the layout used on 29 October, with current/next
  preview paging, Next in Line, a separate Connection & Power card, and expandable
  hardware information. Reconnection safeguards and battery icons based on the
  latest reported percentage remain in place.
- Lineup details return to the compact layout used on 29 October, with text-based
  Dashboard rows and schedule details behind a disclosure. Target-aware previews
  and multi-display send controls retain their correctness fixes.

## [0.8.2] - 2026-10-28

### Changed

- Photo composers default to filling the display and replace the Image Fit card
  with a compact preview button. Tap to show the complete photo or restore the
  previous Fill crop. App, Share and nearby Bluetooth sending use the same
  control; Blur, Stretch and Center are no longer offered in these composers.
- In-app Send closes as soon as a send starts, with progress, confirmation and
  failures shown in the message capsule. Failed sends can retry the submitted
  content and framing. Message progress indicators now use the theme accent.
- Send and Share use compact display choices with smaller trailing selection
  marks and a subtle selected background. Both composers now send from a paper
  plane button in the upper-right corner, keeping progress and readiness visible.

### Fixed

- Window-level message capsules animate in and out over 0.18 seconds, using a
  gentle fade and scale, or a fade alone with Reduce Motion enabled.
- Displays tracks card sizes instead of scroll-relative frames, avoiding
  whole-list state updates on every scroll tick while preserving drag reordering.
- Lineups groups matching records in one pass and reuses the result for its
  content and empty state instead of repeatedly scanning the collection.
- Displays uses the server's Lineups icon for its Manage Lineups action.
- Bluetooth icons beside display names are vertically centered in Send and Share.
- When Photos sharing cannot provide readable Live Photo motion, Share can
  request Photos access and retry the current shared item after approval.
  Limited Access must include that photo; Full Access also works. If access is
  declined or the photo is not included, the key photo and system-picker
  alternative remain available, with guidance for adjusting access in Settings.
  Recovery does not browse or match library photos.
- Live Photo sharing continues with the complete Live Photo when an advertised
  movie file cannot be read, preserving the key photo and loading the timeline
  without requiring Change Photo to reselect the asset.
- Sharing a Live Photo directly from system Photos automatically loads its
  motion and frame timeline. The legacy item-provider callback now preserves
  the concrete Live Photo class required for Foundation's class coercion.
- Send and Share use a shared preview header and layout: Change Photo, a
  centered canvas, frame controls, then the target display. Both adapt to
  accessibility text sizes; Share can replace media without leaving its draft.
- Displays home cards use a connection icon with Wi-Fi or Bluetooth consistently,
  including VoiceOver connection content. Wi-Fi signal values remain in device
  details instead of sharing the home-card slot with the Bluetooth mode label.
- In-app Send centers display previews vertically in their reserved canvas area
  for photos, videos and Live Photos, balancing the space above and below
  landscape panels while keeping frame controls and target selection stable.
- Live Photo frame controls show the key photo and timeline immediately in all
  composers, keep the timeline visible after restoring the key photo, and remove
  the extra expand/collapse labels. Loading optional motion leaves the key photo
  ready to send.
- Share Sheet recognizes Live Photo type declarations as well as object providers.
  If a source cannot supply motion through sharing, an inline system-picker action
  lets users select the complete Live Photo without leaving the composer or
  granting photo-library access. Cancelling keeps the shared key photo.
- Display details show the latest known firmware from associated Bluetooth
  readings or Wi-Fi heartbeats, including when the server has no firmware value.
- Hardware labels now recognize Elecrow CrowPanel, Good Display ESP32-133C02,
  ZecTrix NOTE4C, Bloomin8 Canvas, epdiy v7 and CrossPoint, plus Inkplate 13SPECTRA,
  Inkplate 6COLOR and Waveshare 7.3-inch e-Paper (F), with official marks for the
  four newly recognized manufacturers.
- Manufacturer logos scale with Dynamic Type alongside model names, including
  accessibility text sizes and narrow display columns.
- Elecrow, Good Display, ZecTrix and Xteink marks use transparent vector assets
  for smoother edges when enlarged.
- The floating Send button responds with a solid pressed state, spring feedback,
  and an optional light haptic when opening the composer, respecting Reduce Motion.
- Bluetooth Send readiness refreshes after authentication without requiring an
  Image Fit change.
- Message capsules sit directly below the Dynamic Island/status bar, independently
  of navigation titles and sheet positions, with pass-through background touches.
- Bluetooth status reports include saved battery percentages and firmware versions
  when the server advertises support, preserving each reading’s collection time.

- Send and Share keep remembered Bluetooth displays disabled until nearby discovery,
  route Bluetooth photos to one display exclusively, and hide connection chatter.
  Share previews retain a fixed canvas slot when switching panel aspect ratios.

- Xcode 16.4 builds keep AVFoundation track objects inside a nonisolated metadata
  operation and create Bluetooth/Share state inside its main-actor initializer,
  avoiding strict-concurrency errors and Swift 6.1 default-argument compiler crashes.
- Live Photo providers export motion within their Photos callback, returning only
  an immutable temporary-file lease across isolation boundaries on older SDKs.
- Share composer lifecycle and Bluetooth handlers use separate view expressions
  so older Swift compilers can type-check them without changing the UI.

### Added

- Share Sheet discovers authorized nearby Bluetooth displays in the existing
  device selector, marked with the Bluetooth logo. It reuses photo framing and
  video/Live Photo frame selection, keeps first pairing in the app, and closes
  only after the display confirms photo receipt. Shared metadata and immutable
  receipts preserve app records without sharing keys or photos with the server.

- Confirmed Bluetooth/Wi-Fi modes persist locally before upload to compatible
  servers. Foreground retries and server-scoped acknowledgements preserve offline
  observations; reports contain only mode, observation time, and `ios_ble` source.
  Device Details no longer presents the manual Bluetooth linking picker.

- Bluetooth battery status uses device-reported percentages in photo and
  maintenance views. Displays selects the newest dated percentage from Bluetooth
  or server status; polling cached server values does not refresh their age.
  Voltage remains in device details, and missing percentages remain unknown.

- Displays automatically associates authenticated Bluetooth records with the
  current server's displays by submitting a complete Wi-Fi MAC already known
  from Bluetooth to an authenticated lookup. Device lists do not expose MACs;
  older servers retain local observations. Confirmed
  Bluetooth mode appears immediately. Historical explicit associations are retained.

- Displays retains the last confirmed Bluetooth mode, battery readings, and
  verified Bluetooth photo preview locally across app restarts. Details show
  timestamps; authenticated full-MAC lookup associates differing BLE and server IDs.

- Dashboard cards and list rows open native settings on compatible servers:
  edit names, icons, display bindings, content/wake intervals, appearance, and
  declared Canvas configuration. Saves preserve unrelated content, detect
  concurrent changes, and keep existing secrets unless explicitly replaced or
  cleared. Older servers retain the web editing shortcut.
- Dashboard content settings now include individual Grid widgets, Canvas
  components, and structured data sources on compatible servers. Search
  reminder lists, publishers, and media players; order selected players by
  priority; and keep a single draft while moving between component pages.
  Resetting a field to its default is separate from clearing its value.

- Bluetooth maintenance on supported Tesserae displays offers Change Server.
  Use the server connected in Companion, or enter another server's address and
  device pairing code, then confirm Wi-Fi before saving. Wi-Fi-only repair
  continues to preserve the display's existing server registration.

- Activity can show only items that need attention, keeping retryable sends and
  failed updates easy to find while still allowing older history to load.

- Experimental native Bluetooth Photo v2: negotiate display geometry and
  packed pixel format from opted-in firmware, render photos locally, and send
  directly without a server. Manual mode retains the Maintenance → authorize
  → restart → button-to-send workflow. PicPak Photo v1 remains compatible.
  E1004, E1001, E1003 and Sticky firmware profiles require physical-device
  acceptance;
  see the [implementation handoff](docs/plans/2026-10-21-ble-photo-v2-implementation.md).
- Added E1003 landscape/16-gray regression coverage, including its
  1,314,144-byte native frame, final 96-byte transfer chunk, and Swift/C
  interoperability. The existing negotiated encoder handles its native format.

### Changed

- iPhone and iPad restore an independent Send button at the bottom trailing safe
  area, above bottom navigation when present. Scrolling content reserves its
  space; wide split layouts share one button outside the columns.
- Bluetooth photo sends close on confirmed receipt and show one brief confirmation
  on the presenting page, without a separate success sheet or Done button.
- Message capsules appear below navigation at the top of page content. Brief
  confirmations float; persistent or actionable messages reserve content space
  without moving titles or the independent Send button.

- Page action capsules share one DesignSystem component across root and detail
  pages, including Dashboard settings, display details, Library folders and
  Lineups. Icons, touch targets, spacing and disabled states stay consistent.
- Dashboard choice and Lineup selection pages use the shared action capsule.
  Duration sheets use the paper backdrop, modal header icons share sizing, and
  Dashboard preview actions keep their symbols inside the target at large text
  sizes. Nearby Displays puts Done in the standard confirmation position.

- Nearby Setup & Maintenance keeps a concise entry guide visible alongside
  discovered displays, with Refresh Button and PicPak Button timings, the
  20-second hold limit, code scanning, and session timeout and exit instructions
  in English and Chinese.

- Bluetooth records are maintained automatically: newer confirmed state replaces
  old state, confirmed Wi-Fi mode restores server previews and reclaims Bluetooth
  thumbnails even when the server image is unchanged,
  and a confirmed factory reset clears the record. Associated displays no longer
  show a binding picker or Forget Bluetooth Record button. Conflicting full MAC
  evidence repairs stale manual associations without discarding device state.
- Nearby maintenance uses remembered authenticated model information for a unique
  hardware hint. Ambiguous broadcasts show Nearby Display until identified,
  instead of labelling a known PicPak as Custom display.

- Bluetooth photo previews retain the original colours and the exact sent crop,
  rather than showing the e-paper's quantized pixels. Only confirmed sends replace
  the saved thumbnail. Existing processed previews update after the next send.
- Display details reuse Status, Last Seen and Battery for Bluetooth information;
  duplicate Bluetooth fields and explanatory blocks have been removed.
- Dashboard component settings now show title/value rows, inline switches,
  searchable groups by control type, and dedicated editing pages containing
  help and reset actions. Read-only fields display the server's explanation.
- Dashboard Settings uses a large preview with a corner push button and a
  checkmark save action.
- Dashboard icon selection now shows a visual grid of Phosphor icons.

- Bluetooth photo packets now fit the connection's ordinary-write capacity,
  within the receiver's advertised limit. Updated PicPak and native Photo v2
  firmware can opt into a four-packet write-without-response window with iOS
  backpressure, cumulative acknowledgements and correlated status-based recovery.
  Older firmware retains response writes and its advertised window; pixel
  formats, photo keys and whole-image SHA-256 verification are unchanged.

- Dashboard settings use compact field rows and separate pages for display,
  update, and appearance preferences. Field help and reset actions are available
  on demand; choice lists show selections once and keep Done within reach.

- Displays, Dashboards, Library, and Activity share a toolbar with consistent
  widths, Tesserae theme colours, and full-size touch targets for page actions
  and Settings. Send remains independent at the bottom trailing edge.

- Offline Album setup and review use shorter explanations focused on playback,
  display support, and storage. Photo ordering stays in the Album draft when
  returning from its ordering page, without a separate Apply step.
- Activity uses clearer status labels and explanations, distinguishing content
  prepared by the server from a confirmed physical display refresh.

- Added iPad device support and iPhone Duo
  adaptation while retaining iOS 18 compatibility. Displays use collapsible
  list/detail navigation; Dashboards use full-width adaptive cards and modal
  push previews. Root Send uses the system toolbar without a nested Settings action.
  Ordinary iPhones stay in portrait while iPad and Duo retain window adaptation.
- Photo, nearby-device and Share Extension composers adapt to the available
  space while preserving draft, target and framing state. Gallery thumbnails
  and forms now respect window width; camera previews follow device rotation.
- Added phone/iPad/Duo UI regression coverage and a physical-device release gate.

- Adopted Tesserae's Paper branding across the app and Share Extension:
  brick-red actions, warm paper surfaces, and matching light/dark colours.
  Native iOS typography, navigation, controls, gestures, and card shapes
  remain in place; the decorative background grid and glow are removed.
- Updated the App Icon and Onboarding mark to the official ink/red/paper
  artwork. The App Icon uses the upstream full-bleed square with an opaque
  1024 px export; the Onboarding mark gains a subtle edge in dark appearance.
- Separated brand actions and selection from status: success uses green,
  warnings ochre, errors a dedicated danger token, and progress/information
  blue. This includes Activity, display freshness, Bluetooth photo sending,
  offline albums, and Share Extension completion.
- Replaced the teal Shortcuts tile and built-in sample image. User photos,
  Dashboard previews, and manufacturer artwork retain their source colours.

### Fixed

- Long-pressing or dragging a Display card to reorder it no longer opens its
  details when released. A separate tap still opens the display normally.

- Switching a display back to confirmed Wi-Fi mode immediately restores its
  server preview, including when that image has not changed. Existing stale
  Bluetooth thumbnails are reclaimed automatically on app launch.

- PicPak Bluetooth discovery and photo connections require its assigned hardware
  code 20, keeping Seeed EE03's code 11 separate. Update both Companion and
  PicPak firmware; older PicPak firmware using code 11 is no longer recognized
  as PicPak.

- Dashboard push and Lineup preview sheets keep a continuous background below
  the action button, removing the mismatched strip along the bottom edge.

- Send closes automatically after a successful photo or link send, returning to
  the previous screen with a brief confirmation. Failed or unconfirmed sends
  keep the photo, framing, link and display selection available for retry.

- Photo framing responds immediately when dragging from a cropped edge or
  reversing direction at a pan/zoom limit. Releasing or interrupting a gesture
  preserves the visible crop, and repeated drags keep the controls hidden until
  editing pauses in Send, the Share Sheet, and Bluetooth photo sending.
- Offline Album editors ask before discarding unsaved changes on Cancel or
  swipe-down, including while changing photo order. Checking and saving an Album
  prevents edits or dismissal until the operation finishes.
- Failed Activity history stays visible after its temporary local job card
  expires, instead of both records disappearing from the list.

- Restored the return from Lineups to Displays in wide windows, including
  switching directly to a display from the sidebar.
- Improved Paper text contrast with a brighter dark foreground tint and a
  separate darker fill for white-label actions; the light warning colour
  also meets the normal-text contrast threshold on cards and tinted banners.
- Made display metrics and selections, Lineup summaries, and Gallery folder
  cards reflow at accessibility text sizes. Removed fixed Lineup caption heights and kept
  decorative symbols inside their badges.
- Made Bluetooth setup steps scroll in a full-height sheet at accessibility
  sizes. Photo and link pickers use native menus at those sizes, including
  the Share Extension, while retaining segmented controls at standard sizes.
- Filled missing Chinese labels in Settings, Lineups, nearby setup, and the
  Share Extension, including image-fit labels and descriptions previously
  displayed as unlocalized enum strings.

- Grouped display cards into native buttons for one VoiceOver stop per device,
  retained accessible reorder actions, and exposed selected display targets.
  Lineup enablement now uses a native switch with its actual on/off state.
- Expanded refresh, detail, preview paging and framing controls to 44 pt hit
  targets; kept long server/device names readable with accessibility text.
  Preview target captions now wrap fully in Send and the Share Extension.
- Made custom Gallery, display and Bluetooth transitions respect Reduce
  Motion; full-screen photos expose VoiceOver zoom adjustments.
- Corrected the empty-photo prompt on its always-white preview canvas and
  the destructive Settings label on dark grouped backgrounds.

### Development

- Added small-screen long-name, keyboard, rotation, accessibility semantics
  and hit-region regressions, plus real VoiceOver traversal/photo-semantics tests when
  the iOS 27 testing service is available.
- Updated the existing Simulator-only Vision smoke-test skip to recognize
  the newer missing-inference-context error format. Physical-device runs
  and other Vision errors still follow the normal test path.

## [0.8.0] - 2026-10-05

### Added

- Cycle Lineups now offer a daily start time. Each day starts with the first
  Dashboard at that time, with the cycle paused beforehand; times use the
  Tesserae server’s time zone.
- Lineup editors ask before discarding unsaved changes when going back, cancelling,
  or swiping down, including while a display or Dashboard picker is open.

- Device cards and hardware details now recognize M5Stack, Soldered, paperlesspaper,
  Amazon Kindle, Kobo, and reMarkable hardware, with matching manufacturer logos.
  The catalog includes Kobo's Clara Colour and Libra Colour, plus readable names
  for additional Seeed, Pimoroni, Waveshare, and Xteink models. Generic protocols
  keep a neutral identity rather than claiming a manufacturer.

- Daily and Keep Fresh Lineups can now target selected displays or follow their
  Dashboard's display bindings. Existing target choices are preserved when editing.
- Search Dashboards and Lineups by name. Dashboard search reveals matching items
  in collapsed groups and preserves the original grouping and order when cleared.
  Reordering is unavailable while filtering.
- Dashboard previews now offer an Open in Tesserae shortcut when the server
  provides a web address, giving quick access to the web editor.

- PicPak's Bluetooth photo editor now shows battery voltage, a low-battery warning
  when reported, and refresh speed. Expand the status row for screen mode and
  firmware version. Requires compatible firmware for the additional status values.
- PicPak Screen Mode in Bluetooth Maintenance: choose Automatic (Wi-Fi) or Manual
  (Bluetooth) with compatible firmware. The mode is confirmed by the display;
  photo authorization is stored in this iPhone's Keychain.
- Direct Bluetooth photo sending to PicPak. Press the display's button in Manual
  mode with the app open to show a compact invitation; tap Send to open the photo
  editor, using the same preview, framing gestures and Image Fit layout as Send.
  Crop, Auto Frame, Fill/Fit,
  local four-colour processing, verified transfer progress and cancellation work
  without a Tesserae server. Requires the matching PicPak BLE photo firmware.

- Added Bluetooth maintenance for supported PicPak firmware, including a Refresh
  Speed setting with 5 s, 10 s, and Native options. The setting shows the device's
  confirmed value and applies on its next refresh. PicPak Wi-Fi repair works
  without contacting the saved Tesserae server.

- Reminders and Health settings now offer independent per-server snapshot retention: 1, 2 (default), 7, 30, or 90 days, or Never. Sync applies a changed period even when content is unchanged; longer periods and Never require server support.

- Added on-device Auto Frame to Fill previews in Send and the Share Sheet.
  Photos are composed automatically on first preview, with up to 2× zoom for
  smaller subjects within the server's limit. Manual edits and resets are preserved.
  It prioritizes complete faces and allows partial crops of other subjects
  for the current display aspect ratio, with manual adjustment still available.
  Share retries preserve the confirmed composition. Apple Intelligence is not required.
  The gesture hint bar now fits its icons and zoom level in a compact, centered bar.
  A green wand indicates automatic composition; manual edits clear its highlight.
  The hand is a gesture cue without a help popup; controls and the zoom level
  share even visual gaps despite their different widths. Tap the wand to compose again.
  Shared photos default to Fill when no saved layout preference exists.
- Display details now show the server-projected update queue under the
  "Next in Line" card, listing the following Lineup advances and refreshes
  alongside the immediate countdown, each row with its dashboard icon.

### Changed

- Dashboard selection uses lighter rows with clear ordering and accessible move
  and remove actions. Per-Dashboard duration sheets fit their content.
- Display details keep the current screen, update queue, connection and battery
  visible while placing hardware and panel fields in a collapsible Device Details
  card with a matching hardware icon.

- Lineup setup groups related choices together and removes repeated type labels
  and premature validation notices. Cycle and Manual reveal Dashboard selection
  after choosing a display; selection and timing guidance stays beside its controls.
- Hardware badges keep long model names readable by wrapping beneath the logo
  when needed, including with larger accessibility text.

- Library photo previews retain a small window around the current photo within a
  cache budget, while preserving the current original for zooming and sending.
- Display ordering now offers VoiceOver Move Up and Move Down actions with position
  announcements.

- PicPak Bluetooth connection and result messages are centered in compact
  sheets. A successful photo transfer now returns to a small confirmation
  with a single Done button.
- Other Servers now sizes its sheet to the server list and connection controls,
  with scrolling for longer content. Its duplicate Bluetooth maintenance entry
  has been removed; onboarding, offline recovery, and Settings retain that entry.
- Renamed the Display detail timeline card from "Next Update" to
  "Next in Line" so it reads as part of the Lineup experience instead of a
  generic refresh countdown.
- Unified Lineup type naming across the app to Tesserae's canonical set
  (Daily / Cycle / Keep Fresh / Manual), including the "Next in Line" reason
  labels, instead of ad-hoc wording like "Lineup rotation" or
  "Interval schedule".
- Reordered the Health settings page to match Reminders: sync status is now
  the first section, followed by Health access, the Share toggles, and sync
  controls; the status row also shows "Syncing…" while a sync is in progress.
- Removed the redundant Data Access section from Health settings (the Share
  toggles and footer carry the disclosure) and replaced "Review Health Access"
  with a "Manage Health Access" guide to the Health app's per-app permissions,
  including an action that opens the Health app; iOS does not expose a public
  deep link to the per-app screen or re-present the authorization sheet after
  it has been answered.
- Anchored the Stop Sync confirmation dialogs in Health and Reminders settings
  to the action buttons that trigger them instead of the whole page.
- Reminders settings now include an icon-labelled "Open in iOS Settings" link,
  renamed the Lists section to Share, and show how many items were synced under
  each selected list.
- Reminders settings Share list now uses the same toggle switches as Health
  instead of checkmark rows.
- Reworked Health and Reminders Sync Status into compact native settings rows
  for the current state, last sync, included data, and primary action, while
  keeping Settings and detail-page status wording aligned.

### Fixed

- Existing single-Dashboard Cycle and Manual Lineups remain editable. Duration
  controls preserve and display intervals longer than 24 hours, up to seven days.
- Lineup time pickers preserve the server’s wall-clock time across phone time zones
  and daylight-saving transitions.

- Switching or re-pairing servers now discards results and authentication errors
  from the previous connection, including Gallery, Lineups, sends and job updates.
  Server-specific navigation and open editors reset with the connection.
- Reminders and Health sync remain bound to the server where they started; changing
  or disconnecting servers stops old work from uploading or changing the new
  server's settings. Opening the same server's settings preserves a running sync.
- Full-screen Library photos now use available thumbnails while originals load and
  show a retry action when the full-resolution preview fails.
- Nearby display reconnects now wait for the previous Bluetooth connection to
  close and ignore late callbacks from other displays.

- PicPak discovery and photo authorization instructions consistently use
  firmware 0.9.4's 10-second maintenance hold, releasing before 20 seconds.
- PicPak's Bluetooth photo editor now responds to short crop drags without
  first moving the sheet or scrolling the page.
- Offline Displays keeps its large title directly below the connection controls,
  hiding the Settings navigation row to avoid unused space above the list.
- Saved-server reconnection no longer blocks access to cached screens or local
  Bluetooth maintenance. Connection probes time out after eight seconds, with
  retry, nearby-server selection, and manual address entry available while offline.
  Switching servers preserves the previous pairing until the new pairing succeeds.
- Bluetooth diagnostics, restart, and Wi-Fi maintenance remain accessible without
  a paired server. Initial display registration still requires a reachable server.
- Treated HealthKit's no-data result as an empty day instead of a failed Health
  sync, and kept an existing server snapshot's freshness authoritative when a
  later refresh attempt fails.
- Aligned Reminders with Health when Share selections change: both now show
  pending changes, and Included counts continue to describe the last
  successfully uploaded snapshot until the next sync succeeds.
- Rebuilt Display card long-press reordering around one stable lifted card and
  an in-list destination placeholder, preventing duplicated previews, jumping
  offsets, stale drop positions, and blocked vertical scrolling while
  preserving tap-to-open behavior.
- Refreshed the Display timeline immediately after a manual dashboard push,
  image or link send, history resend, or Lineup playback action so the
  projected queue reflects the manual change right away.
- Hid the "Next in Line" card entirely when the server projects no upcoming
  events for a display, instead of showing an empty "no scheduled update"
  card.
- Refreshed the "Next in Line" timeline while it shows the waiting state and
  whenever the display checks in, so the card stops saying "Waiting for
  display" after the screen has actually woken and rendered a new frame.
- Anchored the Display timeline countdown to the event shown when the card
  first renders it, so the progress bar counts down smoothly and no longer
  jumps or restarts when the server re-projects slightly different times.
- Anchored Clear Wi-Fi and Factory Reset confirmations to their corresponding
  maintenance actions so the system prompt no longer appears offset from the
  selected row inside the resizable nearby-display sheet.
- Stopped showing a "Something Went Wrong — No job with that id" alert when a
  tracked push job has expired on the server after its 24-hour retention
  window; the stale activity card is removed instead of being retried on every
  launch.

## [0.7.0] - 2026-08-18

### Fixed

- Matched new-display onboarding to maintenance: compact discovery prompts keep
  the brand logo and model badge, while the connected Wi-Fi page shows separate
  Manufacturer and Model rows. Onboarding instructions and status messages now
  wrap instead of being compressed or clipped.
- Declared the required Health update usage description for App Store
  validation while keeping Tesserae's HealthKit access explicitly read-only.
- Allowed a displayed Bluetooth setup QR code to be scanned again after
  closing setup, using a fresh encrypted channel for every reconnect without
  weakening replay protection.
- Colored both the icon and label red for the destructive Clear Wi-Fi Settings
  and Factory Reset maintenance actions.
- Made Display card reordering smoother by keeping drag-time order changes
  local to the page and saving the final order only when the drag ends.
- Preserved an existing display's server URL and device token during a
  Wi-Fi-only Bluetooth repair instead of accidentally requiring a new device
  pairing code when the app uses a different URL for the same server.
- Closed the active Bluetooth session when a nearby-display sheet is dismissed
  and prevented callbacks from that old session from interfering with an
  immediate reconnection. The maintenance screen now appears only after the
  first authenticated diagnostics response succeeds.
- Prevented Apple Health sync from terminating the app when it builds the
  seven-day Activity Summary query on a physical iPhone.
- Kept rounded Health workout durations within their uploaded start/end
  intervals so valid snapshots are accepted by the server.
- Filled the entire nearby-display sheet with the patterned background when it
  is dragged from its compact height to the expanded detent.
- Hid the Offline Album Review action until an existing Album has actual
  unsaved configuration changes.
- Showed an explicit acknowledgement after restart, Wi-Fi clear, and factory
  reset commands so the expected Bluetooth disconnect no longer looks like an
  unresponsive maintenance action.
- Recognized each temporary Bluetooth session by its advertised session ID so
  a display can offer maintenance again without relying on a precisely observed
  advertising gap.
- Allowed nearby setup and maintenance prompts to appear again when a display
  leaves Bluetooth mode and later starts a new session, without requiring the
  Companion app to be restarted.

### Added

- Added brand and model identification for nearby Bluetooth displays before
  connection, with the same hardware presentation carried into Wi-Fi setup.
- Added a capability-gated Next Update timeline to Display details, showing
  server-projected Lineup advances, Keep Fresh repaints, and Home Return without
  predicting event-driven refreshes.

- Added Sonos-style foreground discovery for nearby Tesserae displays, with a
  guided Bluetooth onboarding and maintenance flow. Users can authenticate by
  scanning the display's temporary QR code or entering its six-digit system
  passkey, choose and test Wi-Fi, register the display with the current
  Tesserae Server, inspect current network and diagnostics, restart it, clear
  Wi-Fi settings, or factory reset it. Nearby Displays lists networks configured
  for that system from this iPhone, with opt-in device-only Keychain password
  storage and a Forget control. Bluetooth shuts down with the bounded device
  maintenance session and normal operation continues over Wi-Fi.
- Added optional haptic feedback for sends and Gallery outcomes, custom display
  selections, display and Dashboard reordering, Lineup ordering, screen preview
  paging, and image-framing alignment or zoom limits. A shared Settings toggle
  controls feedback in both Companion and its Share extension.
- Added the server-gated Apple Health runtime. Users choose Activity, Sleep,
  and Workouts independently, review every requested Health read type and
  uploadable field before Apple's authorization sheet, and sync a bounded
  seven-date `health.summary` snapshot directly to their paired Tesserae
  Server. The app normalizes sleep by wake date, keeps workout start/end and
  bounded segment summaries, derives stable per-server opaque workout IDs,
  refreshes on foreground or manual sync, and deletes the raw server snapshot
  when sync is stopped. Routes, location, heart rate, raw samples, HealthKit
  identifiers, source/device identity, events, and free-form metadata remain
  excluded.
- Added the accepted contract-only Offline Album 0.13 foundation: one nested
  Album per Gallery folder, optional operator-granted authoring permission,
  explicit photo order and playback settings, server-computed target preflight,
  runtime frame-cache limits, exact-versus-estimated storage projections,
  desired-versus-observed status, named conflict takeover, ETag-protected Web/App
  updates, typed capability-race failures, and server-normalized photo order.
  Older firmware may omit progress counters and manifest versions. OpenAPI,
  fixtures, Swift models, client methods, mock behavior, and tests are included;
  the Tesserae route adapter and native Library setup UI remain separate
  follow-ups.
- Added the capability-gated native Offline Album setup and management flow in
  Library folders. Companion can select server-reported eligible displays,
  configure album-wide layout and playback, arrange photos into a custom
  drag-and-drop playback order or restore folder order, review server-computed
  frame and storage preflight, explicitly resolve existing Album bindings, and show
  desired versus last-observed sync state without claiming a live current
  photo. The flow is usable against the mock client while production remains
  hidden until Tesserae advertises the `offline_albums` capability.

### Changed

- Simplified Health settings with progressive disclosure, shorter permission
  and privacy text, and fewer repeated explanations.
- Restyled Nearby Displays with compact known-network rows and a clearer
  device-name, hardware, and maintenance-status hierarchy. Maintenance now
  lists manufacturer and model as separate fields, and Data & Privacy icons
  use the Tesserae accent instead of unrelated system colors.
- Simplified nearby Bluetooth setup and maintenance with compact task-sized
  sheets, one dismiss control, progressive Wi-Fi password entry, collapsed
  recent events, and less repeated device and completion text.
- Added an Apple-style Known Networks section to Bluetooth Wi-Fi setup using
  networks previously configured from this iPhone, automatically loading an
  opted-in Keychain password. Removed the read-only Tesserae System section;
  setup continues to use the App's complete configured server URL and port.
- Replaced the text-heavy nearby-display introduction with shorter setup and
  maintenance wording plus a branded Tesserae e-paper display illustration.

## [0.6.3] - 2026-08-15

### Added

- Added a server-gated native Gallery for browsing internal and external
  folders, creating server-normalized internal folders, and importing multiple
  Photos selections through a per-image upload queue with stable idempotency
  keys and individual retry state. Authenticated thumbnails stay in memory,
  external folders follow the server's read-only decision, and existing Gallery
  images can enter the current display-aware Send composer without depending on
  Offline Album or device frame-cache support. Folder details use a dense
  Photos-style grid with persistent square/original-ratio modes and pinch or
  menu zoom controls.
- Defined the accepted native Gallery contract for browsing internal and
  external folders, creating internal folders, and uploading Photos one image
  per idempotent request. Gallery-specific limits, default read/write scopes,
  server-owned privacy normalization, opaque resource identifiers, and a
  reusable device-capability support state prepare the server adapter and iOS
  surface without exposing host paths or enabling destructive management.
- Added the contract-only Apple Health seven-day summary proposal. The strict
  `health.summary` source independently gates Activity, Sleep, and Workouts,
  preserves sleep and workout timing, uses stable per-instance opaque workout
  IDs, bounds every list and metric, and explicitly excludes routes, heart rate,
  raw samples, HealthKit identifiers, source/device identity, and free-form
  metadata. Synthetic fixtures, Swift transport models, privacy disclosure, and
  contract tests are included; HealthKit authorization, queries, settings UI,
  server storage, and widgets remain separate follow-up implementations.

### Changed

- Presented nearby display discovery as a compact rounded bottom sheet, then
  expanded it only after the user continues into setup or maintenance.
- Message capsules now keep feedback to one compact line with shorter Send and
  connection wording. Progress updates no longer reanimate the entire capsule,
  and presentation uses a lighter fade-and-scale transition for smoother motion.
- Fill sends to displays with different aspect ratios now keep independent
  framing for each ratio while same-ratio displays share one position and zoom.
  The existing display preview picker switches between those framings, and both
  Companion and the Share extension submit and retry one existing image request
  per ratio group without changing Tesserae's server contract.
- Replaced the bright square Pimoroni mark in Displays with the official
  horizontal wordmark, rendered in a quieter adaptive monochrome treatment.
- Replaced the slogan-bearing Waveshare wordmark in Displays with its compact
  official green glyph.
- Presented Gallery as the top-level Library destination so photo browsing,
  uploads, framing, sending, and Offline Albums read as reusable content
  management rather than plugin configuration. Send is now a raised global
  action at the bottom-right that opens a large composer sheet and returns to
  the previous tab, leaving the bottom bar to four persistent destinations.
- Gallery photo imports now run as an app-level queue with a compact progress
  capsule at the top of the screen. Selecting photos no longer opens a blocking
  detail sheet; tapping the capsule reveals per-photo status and retry controls,
  while successful batches briefly confirm completion and failed batches remain
  available for review. Upload progress and Send success feedback now share the
  same app-level message center and compact capsule treatment. The center
  replaces duplicate updates in place, prioritizes urgent persistent notices,
  queues lower-priority feedback until it is visible, and only then starts its
  automatic dismissal timer. Connection failures now use the same persistent
  capsule with an inline Retry action.
- Refined the Gallery contract after the first Tesserae server implementation:
  accepted upload types and stored image types are now distinct, existing GIF
  and BMP files remain browseable, HEIC and HEIF uploads explicitly normalize
  to JPEG, folder names are documented as server-normalized storage names, and
  stale device reports carry a dedicated capability reason without being
  mistaken for unsupported hardware.

### Fixed

- Send submissions now report their in-flight state through the shared top
  message capsule instead of replacing the Sheet button with a local spinner.
  Transient messages also retire with the Sheet that presented them rather than
  replaying as a second notification on the root screen; persistent upload and
  connection notices still hand off across presentation layers.
- Send sheets opened from Library or the global Send action now prioritize
  photo-framing drags over interactive sheet dismissal, preventing the first
  drag from being swallowed and the photo from jumping when framing begins.
- Gallery grid modes now use deterministic full-width sizing: Square Photo Grid
  strictly center-crops every thumbnail into an equal square, while Aspect Ratio
  Grid remains populated and preserves each photo's reported dimensions after
  switching modes or changing density.
- Gallery browsing now animates grid-density changes from anywhere in the folder
  canvas, suppresses accidental photo opens after a pinch, pages through folder
  photos in order with a visible position count, and offers a chrome-free
  full-screen viewer with isolated pinch/double-tap zoom, panning, horizontal
  paging, and swipe-down dismissal.
- Gallery loading indicators now keep their labels on one readable line instead
  of collapsing into a narrow vertical stack while an empty folder view loads.
- Gallery photo details now load the authenticated full image and keep the
  preview, metadata, and Send action in a stable full-width layout instead of
  allowing the preview container to collapse to a thin vertical strip.
- Daily and Keep Fresh Lineups no longer send an empty explicit Display target
  list when they rely on Dashboard bindings, allowing Tesserae to create them
  without reporting an unknown target.

## [0.6.2] - 2026-08-14

### Added

- Added server-gated native Lineup creation and editing for Daily, Keep Fresh,
  Cycle, and Manual setups. The sheet-based editor follows Tesserae's guided
  setup semantics while adapting them for iPhone: Daily and Keep Fresh derive
  their display from one Dashboard, Manual and Cycle choose one target before
  selecting two or more compatible Dashboards, and the grouped picker supports
  search and ordered selection. Wheel-style time and duration controls provide
  selection feedback; selected Dashboards support direct drag reordering and
  swipe-to-remove interactions, and unassigned Dashboards are bound only when
  needed. Native permission guidance and conflict-safe saves use the Lineup
  version returned by Tesserae. Playback and grouping use Tesserae's resolved
  action targets instead of inferring authorization from Dashboard bindings in
  the app.

### Changed

- Primary tabs now use one consistent trailing toolbar: Settings remains in a
  stable rightmost position, while Dashboards places its view-specific action
  immediately beside it in the same system-rendered group. The low-frequency,
  destructive Clear Activity action now lives with Apple Reminders under the
  renamed Data & Privacy settings section instead of occupying Activity's
  toolbar.

### Fixed

- New and edited Lineup forms now dismiss the name keyboard when the user
  drags vertically, including short forms that do not have enough content to
  begin native scrolling.

## [0.6.1] - 2026-08-13

### Changed

- Dashboard Push and Lineup playback preview sheets now place the Dashboard
  name and target resolution beneath the image, matching Send's preview
  hierarchy, and avoid adding extra bottom spacing above the system safe area.
- Dashboard browsing now shares the same information hierarchy as Lineups:
  ordinary Display groups omit diagnostic resolution text, Dashboard icons use
  a dedicated leading position, and compact rows open preview and Push options
  through a standard disclosure indicator. Preview cards retain their explicit
  Push shortcut.
- The Clear Activity menu now uses the same red destructive trash icon as its
  confirmation action.
- Lineup overview rows now prioritize the currently shown Dashboard beneath
  each name, move the Lineup type and Dashboard count into quieter supporting
  metadata, and omit the generic subtitle from ordinary Display groups.
- Tapping a Dashboard inside a Lineup now opens the same fitted preview sheet
  used by Dashboards, with playback-specific `Play on` actions and target
  selection. The existing play button remains available as a direct shortcut,
  while the current Dashboard is identified as Now Playing instead of being
  pushed again.
- Lineup details now use the Dashboard list as the single playback surface.
  Each Dashboard can be selected directly, the current one remains highlighted,
  and redundant preview-theme, Previous, and Next controls no longer repeat the
  same state above the list. Unreported state and the next automatic change stay
  visible in the list header when relevant.

## [0.6.0] - 2026-08-11

### Added

- Added capability-gated native Lineups read and control, including runtime and
  advanced behavior details, bound-display targeting, synchronous
  enable/disable, and Job-backed next/previous/play actions. The Companion 0.8
  contract preserves complete Deck-compatible definitions; existing tokens
  re-pair for the new scopes, while native authoring remains a separate phase.
  Lineups are reached from Displays so the app retains its four primary tabs;
  their display-grouped list and streamlined detail view foreground the current
  dashboard over a preview backdrop, reduce duplicate position and state labels,
  keep manual Dashboard selection in one place, and leave targets and advanced
  behavior secondary. The detail view uses bound displays from its first frame
  and loads the backdrop directly from the Lineup page, avoiding transient
  selection prompts and missing previews while entering a Deck. Manual
  Dashboard changes update the Now Showing card without a waiting animation or
  blocking the Enabled switch; the switch now reflects taps immediately while
  its server update completes.

### Changed

- Lineup list rows now separate type, Dashboard count, and current playback into
  compact, baseline-aligned visual metadata with short dividers and a tighter
  title-to-metadata rhythm, with each row centered between the card edge and its
  dividers. Enabled status moves from repeated text into the Lineup icon's
  lower-right status badge. Detail disclosures now adapt to Manual, Daily,
  Interval, and Cycle behavior, prioritizing useful schedule and timing
  information instead of repeating low-level trigger and sync fields.
- Send and Share Sheet now use the same compact composer spacing, display-
  selection rows, and large-text preview labeling. Dashboard Push also adopts
  the Share Sheet's rounded modal Cancel treatment, while every app-owned
  screen and form uses the Tesserae paper background. Share Sheet keeps its
  primary Send or Retry action visible beside Cancel in the top toolbar instead
  of repeating a full-width button below the composer.
- Successful sends no longer require dismissing an alert: Send shows a brief,
  non-blocking confirmation, while Dashboard Push and Share Sheet close after
  acceptance. Blocking alerts remain reserved for errors and decisions that
  need attention.
- Send now places display selection directly below Source and consolidates the
  photo preview footer into one centered `display name · resolution` selector,
  removes the repeated Previewing on label and file-size metadata, and uses
  consistent title-to-content spacing across sections.

### Fixed

- Missing Companion scopes now surface as permission errors without marking
  Tesserae offline or discarding a valid pairing. Older pairings that lack
  Lineups read/control are directed to pair again.
- Apple Reminders sync actions now align their titles consistently despite
  using different symbols.
- Lineups now distinguish definitions with no resolvable display from bindings
  to unavailable displays, follow member Dashboard bindings when a timed
  Lineup has no explicit display, and explain Home Dashboard startup and
  idle-return behavior when the server provides those details. Manual Lineups
  also hide timer-only dwell, mode, priority, hold, and Smart Sync values, and
  identify pre-render cadence as Background refresh. Inferred Daily targets now
  show only the resolved display name without exposing binding implementation
  details.
- Open in Tesserae now reaches the Lineup editor and remains compatible with
  older servers that advertised the legacy `/decks/{id}` path.
- Share Sheet image sends now match Send Photo's Fill editor with drag-to-
  position, pinch-to-zoom, reset, and selected-display preview switching. The
  chosen framing is also preserved for queued retries instead of falling back
  to an unframed centered Fill. High-frequency framing changes remain local to
  the preview and commit only when the gesture ends. The canvas now takes
  priority over the surrounding Share Sheet scroller, so short drags respond
  immediately instead of jumping after the scroller's recognition delay.
- Preview controls now grow and reflow for larger Dynamic Type sizes instead
  of clipping text in fixed-height rows. The preview-display selector also
  becomes non-interactive and hides its menu chevron when fewer than two
  displays are selected, making its state clearer.
- Choosing a photo from the preview is now limited to the visible rounded image
  canvas instead of also responding to taps in the surrounding preview slot.

## [0.5.2] - 2026-08-05

### Added

- Dashboards can now switch between the existing preview-card layout and a
  compact, remembered list layout that hides artwork and keeps Push on the
  trailing edge of each row. Push confirmation still loads and shows the
  target-specific preview from either layout.

### Fixed

- Explicitly user-initiated Photo, Link, Dashboard, Share Sheet, and Resend
  actions now bypass quiet hours automatically, matching Tesserae's manual-send
  behavior while Scheduler, Rotation, and Shortcuts automations remain quiet.
- Dashboard lifted cards and the shared Dashboard/Display reorder labels now
  use their rounded outline as the drag-preview shape, removing the pale
  rectangular edge around Dashboard drags.
- Expanding Dashboard groups with many cards now keeps their view hierarchy
  warm, avoids repeated row-order work and full-group alpha masking, and
  defers preview refresh work until after the transition, reducing animation
  hitches while hidden card controls remain unable to receive taps.
- Dashboard groups now switch their content and disclosure state immediately,
  avoiding animated frame sequences when expanding or collapsing sections with
  many cards.
- Dashboard logos now use a consistent icon slot and vertical alignment with
  their names in both card and list layouts.

## [0.5.1] - 2026-08-04

### Changed

- Display cards, Dashboard display-group headers, and Display drag previews now
  use the display's server-configured Phosphor icon, with the existing panel-
  orientation symbol retained when an unknown icon slug is received. Display
  cards place freshness as a compact status dot on the icon so the brand and
  model row remains visually distinct.
- Dashboards are grouped under every display they are bound to, with independently
  collapsible group headers whose state is remembered per Tesserae instance, and
  an additional Shared Displays group for multi-display dashboards. Group
  transitions keep preview cards stationary while the section closes, reuse
  decoded preview artwork for smoother reopening, and prevent hidden controls
  from receiving taps. Opening a dashboard from
  one display keeps the preview
  confirmation sheet, removes repeated target metadata, and targets that display
  directly. Shared Displays retains the preselected bound-display picker for
  selective multi-display pushes, with scrolling prioritized over sheet resizing
  so changing a selection no longer jolts the sheet.
- Dashboard drag previews now use the same server-selected Phosphor icon as
  their cards. Display cards gain the same long-press drag ordering, retain
  their order per Tesserae instance across refreshes, apply that order to Send
  target and preview menus, and use a clearer display-shaped tab icon.
- Enabled Apple Reminders sync now performs a catch-up check whenever the App
  becomes active. Foreground and EventKit triggers share one debounced path,
  skip uploading unchanged content while the server snapshot remains fresh,
  and republish when content changes or the snapshot is missing or stale;
  Sync Now continues to force an upload.

### Fixed

- Display cards now distinguish a tap for details from a long-press drag, so
  display ordering can be changed reliably without the detail button consuming
  the drag gesture.

## [0.5.0] - 2026-08-03

### Added

- Personal Data settings can now request Reminders access, select up to 20
  lists, and enable, refresh, or delete one strict expiring snapshot. Once
  enabled, the App observes EventKit database changes for its full process
  lifetime, coalesces bursts for two seconds, and refreshes the selected lists
  when the App is active; a notification received while inactive is queued
  until the App returns to the foreground.
  The integration requires `reminders` in `personal_data.sources` and never
  falls back to the deprecated one-list `reminders.fridge` source. EventKit
  notifications do not provide a guaranteed background wakeup, so this first
  client slice still does not claim periodic or reliable background sync.
- Send Photo now supports drag-to-position, pinch-to-zoom, reset, and selected-
  display preview switching with a trailing-aligned, name-sized selector for
  Fill when the connected Tesserae server advertises image framing. Older
  servers and other fit modes keep their existing behavior.
- A proposed OpenAPI 0.7 Reminders bridge now defines the additive generic
  `reminders` multi-list source alongside the original `reminders.fridge`
  source, using anonymous app-generated list IDs, strict bounded fields,
  required expiry, metadata-only status, and immediate deletion.

### Changed

- Settings now uses a compact Server, Personal Data, and About hierarchy.
  Connection diagnostics and Disconnect live in Server Details, Clear Local
  Activity lives with Activity, and Apple Reminders shows its actual sync or
  compatibility state. The Reminders page also removes repeated capability and
  source rows, consolidates snapshot status, shortens its privacy and sync
  guidance, and includes Simplified Chinese localization.
- An enabled Apple Reminders bridge can now publish an empty list set after the
  final list is deselected, keeping the source fresh and making widgets show
  their unavailable state. Stop Sync remains the only action that deletes and
  disables the source.
- Project status and TestFlight documentation now reflect the first external
  beta submission instead of describing the app as an internal beta candidate
  or pre-upload artifact.
- Send Photo now exposes every server-supported Image Fit mode directly in the
  selector instead of placing Stretch and Center under More, and defaults new
  selections to Fill when available.
- Send Photo now gives its Preview image more visual priority: Change Photo
  sits in the header, resolution and file size share one caption, Fill framing
  controls appear over the image, hide during direct manipulation, and return
  two seconds after the gesture ends. The always-present display selector is
  presented as a dedicated Previewing on row, shows a stable placeholder when
  no display is selected, and remains visible but disabled when zero or one
  display is selected.
- Dashboards now refresh immediately when their tab becomes visible, continue
  revalidating while the app stays active, and reliably replace cancelled
  in-flight preview requests instead of showing stale content until relaunch.
- The maintainer-approved OpenAPI 0.6 photo-framing draft now uses the
  server-advertised `4×` editor bound and defines focus coordinates in
  EXIF-orientation-normalized source space, with schema-aligned framing errors
  and rotate-90 plus edge-clamp fixture coverage.
- Tesserae Companion now requires iOS 18. Dashboard Push measures its content
  to choose a matching sheet height, shows the Dashboard preview above its
  bound displays at its rendered image size, scrolls only when that content is
  long, and keeps its action button fully visible outside the scrolling region.
- Dashboard preview images now expand and collapse inside their cards like
  Activity photos instead of opening a separate full-screen zoom sheet.

### Fixed

- A selected Reminders list that was later deleted can now be removed directly
  from its unavailable warning, allowing the remaining lists to sync normally.
- Reminders without a due date are now uploaded with the contract-required
  `due_date: null` field instead of omitting the field and being rejected by
  strict servers.
- Grocery Reminders sync no longer crashes when EventKit delivers reminder
  fetch results on its background queue.

## [0.4.0] - 2026-08-01

### Changed

- Tesserae Companion now presents itself as Tesserae's official native iOS
  app across onboarding, Settings, repository identity, attribution, and beta
  metadata while keeping the **Tesserae Companion** App Store name and
  **Tesserae** home-screen name.
- Settings About now shows the official product status and the installed app
  version and build instead of a stale framework placeholder.
- The original name-and-mark agreement is retained as project history, with
  the later official-app designation superseding only its former
  community-built identity requirement; the privacy, advertising, data-use,
  free-web-feature, repository, and publishing boundaries remain explicit.

## [0.3.0] - 2026-08-01

### Added

- A proposed OpenAPI 0.6.0 `image_framing` capability now carries normalized
  photo focus and zoom for server-resolved Fill composition across mixed
  display aspect ratios, with contract fixtures and TesseraeKit transport
  models. Existing servers and unframed sends remain unchanged.
- Display hardware branding now recognizes Tesserae's Xteink X3, X4, X4
  grayscale, and X4 Pro device kinds.
- Display details now distinguish the last-served Current Screen from the exact
  pending Next Screen in one swipeable preview carousel when a Tesserae 0.5.2
  server retains that revision, with a stable header that does not shift the
  preview while swiping between screens.
- Dashboard cards now render the same Phosphor icon selected in Tesserae's web
  UI through the optional OpenAPI 0.5.1 `icon` field, including legacy-name
  normalization and a safe cube fallback for missing or unknown identifiers.
- TesseraeKit live and mock transports now submit remote image URLs and
  webpages through the OpenAPI 0.5.0 asynchronous Job routes, ready for clients
  to expose only when the corresponding optional capability is advertised.
- Send now offers a Link source when supported by the connected server, with
  separate Image URL and Webpage Snapshot actions and the existing display and
  layout choices.
- Activity identifies accepted link Jobs as Image URL or Webpage sends while
  retaining the server-provided URL label.
- The Share Extension now accepts one web URL, defaults ordinary links to a
  Webpage Snapshot when supported, allows switching to Image URL, and retains
  failed submissions for the app's 24-hour retry and discard flow.
- OpenAPI 0.5.0 optional `image_url_push` and `webpage_push` capabilities with
  separate idempotent asynchronous routes, strict public-network URL policy,
  canonical History correlation, and a fixed logical webpage viewport.
- Contract fixtures and stateful fixture-server coverage for remote-image
  fetches, one-render webpage fan-out, blocked private destinations, and the
  new Job kinds.
- OpenAPI 0.4.1 and Display cards now use the device's last-served full-frame
  preview. A subtle preview-corner indicator and an explanatory detail status
  show when Tesserae has rendered a newer frame that a sleeping REST display
  has not fetched yet. Older servers remain compatible, and transports without
  a served signal continue to show server-latest.
- Display cards now open a native details view with a larger current-screen
  preview, freshness and last-seen information, power and signal telemetry,
  hardware identity, firmware, and panel characteristics.
- Dashboard cards now open a one-time target chooser, defaulting to their valid
  bindings while allowing an explicit display override without editing the
  Dashboard on the server.
- Image sends remember the last valid display selection and layout per Tesserae
  instance across the app and Share Extension.
- The Send Image Shortcut now offers all five server-advertised layouts: Fit,
  Fill, Blur, Stretch, and Center.
- Activity now shows image sends waiting in the 24-hour Share/Shortcut queue,
  including their thumbnail, destination, fit mode, latest failure, and explicit
  Retry and Discard controls.
- Settings now offers a confirmed Clear Local Activity action that empties the
  current instance's Activity list and persistently hides existing server
  History on this iPhone without deleting canonical Tesserae server History.
- OpenAPI 0.4.0 optional `history` capability with cursor-paginated canonical
  History, ETag-backed composition previews, idempotent resend to original
  targets, fit-mode metadata, and exact Job-to-History correlation.
- Server-advertised `limits.image_fit_modes` with all five Tesserae modes and
  a backward-compatible Fit/Fill fallback when the field is absent.
- Capability-gated server History in Activity, including composition
  thumbnails, pull-to-refresh, pagination, resend, and correlation-based
  replacement of short-lived local Job progress.

### Changed

- Dashboard Push now lists only displays bound to that Dashboard, opens at the
  full-height sheet detent by default, and uses clearer bound-display wording.
- Onboarding now uses Tesserae's official tessellated logo instead of a generic
  system grid symbol.
- Hardware brand marks now use per-brand optical sizing, reducing the visual
  weight mismatch between compact glyphs and wordmarks such as Seeed Studio,
  PicPak, Waveshare, and Xteink.
- The App Icon now uses the official Tesserae tessellated mark. The App Store
  product name remains **Tesserae Companion**, while the shorter installed
  home-screen name is now **Tesserae**.
- Activity now refreshes immediately when opened and every 15 seconds while it
  remains visible in the foreground, so sends from the Tesserae web UI,
  schedules, and other clients appear without a manual pull. Existing immutable
  History thumbnails stay cached instead of being revalidated on every poll,
  while completed in-app sends continue to reconcile immediately.
- Display details now open directly as a large sheet instead of pushing a
  separate navigation page. While Displays is visible and the app is in the
  foreground, lightweight device status automatically refreshes every 15
  seconds.
- Display details present the `spectra_6`, `waveshare_e6`, and `e6` transport
  identifiers as the hardware-neutral `Spectra 6 · 6-color` label.
- The Companion webpage contract now explicitly reuses the Web UI manual
  Server preview's bounded Chromium queue, timeout, concurrency, and cache
  primitive while retaining a stricter no-LAN Companion trust policy.
- Display cards now show freshness using compact, accessible status glyphs
  beside the device name, distinguish states by both shape and colour, tighten
  hardware brand and model spacing, and omit the redundant orientation label.
- Settings now places the icon-labelled Disconnect action directly below
  connection status, ahead of the longer storage explanation.
- Clear Local Activity now uses a system alert and keeps its server-retention
  explanation there instead of repeating it below the Settings action.
- Settings About now links directly to the Tesserae Companion GitHub repository
  instead of showing the redundant community-client label.
- Activity cards now follow the Displays and Dashboards layout with metadata on
  the left, a consistent preview on the right, and a compact status glyph in
  the preview's top-right corner. Previews use the target display's panel
  dimensions, so rendered History and queued image fit modes reflect the
  device's actual aspect ratio and resolution without artificial gaps.
- History cards now use a content-width, filled `Resend` action matching the
  Dashboard `Push` control.
- Activity now follows foreground sends for up to 30 seconds and reconciles
  unfinished Jobs during refresh, preventing a stale Sending card from
  lingering beside its correlated Published server History entry.
- Tightened the device-preview contract to the device-specific viewable result
  after image fit and panel geometry, while keeping History previews as source
  compositions used to identify what was sent. Displays accessibility labels
  now use the same device-specific terminology.
- Send and Share now expose Fit, Fill, and Blur as primary layouts,
  Stretch and Center as advanced choices, and simulate all five using the same
  geometry as Tesserae's server renderer.

### Removed

- QR pairing and its camera permission. Onboarding now supports Bonjour
  discovery plus manual mDNS, IP, or reverse-proxy URL and one-time-code entry.

### Fixed

- Failed Dashboard sends no longer appear twice in Activity when the server
  emits both a target-aware Companion Job and a targetless History row; the
  retained card keeps the selected display name and error details.
- Activity now maps the complete set of server push, button, touch, and
  condition History outcomes to compact semantic status glyphs, so successful
  actions no longer appear as pending clocks and unknown future statuses remain
  visibly neutral.
- Completed sends now refresh device delivery state immediately. While Displays
  remains visible, a change in pending state or `last_seen_at` revalidates that
  display's ETag-backed last-served preview, so the pending indicator appears
  after a render and the card advances after the panel wakes and fetches it.
- Display preview refreshes can no longer become permanently stuck after a
  device-list update cancels an in-flight request; active Displays polling now
  revalidates each current-screen preview with its ETag every cycle.
- Authenticated previews now bypass URLSession's independent response cache
  and rely on the app's explicit ETag state, preventing an older cached body
  from replacing a newer current-screen image after revalidation.
- Display detail sheets no longer install a competing pull-to-refresh gesture;
  their telemetry continues to follow the foreground Displays refresh cycle.
- Cancelling an in-progress pull-to-refresh no longer marks a healthy Tesserae
  connection offline or shows a misleading `Could not reach Tesserae:
  cancelled` banner.
- Activity now reconciles legacy or incomplete successful Companion Jobs with
  their canonical server History rows using a strict one-to-one match, avoiding
  duplicate cards when `history_event_ids` is unavailable.
- Button-triggered Fetched History rows now show the uniquely matching display
  name when the server row omits its `device_ids` snapshot.
- Activity pull-to-refresh now returns the list to its resting position
  immediately while History and pending Job reconciliation continue in the
  background. It also avoids overlapping refreshes and no longer retries queued
  image sends from the refresh gesture.

## [0.2.0] - 2026-07-29

### Added

- Machine-readable `/api/app/v1` OpenAPI 0.3.0 contract with JSON request,
  response, Job, quiet-hours, error fixtures, and optional binary previews.
- Contract tests that validate fixtures, endpoint coverage, unique operation
  IDs, mandatory write idempotency, and Job/result semantics.
- Swift fixture-decoding coverage and asynchronous Job polling in the mock
  client.
- Repository contribution, security, attribution, pull-request, and CI
  foundations for an eventual standalone iOS repository.
- Apache-2.0 project licence and NOTICE with explicit community-client and
  Tesserae attribution boundaries.
- Initial iOS 17+ SwiftUI application framework generated by XcodeGen.
- Four-tab native shell for Displays, Dashboards, Send, and Activity, plus
  onboarding, manual connection, settings, and demo flows.
- Local `TesseraeKit` Swift package with proposed Companion models, service,
  discovery, and credential-storage protocols.
- Fixture-backed server implementation and unit tests so the UI can develop
  without depending on unaccepted upstream endpoints.
- Live `URLSession` Companion client covering capability probing, pairing,
  session revocation, authenticated lists, Dashboard pushes, image multipart
  uploads, server errors, and asynchronous Job polling.
- Keychain-backed, device-only Companion token storage.
- Stateful local HTTP contract server and end-to-end Swift transport test.
- Embedded Share Extension target with reserved Bundle ID, App Group, and
  shared Keychain boundaries.
- App Group-backed connection snapshots with cached displays, dashboards,
  jobs, launch restoration, and explicit revoked-credential handling.
- `_tesserae._tcp.local` Bonjour browsing with resolved server addresses,
  retryable empty/error states, and manual fallback.
- Native QR scanning for canonical `tesserae://pair` and equivalent JSON
  payloads containing only a server URL and one-time code.
- Functional Share Extension with cached display selection, Fit/Fill,
  explicit quiet-hours override, server-advertised image validation, and
  direct Companion API upload.
- App Group-backed image retry handoff that reuses the original
  `Idempotency-Key` when the containing app resumes an interrupted transfer.
- App Intents and Shortcuts entities for pushing a Dashboard, sending one
  image, selecting displays, and opening the paired Tesserae web UI.
- Capability-based compatibility validation for the complete Companion API v1
  feature set, plus an upstream compatibility record for Tesserae `0.207.0`.
- Tesserae-aligned light and dark visual tokens and accessible status labels.
- Privacy manifests for the main app and Share Extension, including the
  required reasons for app-only and App Group UserDefaults access.
- A plain-language privacy policy, App Store privacy disclosure draft, and
  internal TestFlight preparation/test notes.
- Simplified Chinese localization for the primary app, pairing, permission,
  Share Extension, and Shortcuts surfaces.
- Actionable loading and empty states for Displays, Dashboards, and image
  targets, plus visible server failure details in Activity.
- Capability-gated device and Dashboard previews with authenticated PNG
  loading, ETag revalidation, asynchronous Dashboard preparation, and safe
  placeholder fallback.
- Bundled manufacturer marks for Seeed Studio, Pimoroni, TRMNL, Waveshare,
  and PicPak, sourced from each vendor's current official site or brand kit.
- Tesserae teal App Icon with a simplified iPhone and link mark.
- Local Activity photo thumbnails shared by the app, Share Extension, and
  Shortcuts, protected on disk and bounded to 30 days, 100 items, and 15 MB.
- Dashboard thumbnails open a native full-size preview with pinch and
  double-tap zoom without changing the list layout or drag-to-reorder gesture.

### Changed

- Light and dark screens now use Tesserae's ambient page treatment: the warm
  paper or slate base, a restrained teal glow near the top, and a faint
  24-point grid extending behind content and Settings, with stronger light-mode
  contrast so the texture remains visible on iPhone displays.
- Connection failures now use the persistent top status banner and Retry action
  without also presenting a duplicate blocking error alert.
- Dashboard favourites have been replaced by a per-server order that users can
  change with native long-press drag and drop; cards move continuously between
  targets with the same spring treatment used by Charm Player Home.
- Dashboard cards now match the compact split layout used by Displays, with
  metadata and actions on the left and a fixed-size preview on the right.
- Dashboard cards now use a compact `Push` action instead of the full-width
  `Send Now` button.
- Display cards now shape their panel preview placeholders from the server's
  actual width and height instead of stretching every display into the same
  landscape rectangle.
- Display cards now identify known hardware with its manufacturer mark and
  friendly model name instead of exposing the server's raw device-kind value;
  known marks adapt to light and dark appearance without a white backing, while
  generic protocols and unknown hardware retain a neutral fallback.
- Aligned the Companion contract with maintainer decisions: `/api/app/v1`,
  persisted asynchronous jobs, dedicated Companion credentials,
  `_tesserae._tcp`, dynamically advertised image limits, and JPEG, PNG,
  HEIC/HEIF, and WebP support.
- Separated Job lifecycle (`accepted`, `running`, `succeeded`, `failed`) from
  the terminal publish outcome (`published`, `quiet`).
- Established the iOS app as a separate public `tesserae-companion-ios`
  repository under Apache-2.0.
- Project status now distinguishes the runnable fixture-backed prototype from
  live Tesserae server compatibility.
- Manual connection now calls the proposed Companion API instead of switching
  to fixture data after URL validation.
- Recorded the upstream maintainer's permission to use the Tesserae name and
  mark, its privacy and product terms, and a concrete App Store handover path.
- Accepted 24 hours as the initial server-advertised Job and idempotency
  retention default.
- Relative server and Dashboard web-management paths are now resolved against
  the paired Tesserae base URL.
- Successful image sends now report server acceptance and point to Activity
  instead of describing the fixture-server implementation.
- Updated the project status with the first physical iPhone-to-display Share
  Extension validation against Tesserae `0.207.0`.
- The Share Extension now uses the same paper background, cards, teal accent,
  image preview, and target-selection treatment as the main app.
- The Displays header now keeps transport details in Settings instead of
  repeating the Companion API connection mode.
- Displays now uses compact two-column cards with device health and telemetry
  on the left and an aspect-correct panel silhouette on the right; the
  redundant server-status card has been removed.
- Send now previews the first selected display at its real panel aspect ratio
  and updates immediately between Fit letterboxing and Fill cropping, matching
  Tesserae's web Send preview. Multi-display sends remain rendered separately
  by the server for each target.
- Activity photo cards now show the actual sent image on the left and expand
  it inline when tapped. The fixed thumbnail remains in place while one
  pre-decoded image expands below it, avoiding the previous multi-stage morph.
- The Send panel preview now opens the system photo picker when tapped, without
  a separate Choose Photo button.

### Fixed

- Settings now refreshes the displayed Tesserae server version after launch
  restoration and manual refresh instead of retaining the version captured
  when the Companion was first paired.
- Kept the Send button's label in the layout while showing its progress
  indicator, preventing the button from changing thickness during upload.
- Dashboard previews now request and adopt the first bound display's panel
  shape, so portrait artwork fills the thumbnail instead of showing side bars.
- Send reserves a stable preview slot and retains a preview target while display
  selections change, preventing the Displays list from jumping vertically.
- Corrected the Apple Developer Team identifier used by automatic signing so
  the app and Share Extension can create provisioning profiles and deploy to
  physical devices.
- Corrected the XcodeGen resource phase so asset catalogs, privacy manifests,
  and localized resources are embedded in the app and Share Extension.
- Kept Bonjour delegate isolation compatible with the Xcode 16.4 toolchain
  used by GitHub Actions.
- Normalized non-upright EXIF image orientation into the uploaded pixel matrix
  so Photos and Share Sheet images do not rotate on the display.
- Added a real selected-image preview to the main Send screen.
- Merged Share Extension Job records when the main app becomes active so shared
  photos appear in Activity and continue polling to a terminal result.
- Reduced Share Extension memory pressure by using ImageIO to rotate and
  downsample shared photos directly to the largest registered panel edge
  instead of decoding and re-encoding the full-resolution source with Core
  Image.
- Constrained the main app and Share Extension image previews to the selected
  panel canvas and applied the same centered Fit letterboxing and Fill cropping
  geometry as Tesserae's server renderer, preventing preview images from
  overflowing their screen frames.

### Security

- Companion bearer tokens are stored in Keychain with
  `AfterFirstUnlockThisDeviceOnly` accessibility and are never placed in the
  App Group.
- Local HTTP is limited to iOS local-network transport policy; public HTTPS
  continues to use platform certificate validation.
- Temporary network failures retain cached connection metadata and Keychain
  credentials; only an authenticated `401` or missing credential requires
  pairing again.
- Bonjour discovery never authenticates a client; all discovered instances
  still require purpose-specific pairing.
- Shared original images are protected on disk, removed immediately after
  server acceptance, and purged after 24 hours when an interrupted upload
  cannot be completed. Activity retains only a protected 480-pixel JPEG
  thumbnail, automatically bounded to 30 days, 100 items, and 15 MB.

## [0.1.0] - 2026-07-26

### Added

- Initial Tesserae Companion product and technical design.
- Combined V1 and V1.5 scope for the planned 1.0.0 release.
- Native Swift 6 and SwiftUI architecture.
- Tesserae-aligned visual tokens and community-client App Store position.
- Household onboarding, Bonjour discovery, QR/manual fallback, display
  overview, dashboard push, and in-app photo-send requirements.
- Share Extension, retry queue, App Intents, Shortcuts entities, History,
  resend, defaults, and multiple-instance requirements.
- Proposed scoped `/api/app/v1` server contract.
- Proposed one-time pairing and revocable app-token model.
- Proposed `_tesserae._tcp.local` service alongside Tesserae's existing
  generic HTTP advertisement.
- Security, privacy, accessibility, localization, testing, release, and
  maintenance requirements.
- Decision log, maintainer questions, and release definition of done.

### Security

- Explicitly rejected firmware device tokens, the global webhook token,
  Flask session automation, internal admin JSON, and privileged MCP as
  Tesserae Companion's long-term API boundary.
- Required Keychain storage, scoped credentials, revocation, redacted
  diagnostics, direct-to-instance photo transfer, and idempotent writes.

[Unreleased]: https://github.com/charmmmz/tesserae-companion-ios/compare/v0.9.0...HEAD
[0.9.0]: https://github.com/charmmmz/tesserae-companion-ios/compare/v0.8.2...v0.9.0
[0.8.2]: https://github.com/charmmmz/tesserae-companion-ios/compare/v0.8.0...v0.8.2
[0.8.0]: https://github.com/charmmmz/tesserae-companion-ios/compare/v0.7.0...v0.8.0
[0.7.0]: https://github.com/charmmmz/tesserae-companion-ios/compare/v0.6.3...v0.7.0
[0.6.3]: https://github.com/charmmmz/tesserae-companion-ios/compare/v0.6.2...v0.6.3
[0.6.2]: https://github.com/charmmmz/tesserae-companion-ios/compare/v0.6.1...v0.6.2
[0.6.1]: https://github.com/charmmmz/tesserae-companion-ios/compare/v0.6.0...v0.6.1
[0.6.0]: https://github.com/charmmmz/tesserae-companion-ios/compare/v0.5.2...v0.6.0
[0.5.2]: https://github.com/charmmmz/tesserae-companion-ios/compare/v0.5.1...v0.5.2
[0.5.1]: https://github.com/charmmmz/tesserae-companion-ios/compare/v0.5.0...v0.5.1
[0.5.0]: https://github.com/charmmmz/tesserae-companion-ios/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/charmmmz/tesserae-companion-ios/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/charmmmz/tesserae-companion-ios/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/charmmmz/tesserae-companion-ios/releases/tag/v0.2.0
[0.1.0]: https://github.com/charmmmz/tesserae-companion-ios/commit/6519c5c
