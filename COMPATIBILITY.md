# Tesserae compatibility

Tesserae Companion negotiates compatibility from the unauthenticated
`GET /api/app/v1` capability document. It requires:

- product `tesserae`;
- Companion API name `companion` and version `1`;
- Companion pairing enabled;
- `devices`, `dashboards`, `dashboard_push`, `image_push`, and `jobs`.

This is deliberately not a hard server-version check. A downstream build or
backport can be compatible when it advertises the same stable API, while a
build carrying a newer product version is not assumed compatible if its
feature set is incomplete.

## Device names and Bluetooth discovery

Companion includes labels for the 85 hardware entries and 18 device types in
Tesserae 0.584.0. A label describes the hardware. Bluetooth setup, manual
photo transfer and on-device rendering each depend on the firmware and the
capabilities it reports.

Nearby Displays uses the current Bluetooth assignments for reTerminal Sticky
(8), EE05 2.13″ (9), PaperMono (12), PaperDIY (13), Good Display ESP32-133C02
(18) and Inkplate 13SPECTRA (19). EE03 shares code 11 with legacy PicPak
firmware. Without a saved hint the app shows a generic display until it reads
the model. PicPak controls require code 20 and a matching model. The EE02
7.09″ and EE05 4.26″ labels cover Wi-Fi displays without a Bluetooth setup
code in firmware 1.77.0.

## LCD and native panel previews

The hardware labels cover Guition JC8012P4A1 V1 and ESP32-S3-4848S040,
Seeed Studio reTerminal D1001, Waveshare ESP32-S3-Touch-LCD-4 and
ESP32-S3-RLCD-4.2, Elecrow CrowPanel Advance 7.0, Samsung The Frame and
NETGEAR Meural. The hardware identifier determines the label. The device
list supplies the dimensions and colour information for each target.

Self-hosted servers that advertise `previews` can supply an optional
`native_preview` on any device, including e-paper. This requires a server
extension. The standard device-preview route in Tesserae 0.519.0 and
0.574.0 only serves rendered frames. Without the extension, Companion
continues to use that route and shows a placeholder when no image exists.
Cloud keeps its own saved previews. Bluetooth support is negotiated separately.

## Wi-Fi content in Bluetooth Maintenance

For reTerminal E1003 and Sticky, Settings → Nearby Setup & Maintenance offers
Photo Frame and Native Screen on self-hosted servers advertising
`device_display_mode`. Companion checks the authenticated Wi-Fi MAC against
the active server and requires a matching device in its inventory. Older
servers with device lookup offer a browser link for administrator sign-in.
Changing Wi-Fi content leaves Bluetooth photo transfer settings untouched.
E1003 firmware before 1.69.0 can return to Photo Frame but cannot enable
Native Screen. The display reads its selection at the next Wi-Fi check-in.

## PicPak Chroma 16 over Bluetooth

The experimental BLE build based on PicPak v0.9.22 requires a verified
`060101` panel. In Bluetooth Maintenance, select **Manual (Bluetooth)** and
choose **Chroma 16 (~30 s)** under **Display Mode**. This saves the device's
display mode, which also affects built-in screens. In **Color calibration**,
start with **Profile A**. Compare B and C using the same crop. Companion
remembers the profile locally for each authenticated display. Send, Nearby
Devices and the Share extension use that choice for Bluetooth photos.
Server calibration stays independent. Close Maintenance and press the
frame button once to send a photo.

Authenticated diagnostics advertise `ppc1_bytes: 60012` on eligible panels.
Photo v1 still requires its original 400 × 300 four-colour descriptor. Only
an authenticated `photo_info` with `screen_mode: bluetooth`, `refresh_speed: chroma`
and `ppc1_bytes: 60012` enables `photo_begin` with `format: picpak-ppc1`.
The byte count and SHA-256 cover all 60,012 bytes, including the 12-byte
PPC1 header. Profiles A and C use mapping A and profile B uses mapping B.
Chunking and cumulative acknowledgements stay on Photo v1. The app waits
for verified receipt. Physical refresh takes about another 30 seconds.

Original v0.9.22 only accepts the 30,000-byte four-colour Bluetooth frame.
A version number or a Chroma waveform alone cannot enable PPC1. The new
transport still needs a physical PicPak acceptance test.

## Experimental local Bluetooth Photo v2

Local photo sending negotiates with firmware independently of the server
Companion API. Native Photo v2 requires its own service UUID, authenticated
`photo: 2` / `family: "tesserae"` identity, and a validated descriptor for
geometry, packing, byte count and lifecycle. A hardware name or Bluetooth
chip alone does not enable photo sending. Existing PicPak Photo v1 retains
its separate protocol and format.

For E1001, E1003, E1004 and Sticky, `deflate_raw:true` allows a smaller raw
DEFLATE stream while the checksum still covers the original packed frame.
An independent `wwr_window:16` offer enables grouped acknowledgements only
when Write Without Response is available. Both options come from the
authenticated reply. Missing options keep the original framing or window.
Only the E1003 has been tested on hardware with these options. E1001, E1004
and Sticky still need physical validation. OpenDisplay is a later adapter. See the [implementation and test handoff](docs/plans/2026-10-21-ble-photo-v2-implementation.md).

## First known upstream implementation

As reviewed on 2026-07-28:

- upstream commit: `3e4d481` (`feat: companion API phase 2`);
- reported Tesserae version: `0.207.0`;
- API contract: byte-for-byte identical to this repository's OpenAPI 0.2.0
  and JSON fixtures;
- upstream Companion test suite: 38 tests passed.

That commit was on upstream `main` but was not yet represented by a Tesserae
release tag at review time. The practical minimum is therefore “a Tesserae
build containing the complete Companion API v1 surface,” with `0.207.0` the
first known upstream product version, rather than a published minimum release.

Relative `web_url` values such as `/` and `/pages/pantry` are resolved against
the paired server URL before the app stores or opens them.

## Optional preview extension

The app enables server-rendered card previews only when the capability probe
advertises `previews`. Upstream commit `76521718` added the two authenticated
read-only endpoints, ETag revalidation, Dashboard `202` preparation, and the
conditional feature advertisement. The deployed Tesserae `0.208.0` capability
probe has been verified to advertise this extension.

Preview support is not part of `CompanionCompatibility.requiredFeatures`.
Servers implementing only the five base features remain compatible and receive
aspect-correct placeholders instead of broken image requests.

## Optional contract 0.4 extensions

OpenAPI 0.4.0 adds two independently negotiated extensions:

- `limits.image_fit_modes` advertises the exact image layout vocabulary. When
  absent, the client assumes `fit` and `fill`; current accepted servers may
  advertise `fit`, `fill`, `blur`, `stretch`, and `center`.
- the `history` feature gates canonical History listing, composition previews,
  and idempotent resend to the original target snapshot.

The device-preview path is unchanged, but its 0.4 semantic is tightened to the
device-specific viewable result after image fit and panel geometry rather than
the source composition. Older edge servers may continue to return the
composition until they adopt the updated semantic.

OpenAPI 0.4.1 further defines that preview as the last full frame served to a
REST polling device and adds optional `has_pending_render` metadata. Clients
that connect to an older server decode the missing field as unknown and keep
the existing preview behavior.

These additions are not part of `CompanionCompatibility.requiredFeatures`.
The app must continue to pair with a base 0.2-compatible server, hide History,
and limit image sending to Fit/Fill when the extension fields are absent.

## Optional contract 0.5 extensions

OpenAPI 0.5.0 adds two independently negotiated link-send extensions:

- `image_url_push` gates `POST /api/app/v1/image-urls`;
- `webpage_push` gates `POST /api/app/v1/webpages`.

Neither is part of `CompanionCompatibility.requiredFeatures`. A client must
hide each action independently when its capability is absent. The routes use
separate Job kinds and share the existing fit-mode vocabulary.

The webpage route performs one bounded top-level server render at a default
logical width of 1280, then uses the normal push fan-out for mixed display
dimensions. It shares the Web UI manual Server preview's render queue, timeout,
concurrency, and short cache, but the callers keep different side effects:
manual preview returns a PNG without History, while Companion publishes and
records canonical History.

Companion URL routes always use the strict public-network trust policy and
cannot opt into the Web UI operator path's local-network allowance. Private,
loopback, link-local, reserved, unspecified, embedded-credential, and
equivalent redirect destinations are refused.

## Accepted contract 0.6 image framing

OpenAPI 0.6.0 defines one independently negotiated extension for manual photo
composition:

- `image_framing` gates normalized `focus_x`, `focus_y`, and `zoom` metadata on
  `POST /api/app/v1/images`;
- `limits.image_framing_max_zoom` supplies the editor's upper bound and is
  required whenever the feature is advertised; the accepted initial value is
  `4`;
- framing is Fill-only and its absence retains the existing centered Fill
  behavior;
- Tesserae resolves the same intent independently for every target aspect
  ratio and returns the original intent with canonical History for reproduction
  or re-targeting; resolved rectangles remain server-internal.

This feature is not part of `CompanionCompatibility.requiredFeatures`. Current
servers remain compatible, and current app sends continue to omit framing.
Upstream PR [#175](https://github.com/dmellok/tesserae/pull/175) merged the
renderer-level normalized `SourceCrop` primitive, but not the Companion API
capability, request validation, adapter, History persistence, or resend path.
The contract fixture is therefore forward-looking and must not be treated as
evidence that an existing Tesserae release supports interactive framing.

Coordinates use the EXIF-orientation-normalized source image as displayed.
Tesserae 0.225.0 normalizes orientation before applying `SourceCrop`, and the
Companion normalizes non-upright upload pixels as well. The shared rotated-EXIF
fixture guards against resolving the crop against the stored landscape buffer
of a visually portrait image.

## Proposed contract 0.7 Reminders snapshot bridge

OpenAPI 0.7.0 adds a `personal_data:write` Companion scope and the
`/api/app/v1/personal-data` family. The legacy `personal_data_reminders`
capability and strict `reminders.fridge` source remain server-side support for
the already published fridge widget; the current Companion does not use them.

The additive `personal_data.sources` capability block exposes the strict
personal-data source IDs accepted by the server. Companion uses the generic
`reminders` source when listed and may publish up to 20 explicitly selected
lists and 200 incomplete items in aggregate. List IDs are opaque publication
UUIDs generated and persisted per server instance; EventKit calendar IDs are
never uploaded. Companion hides the integration unless `reminders` is listed,
and it never falls back to `reminders.fridge` or migrates an old snapshot.
Duplicate publication IDs and more than 200 aggregate items are rejected rather
than truncated. An enabled bridge may publish `lists: []` to atomically remove
its last selected list while keeping the source fresh; only Stop Sync uses
`DELETE` to disable the source.

The contract was accepted and merged in upstream PR
[#182](https://github.com/dmellok/tesserae/pull/182). The server adapter is a
separate follow-up in Draft PR
[#183](https://github.com/dmellok/tesserae/pull/183); the native permission and
sync surface and community widget remain independently versioned deliverables.

Snapshot ingestion does not create a Job, render a dashboard, publish to a
display, or write History before returning. A separate fire-and-forget event
adapter may subsequently feed semantic changes into the existing opt-in page
refresh path; its outcome never changes the PUT response.

## Proposed contract 0.10 Apple Health summary

Apple Health is independently gated. Companion requires both
`personal_data_health` in the top-level feature set and `health.summary` in
`personal_data.sources`; Reminders support never implies Health support. The
source reuses the existing `personal_data:write` scope, generic PUT/DELETE/status
routes, version-one envelope, ordering rules, 24-hour stale threshold, and
48-hour maximum TTL.

The snapshot is one atomic source with explicit nullable Activity, Sleep, and
Workouts sections covering the active instance's latest seven calendar dates.
Older clients ignore the new feature and source ID. A Health-capable client must
not expose enablement against a server that omits either capability signal, and
must not split the sections into independently expiring server records.

The seven-day content window is not a retention promise. The server retains
only the latest snapshot and deletes it at expiry or immediately after DELETE.
Semantic changes may emit source-wide `personal_data.health.summary` into the
existing opt-in page-refresh path after PUT returns; an envelope-only renewal
does not. Section selectors remain a future additive extension.

## Accepted contract 0.11 Gallery management

Gallery remains optional and is enabled only when `GET /api/app/v1` advertises
`gallery`. It is not part of `CompanionCompatibility.requiredFeatures`, so
older servers remain compatible and the app must hide the native Gallery
surface when the capability is absent.

Gallery-capable pairings receive `gallery:read` and `gallery:write`. The first
write slice is intentionally non-destructive: it creates internal folders and
uploads one image per idempotent multipart request. Delete, rename, move, and
external-path administration are not implied by `gallery:write`. External
folders remain browseable and carry `writable: false` without exposing their
host path.

Choosing Send for a Gallery image reuses the existing media push contract: the
client reads the authenticated Gallery content resource and submits those bytes
through `POST /api/app/v1/images`. It does not require Offline Album support and
does not add another delivery endpoint.

The server advertises Gallery-specific upload bytes, accepted media types, and
an advisory client batch size. Uploads are normalized server-side: location
metadata is removed, orientation is baked into pixels, and the ICC profile is
preserved. A client queues separate requests and does not infer a batch API.
Contract 0.12 distinguishes those accepted upload types from stored image
types: HEIC and HEIF uploads return JPEG resources, while an existing GIF or
BMP can be browsed even though Companion cannot upload a new one.

Folder creation also returns the authoritative normalized storage name. The
app must replace its pending input with the returned `GalleryFolder.name`
rather than assuming the spelling, case, spaces, or punctuation survive.

Optional `Device.capability_support` entries are computed from current device
reports rather than model names. Under the Gallery contract, `frame_cache`
distinguishes supported, unsupported, and unknown targets for a future Offline
Album surface; ordinary Gallery browsing and online Send do not require that
device capability. An unknown `stale_heartbeat` state retains the last report's
`observed_at`; the server owns the poll-cadence-aware freshness threshold.

The contract was accepted in
[Discussion #225](https://github.com/dmellok/tesserae/discussions/225), and the
first server adapter is available on Tesserae edge from v0.300.0. The native app
surface remains a separate capability-gated follow-up.

## Accepted contract 0.13 Offline Album authoring

Offline Album is independently enabled by `offline_albums`; `gallery` alone
never exposes the authoring action. The feature and its optional
`offline_albums:write` scope are not part of the compatibility floor, so older
servers and clients continue to browse Gallery and use online Send unchanged.
The app reads the current session grant and hides or explains writes without
invalidating a valid pairing.

The contract uses one nested Album resource per opaque Gallery folder. A
non-mutating preflight returns one server-computed target result per requested
display. `supported`, `unsupported`, and `unknown` come from runtime reports;
unknown remains selectable with its warning, while unsupported is refused.
Optional `frame_cache.detail.capacity_bytes` and `max_frames` values are usable
only when present. Missing capacity is unknown rather than zero and must not be
filled from a model or storage-card allow-list.

Preflight distinguishes fully offline frame count from partial capacity and
marks frame counts and projected bytes as `exact` or `estimated`; byte accuracy
requires a warmed artifact or sufficient renderer metadata. A returned plan is
still authoritative when the server applies an unadvertised firmware default.
PUT claims at most one enabled producer per display and never silently replaces
another Album. GET and successful PUT return an ETag, and updates require
`If-Match`; an omitted validator is creation-only. A 409 contains each contested
display's opaque Album ID and human-readable Album name; only an explicit
`replace_conflicts: true` request performs takeover, and it preserves every
displaced Album and its uncontested bindings. A target that becomes unsupported
causes one typed, atomic refusal rather than a partial write.

Responses normalize photo order instead of echoing requests: cross-folder IDs
are invalid and deleted IDs disappear. Older firmware observations may omit
cached count, total count, and manifest version, while `desired_version` is
emitted only for fully warmed frames. DELETE removes only the Album producer and
bindings, not the Gallery folder or source photos; it returns 204 when the folder
exists without an Album and 404 only when the folder itself is missing.

Tesserae edge v0.305.0 contains the prerequisite single-producer enforcement,
optional frame-cache detail advertisement, and corrected Web round-tripping for
order, disabled state, and non-round intervals. It deliberately does not yet
implement the Companion preflight or nested routes; clients must continue to
gate this surface on `offline_albums` rather than product version. Contract
fixtures, Swift models, and transport methods can land before that adapter and
native Library UI without claiming an end-to-end feature.

## Physical validation

On 2026-07-28, a physical iPhone paired with a Tesserae `0.207.0` deployment
and sent a Photos Share Sheet image through `/api/app/v1/images` to a Seeed
reTerminal E1004. The display refreshed successfully. That test exposed an EXIF
orientation mismatch in the original client; the current unreleased client
normalizes non-upright image pixels before upload.

Upstream PR
[#148](https://github.com/dmellok/tesserae/pull/148), merged as `4a9ae2b`,
also fixed the server renderer invariant: arbitrary uploads are fitted into
composition dimensions before the renderer reconciles the result with a
firmware-native row stride. This keeps landscape photos upright on
portrait-native ESP32 panels while leaving panel-sized dashboard compositions
unchanged.

After the server was updated to Tesserae `0.208.0`, the same paired iPhone
loaded the E1004's authenticated device preview and displayed the retained
full composition at the correct 1200 × 1600 portrait aspect ratio. Dashboard
preview preparation still needs a physical-device observation; its transport
and retry states are covered by client and contract tests.

## Dashboard settings

Native Dashboard settings require the optional `dashboard_settings` capability.
Read-only pairings can inspect them; writing requires an operator grant of
`dashboards:write`. Servers without this capability keep existing preview/push
and the Open in Tesserae shortcut.

Component editing additionally requires `dashboard_component_settings`.
Settings-only servers decode with empty component groups and PATCH bodies omit
the extension keys. Newer servers expose one group per Grid cell, Canvas
widget/data element, Code widget source, or binding. Text, number, boolean,
select and ordered multiselect share a parent draft across subpages. Dynamic
choices support search, paging, retry and unavailable selections. Unsupported
or conditional controls remain read-only and retain their stored values;
location, slider, native color and full conditional visibility are a later batch.

### Validation — 2026-10-23

Kit checks cover real server-generated fixtures, one-instance partial PATCH,
secret omission, displayed defaults without writes, scoped choices, pagination,
old-server compatibility, clear/reset, ordered selections, atomic rejection and
schema conflicts. Dashboard paths/schemas and five fixtures match the server,
preserving unrelated client contract additions. Swift-to-Python and real
Swift-to-NAS unbound-copy HTTP round trips also passed.

The server passed 558 related tests, Ruff/format/mypy and live permission,
validation, conflict, redaction, persistence and preview checks. Its temporary
container-layer patch was backed up with rollback verification; it survives
restart but is lost on image update or container recreation. Shared inputs
were validated only on copies. Test copies and temporary credentials were
removed; original dashboards, bindings and existing pairing scopes stayed
unchanged. Preview rendering does not establish physical display refresh.

Debug 0.8.1 (15) was signed, installed and launched on iPhone 17 Pro (iOS 27.2),
retaining its pairing with the patched server (base 0.466.1). Manual acceptance
passed for rename, reminder-list selection and media-player priority changes,
Save and reopen. Independent GET and disk readback matched the intended changes
and other components remained unchanged. No frame was pushed to a display.

The opt-in `testLiveServerSettingsSaveAndReload` uses
`TESSERAE_LIVE_DASHBOARD_ID`; `testLiveComponentChoicesAndPrioritySaveAndReload`
uses a non-secret `TESSERAE_COMPONENT_QA_JSON` manifest. Both require separately
prepared unbound QA pages and the phone's existing pairing; ordinary runs skip
them. Physical attempts exited during XCTest bootstrap with code 74 before any
test body ran. Manual acceptance is separate from automated device acceptance.

### Compact settings UI follow-up

Display, update and appearance preferences have separate pages. Field help,
defaults, limits and reset/clear actions appear on demand; web-only fields stay
collapsed. Choices show saved selections once, preserve order and keep Done at
the bottom, including while searching. Explicit top-level Save remains.

Five iPhone and three iPad simulator checks passed: settings save/push,
unsaved-exit protection, preferences/details navigation, component choice and
priority save/reopen, and Chinese accessibility-size dark layout. Exported
screenshots were inspected and signed Debug device compilation passed. The
phone is currently unavailable, so this layout follow-up has not been installed
or physically accepted; the earlier manual checks apply to the previous UI.
