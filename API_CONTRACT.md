# Tesserae Companion API Contract

| Field | Value |
| --- | --- |
| Status | Implemented base contract plus reviewed and proposed gated extensions |
| Contract version | 0.17.0 |
| Namespace | `/api/app/v1` |
| Authentication | Revocable per-client Companion bearer token |
| Machine-readable source | [`Contracts/app-v1.openapi.yaml`](Contracts/app-v1.openapi.yaml) |
| Example payloads | [`Contracts/Fixtures`](Contracts/Fixtures) |

This is the server surface used by the native Tesserae companion. It
complements the web UI rather than replacing it. The five base features form
the compatibility floor; `previews`, `history`, `image_url_push`,
`webpage_push`, and `image_framing` are additive capabilities. The legacy
`personal_data_reminders` feature remains for the published fridge widget;
new personal-data schemas are advertised directly through
`personal_data.sources`. Apple Health additionally requires the separate
`personal_data_health` feature so its consent boundary is never inferred from
Reminders support. `lineups`, `lineup_control`, and `lineup_authoring`
independently gate Lineups read, playback, and native definition editing.
`session_read` advertises the live per-client permission reader used by
authoring guidance. `gallery` independently gates native Gallery folder
browsing, internal-folder creation, and one-image-at-a-time uploads; it does
not imply destructive Gallery management or Offline Album authoring.
`offline_albums` separately gates the accepted nested Album resource, and the
operator-granted `offline_albums:write` scope controls preflight and writes.

The proposal reflects the maintainer reviews in
[Discussion #147](https://github.com/dmellok/tesserae/discussions/147),
[Discussion #159](https://github.com/dmellok/tesserae/discussions/159),
[Discussion #160](https://github.com/dmellok/tesserae/discussions/160),
[Discussion #176](https://github.com/dmellok/tesserae/discussions/176),
[Discussion #203](https://github.com/dmellok/tesserae/discussions/203), and
[Discussion #225](https://github.com/dmellok/tesserae/discussions/225), and
[Discussion #230](https://github.com/dmellok/tesserae/discussions/230).
Full Dashboard layout/code editing, plugin administration, firmware controls,
History deletion/administration, and general server administration remain
outside this contract.

## Contract rules

- JSON uses `snake_case`; timestamps are RFC 3339 UTC strings.
- Identifiers are opaque stable strings.
- Unknown response fields are additive and safe for clients to ignore.
- The unauthenticated capability probe exposes no display names, dashboard
  names, secrets, or other household content.
- Authenticated calls use only `Authorization: Bearer <companion_token>`.
- Render and publish writes require `Idempotency-Key`, persist asynchronous
  Jobs, and return `202 Accepted`.
- Personal-data PUT is a synchronous, naturally idempotent latest-snapshot
  replacement. It creates no Job and completes storage before any optional,
  fire-and-forget data-change refresh enters the existing page machinery.
- Gallery folder creation and image upload are synchronous resource writes.
  Each upload carries exactly one image and its own `Idempotency-Key`; it
  creates neither a Job nor History.
- Offline Album preflight is a synchronous, non-mutating plan. Album PUT and
  DELETE are idempotent resource writes; none of them creates a Job, deletes a
  Gallery photo, or sends rendered frames directly from Companion.
- Lineup `next`, `previous`, and `play` actions are asynchronous Jobs and never
  save definitions. `enable` and `disable` use the same action endpoint but
  synchronously return the updated Lineup without touching a display.
- Lineup authoring is an ordinary synchronous resource write. Create returns
  `201` with an ETag; edit is partial, requires that ETag through `If-Match`,
  and returns `412 precondition_failed` instead of overwriting another editor.
- Tesserae remains authoritative for target validation, rendering, quiet
  hours, publishing, and resource limits.

## Endpoints

| Method | Path | Purpose |
| --- | --- | --- |
| `GET` | `/api/app/v1` | Unauthenticated capability and limit probe |
| `POST` | `/api/app/v1/pair` | Redeem a single-use Companion pairing code |
| `GET` | `/api/app/v1/session` | Read the presented client's current optional permissions |
| `DELETE` | `/api/app/v1/session` | Revoke the presented client token |
| `GET` | `/api/app/v1/devices` | List stable display targets and lightweight status |
| `GET` | `/api/app/v1/devices/{device_id}/preview` | Read the last-served device-specific logical preview |
| `GET` | `/api/app/v1/devices/{device_id}/native-preview` | Preview the first page of an advertised native panel |
| `GET` | `/api/app/v1/dashboards` | List saved dashboards without forcing renders |
| `GET` | `/api/app/v1/dashboards/{dashboard_id}/settings` | Read basic settings, declared inputs, and capability-gated component fields |
| `PATCH` | `/api/app/v1/dashboards/{dashboard_id}/settings` | Atomically save changed settings using the fetched revision |
| `GET` | `/api/app/v1/dashboards/{dashboard_id}/settings/fields/{field_id}/choices` | Search the current choices of one referenced field |
| `GET` | `/api/app/v1/dashboards/{dashboard_id}/preview` | Read or prepare an on-demand cached preview |
| `POST` | `/api/app/v1/dashboards/{dashboard_id}/push` | Push to bindings or explicit targets |
| `POST` | `/api/app/v1/images` | Upload one still image to explicit targets |
| `GET` | `/api/app/v1/gallery/folders` | List Gallery folders without exposing host paths |
| `POST` | `/api/app/v1/gallery/folders` | Create one writable internal Gallery folder |
| `GET` | `/api/app/v1/gallery/folders/{folder_id}` | Read one folder and its canonical image order |
| `GET` | `/api/app/v1/gallery/folders/{folder_id}/offline-album` | Read desired Album configuration and observed target state |
| `PUT` | `/api/app/v1/gallery/folders/{folder_id}/offline-album` | Idempotently create or replace one folder's Album |
| `DELETE` | `/api/app/v1/gallery/folders/{folder_id}/offline-album` | Remove the Album producer without deleting Gallery photos |
| `POST` | `/api/app/v1/gallery/folders/{folder_id}/offline-album/preflight` | Compute target support, conflicts, frame counts, and storage without saving |
| `POST` | `/api/app/v1/gallery/folders/{folder_id}/images` | Idempotently upload one normalized still image |
| `GET` | `/api/app/v1/gallery/images/{image_id}/thumbnail` | Read an authenticated conditional thumbnail |
| `GET` | `/api/app/v1/gallery/images/{image_id}/content` | Read authenticated normalized image content |
| `POST` | `/api/app/v1/image-urls` | Fetch and send one public image URL |
| `POST` | `/api/app/v1/webpages` | Render and send one public webpage |
| `GET` | `/api/app/v1/lineups` | Read complete Lineup definitions and runtime summaries |
| `POST` | `/api/app/v1/lineups` | Create a native-editable Lineup from a supported intent |
| `GET` | `/api/app/v1/lineups/{lineup_id}` | Read one complete Lineup |
| `PATCH` | `/api/app/v1/lineups/{lineup_id}` | Partially edit a native-editable Lineup with `If-Match` |
| `POST` | `/api/app/v1/lineups/{lineup_id}/actions` | Enable/disable synchronously or run a display action as a Job |
| `GET` | `/api/app/v1/personal-data/status` | Read source freshness metadata without personal values |
| `PUT` | `/api/app/v1/personal-data/{source_id}` | Replace the latest strict snapshot for one source |
| `DELETE` | `/api/app/v1/personal-data/{source_id}` | Immediately remove a disabled source snapshot |
| `GET` | `/api/app/v1/jobs/{job_id}` | Poll job lifecycle and terminal outcome |
| `GET` | `/api/app/v1/history` | List canonical push History with cursor pagination |
| `GET` | `/api/app/v1/history/{history_id}/preview` | Read the retained composition thumbnail |
| `POST` | `/api/app/v1/history/{history_id}/resend` | Republish to the original target snapshot |

The full request, response, header, security, and error schemas are in the
OpenAPI document.

## Discovery and pairing

The server advertises both:

- dedicated `_tesserae._tcp.local` for Companion discovery;
- existing `_http._tcp.local` for backward compatibility.

Manual URL and QR pairing remain mandatory fallbacks. A QR payload contains
only the base URL and a short-lived, single-use Companion code; it never
contains the long-lived token.

The client uses this canonical QR interchange form:

```text
tesserae://pair?base_url=<percent-encoded-http-or-https-url>&code=<one-time-code>
```

It also accepts the equivalent JSON object with `base_url` and `code` keys so
server-side renderers can migrate without exposing a credential. Both forms
are validated before the normal capability probe and pairing request run.

Companion pairing is a separate credential purpose from firmware pairing.
The server keeps a dedicated Companion registry with client name, explicit
scopes, last use, and independent revocation. Release 1 may issue one fixed
Companion role while still persisting its scopes:

```text
devices:read
dashboards:read
push:write
media:write
gallery:read
gallery:write
personal_data:write
lineups:read
lineups:control
```

New pairings receive `lineups:read` and `lineups:control` when the server
supports the resource. Tokens created before those scopes existed are not
migrated by this client; the user re-pairs to receive a current token.
`lineups:write` remains a separate, optional server-side authoring permission
and is not granted by pairing. The operator enables it for one paired client
in Tesserae Settings; capability-gated `GET /session` returns the current
scopes and `settings_url` so that client can refresh the grant and open the
correct settings surface without receiving or replacing its credential. An
older server that advertises authoring without `session_read` can still enforce
the permission on `POST`/`PATCH`; the client falls back to its save-time `403`
remedy.

`offline_albums:write` follows the same optional, operator-granted pattern and
is intentionally absent from default pairing scopes. Existing Gallery and
device read scopes cover inspection; preflight, create/replace, and removal
require the current session grant. A missing grant is `403 forbidden`, not an
invalid pairing.

A missing, invalid, or revoked credential returns `401 unauthorized`. A valid
credential that lacks a route's required scope returns `403 forbidden`; the
client must keep the pairing and present a permission remedy rather than
treating the server as offline. For the default Lineups read/control scopes,
an older pairing can be replaced by pairing again. Future optional permissions
such as `lineups:write` are granted per client in Tesserae Settings instead.

## Capabilities and resource limits

`GET /api/app/v1` advertises actual server limits rather than making the app
hard-code them. The initial fixtures use the maintainer's suggested starting
point:

- 25 MiB encoded upload limit;
- 8192-pixel maximum decoded image edge;
- JPEG, PNG, HEIC/HEIF, and WebP still images;
- 24-hour job and idempotency-record retention.

Contract 0.4.0 also allows `limits.image_fit_modes`. The current accepted
server vocabulary is `fit`, `fill`, `blur`, `stretch`, and `center`. A client
connected to a server that omits this field must assume only `fit` and `fill`,
which preserves compatibility with the implemented 0.2.0 base contract.

The maintainer accepted 24 hours as the initial server default for both
records. Retention remains server-advertised rather than hard-coded so it can
be tuned without an app release; clients must use the advertised values.

Contract 0.5.0 adds two independently advertised capabilities:

- `image_url_push` enables `POST /image-urls`;
- `webpage_push` enables `POST /webpages`.

Clients expose neither action unless its exact capability is present. Both
routes use the existing image-fit vocabulary and do not change the five-feature
compatibility floor.

Contract 0.5.1 adds an optional nullable `icon` property to each Dashboard.
It carries the same bare Phosphor identifier stored by Tesserae's web UI.
Clients may normalize legacy aliases and must fall back safely when the field
is absent, null, or unknown; this additive display metadata needs no separate
capability.

Contract 0.5.2 adds optional `pending_render` metadata to each Display. It
identifies the exact retained revision waiting for that device and supplies an
authenticated preview path. Passing its `revision` to the existing device
preview endpoint returns that exact frame; omitting the query continues to
return the last-served frame. This is additive metadata under `previews`, so
older compatible servers can omit it without a separate capability.

Contract 0.6.0 defines independently capability-gated photo framing:

- `image_framing` enables normalized focus and zoom on image uploads;
- `limits.image_framing_max_zoom` is required whenever that capability is
  advertised, so an editor never hard-codes the server range; the first
  accepted server value is `4`, as an editor bound rather than an image-quality
  promise;
- framing is accepted only with `fit: fill`; omitting it preserves the
  existing centered Fill result;
- invalid fields, out-of-range focus or zoom, and framing on another fit mode
  return `400 invalid_framing`;
- the server resolves the same intent independently for every target panel,
   rather than applying one fixed crop rectangle to mixed aspect ratios.

Contract 0.7.0 adds the first privacy-preserving personal-data source:

- `personal_data_reminders` remains a legacy server capability for the already
  published `reminders_fridge` widget;
- `personal_data.sources` lists the strict source IDs accepted by the server;
  this Companion requires grouped `reminders` and does not implement a legacy
  fallback;
- `limits.personal_data_stale_after_seconds` tells clients when the server will
  mark a snapshot stale;
- `limits.personal_data_max_ttl_seconds` bounds finite expiry without
  making the app hard-code a retention policy;
- paired clients need the separate `personal_data:write` scope;
- capability support does not grant EventKit permission or enable upload. The
  user must separately authorize Reminders, select one or more lists, and
  enable sync.

The first fixtures use a 24-hour stale threshold and 48-hour maximum TTL as a
reviewable proposal. Both values remain server-advertised so the accepted
policy can change without an app release.

The optional `personal_data_retention` capability allows an explicit
`expires_at: null` when the user chooses Never. The expiry field remains
required in snapshots and status responses. Finite deadlines must respect
`personal_data_max_ttl_seconds`; the content window and stale threshold are
independent of retention. Companion defaults to two days and stores separate
Reminders and Health choices per server. Changing retention requires a sync,
including when snapshot contents have not changed. Older servers keep their
advertised finite limits and do not receive null deadlines.

Contract 0.9.0 extends the 0.8.0 Lineups read/control surface with authoring:

- `lineups` exposes the public resource while Tesserae may continue using
  `Deck` internally;
- the implemented read names and runtime shape remain intact: `dashboards`,
  per-display `current`, `next_advance_epoch`, `advance`, `trigger`,
  `interval_minutes`, `fires_at`, and `anchor`;
- additive fields complete the advanced Deck projection: graph links and touch
  zones, per-dashboard refresh and conditions, navigation/home settings, and
  the full timer, priority, smart-sync, window, day, and fallback state;
- the Swift reader tolerates those additive fields being absent on the deployed
  v0.289.2 projection, but treats absence as unknown rather than an editable
  default while the server-side contract additions roll out;
- `native_editable` and `requires_web_reason` are computed by the server. A
  false value makes the record read/control-only and never permits the app to
  simplify or discard advanced fields;
- `POST /lineups/{id}/actions` accepts `enable`, `disable`, `next`, `previous`,
  and `play`. The state actions return `200 LineupResponse`; paint actions
  require `Idempotency-Key` plus `override_quiet_hours` and return `202 Job`;
- `device_ids` remains the explicit authored binding while
  `resolved_device_ids` is the server-computed action target set. When the
  explicit set is empty, the server resolves the union of member Dashboard
  bindings; a paint action may target all resolved displays or a subset.
  `play` also requires a `page_id` in the Lineup;
- paint jobs use `lineup_action` so Activity can distinguish explicit Lineup
  control from an ordinary dashboard push, while History source remains
  `companion`;
- `lineup_authoring` advertises the native write surface separately from read
  and control; the optional `lineups:write` scope is never inferred from it;
- `POST /lineups` creates Daily, Interval/Keep Fresh, Cycle, or Manual Lineups
  through the same server-owned builder as Tesserae Web and returns an ETag;
- the request may explicitly bind selected, currently unassigned Dashboards to
  its first Display, but the server never silently moves an existing binding;
- `PATCH /lineups/{id}` is partial, keeps every omitted stored field, refuses
  advanced records, and requires `If-Match` so concurrent app/web edits cannot
  flatten one another;
- changing the authoring grant does not require re-pairing. The authenticated
  `GET /session` response returns `token_id`, current `scopes`, and the
  server-resolved Companion `settings_url`; `session_read` advertises this
  surface, while save-time `403 forbidden` remains the compatibility fallback;
- deleting Lineups and editing advanced conditions, graph navigation, home
  behavior, priority, windows, or other web-only fields remain outside native
  authoring.

Contract 0.10.0 adds the separately approved Apple Health source:

- `personal_data_health` is the explicit top-level Health capability and
  `health.summary` must also appear in `personal_data.sources`; neither signal
  alone enables the integration;
- the source reuses `personal_data:write` and the existing latest-only,
  expiring `personal_data_bridge_v1` envelope;
- one atomic snapshot contains nullable Activity, Sleep, and Workouts sections
  for the active instance's latest seven calendar dates;
- Activity carries daily steps, walking/running distance, Move, Exercise, and
  Stand values and goals; Sleep carries one normalized primary night per wake
  date with start/end and stage totals; Workouts carry stable per-instance
  opaque IDs, start/end, duration, bounded metrics, and bounded segments;
- every nullable value is explicit. Zero is a real measured zero, while null
  means no readable value without claiming which HealthKit permission was
  denied;
- routes, coordinates, heart rate, raw samples, HealthKit UUIDs, device/source
  identity, workout events, and free-form metadata are outside the schema;
- the content window does not extend retention: the original defaults are a
  24-hour stale threshold and 48-hour maximum TTL. Optional retention support
  uses the capability and finite limit described above;
- a semantic change may emit source-wide
  `personal_data.health.summary` after the PUT returns. Timestamp- or
  expiry-only renewal emits no data-change event, and the upload response never
  waits for render or delivery.

Contract 0.11.0 adds the first native Gallery management slice accepted in
[Discussion #225](https://github.com/dmellok/tesserae/discussions/225):

- `gallery` gates the entire resource family independently from image push;
- new pairings receive `gallery:read` and `gallery:write` when the resource is
  supported. The write scope covers internal-folder creation and uploads only;
  delete, rename, move, and external-path administration remain outside this
  contract and will require a separate optional destructive scope;
- folder and image identifiers are opaque stable values. Responses expose a
  safe display name, relative authenticated URLs, and a server-computed
  `writable` flag, never a host filesystem path;
- external folders participate in browsing but remain read-only;
- sending an existing Gallery image reuses the current `POST /api/app/v1/images`
  media flow after reading its authenticated content URL. Gallery adds no
  second delivery action, and ordinary Send does not require `frame_cache`;
- each multipart upload contains exactly one image and one independent
  `Idempotency-Key`. The app owns queueing, concurrency, progress, and retry;
- the server decodes and validates every upload, removes location metadata,
  bakes orientation into stored pixels, preserves the ICC profile, and owns
  filenames, thumbnail generation, duplicate policy, and storage;
- `limits.gallery_upload_bytes`, `gallery_image_content_types`, and the
  advisory `gallery_upload_batch_size` keep clients from hard-coding the
  storage adapter's policy;
- `Device.capability_support` is a general server-computed tri-state map. A
  Gallery-capable server carries `frame_cache` as `supported`, `unsupported`,
  or `unknown` from the latest usable heartbeat, never from a model or SD-card
  allow-list. Offline Album authoring remains a later API slice that reuses
  this field.

Tesserae edge v0.300.0 implements this Gallery slice. Contract fixtures and the
local stateful fixture server continue to prove the client/server boundary
without requiring a live operator library.

Contract 0.12.0 records four additive clarifications from that implementation:

- `GalleryUploadContentType` describes accepted source uploads, while
  `GalleryStoredContentType` describes files returned by the library. HEIC and
  HEIF sources are normalized to JPEG and therefore never appear as stored
  content types. The 0.11 `GalleryImageContentType` name remains as a deprecated
  upload-type alias so generated clients do not lose a public schema symbol;
- existing GIF and BMP files are valid stored Gallery images even though the
  Companion upload route does not accept those source types;
- a newly created internal `GalleryFolder.name` is the authoritative normalized
  storage name returned by both the Companion and Web surfaces, not a preserved
  display label from the create request;
- `stale_heartbeat` distinguishes an old report from a device that has never
  reported. It remains `unknown`, preserves its non-null `observed_at`, and is
  judged against the device's own poll cadence rather than a fixed client
  threshold.

Contract 0.13.0 defines the accepted Offline Album authoring and status slice
from [Discussion #230](https://github.com/dmellok/tesserae/discussions/230):

- `offline_albums` is independent from ordinary Gallery browsing and online
  Send. The resource is a nested singleton under one opaque Gallery folder ID;
  a client never creates a Dashboard or Lineup member per photo;
- `offline_albums:write` is optional and operator-granted. Reads reuse Gallery
  and device read access, while preflight and mutations require the explicit
  write grant;
- each complete Album draft carries a name, enabled state, opaque display IDs,
  opaque leading photo `order`, Album-wide `fit`/`fill`, and sequential or
  shuffle playback settings. The adapter returns normalized order: unlisted
  current photos append in natural folder order, cross-folder identifiers are
  rejected, and identifiers deleted before the write completes are dropped;
- preflight is server-computed and non-mutating. Every requested target reports
  runtime `frame_cache` support, any conflicting enabled Album, and a plan when
  enough information exists. `unknown` remains selectable with a caveat; only
  `unsupported` is refused. A write that races with a capability change fails
  atomically with `offline_album_unsupported_targets` and its display IDs;
- `DeviceCapabilitySupport.detail` can carry optional non-negative
  `capacity_bytes` and `max_frames` values reported by supported firmware.
  Missing keys mean not reported, never zero and never a model-derived default;
- frame counts and storage projections carry `exact` or `estimated` accuracy.
  Byte counts are exact only for warmed artifacts or sufficient renderer
  metadata; compressed-size projections remain estimated, and absent storage
  remains unknown. A target plan remains authoritative when the server applies
  a firmware or server default that was absent from capability detail;
- one enabled producer may claim a display. PUT returns
  `409 offline_album_conflict` with a display-to-Album `claims` map unless the
  request explicitly sets `replace_conflicts: true`. Each claim contains an
  opaque Album ID distinct from the encoded folder ID plus its display name.
  Takeover unbinds only the contested displays and preserves displaced Albums
  and their other targets;
- GET and successful PUT return an ETag. Existing Albums require `If-Match`;
  omitting it is creation-only, so Web and Companion cannot silently overwrite
  one another. Material configuration or membership changes invalidate warmed
  frames before a replacement manifest is served;
- desired configuration and the last observed device state stay separate. A
  report may contain only state and observation time on older firmware;
  cached/total/version are optional and are not a live assertion about which
  photo is currently visible. Desired manifest versions appear only once the
  selected frame set is fully warmed;
- DELETE is idempotent for an existing Gallery folder: no Album still returns
  204, while 404 is reserved for a missing folder;
- future per-photo/per-target framing remains additive, but its resolved intent
  must participate in frame identity before cached artifacts can safely reuse
  it.

Tesserae edge v0.305.0 enforces the single-enabled-producer rule, publishes
optional `frame_cache.detail` limits, and preserves Web-authored order, disabled
state, and non-round intervals. The nested Companion routes and preflight
adapter remain a server follow-up; this repository currently ships the
contract, fixtures, Swift transport models, and client surface only.

Upstream PR [#175](https://github.com/dmellok/tesserae/pull/175) merged the
underlying normalized `SourceCrop` renderer primitive. It does not by itself
add this Companion capability, request field, validation, History persistence,
or resend behavior. The maintainer accepted the 0.6 contract shape in
[Discussion #147](https://github.com/dmellok/tesserae/discussions/147#discussioncomment-17861578);
its server adapter remains pending.

## Personal-data snapshot bridge

The iPhone remains authoritative for data behind Apple frameworks. Contract
0.7.0 introduced Reminders; contract 0.10.0 adds Apple Health without changing
that authority boundary:

```text
selected Reminders lists
  -> local filtering and normalization
  -> minimal expiring snapshot
  -> paired Tesserae Server store
  -> pull-based widget at its next dashboard render
```

`PUT /personal-data/reminders` atomically replaces one complete latest snapshot
containing up to 20 selected list groups and 200 incomplete items in aggregate.
Each list has a locally generated opaque publication UUID and its display
title; the EventKit calendar identifier is never uploaded. Each item contains
only an opaque ID, title, optional due date, normalized priority, and an
incomplete marker. Notes, URLs, alarms, locations, and unselected lists are
excluded. An older generated timestamp is rejected so a delayed background
retry cannot overwrite newer data; an exact retry is idempotent without an
`Idempotency-Key`.

List publication IDs must be unique within one snapshot. Duplicate IDs or more
than 200 items across all lists are rejected with `400 invalid_snapshot`; the
server never silently truncates an upload. Once sync is enabled, `lists: []` is
a valid atomic replacement meaning no lists are currently published. The
source remains fresh and widgets show their selected-list-unavailable state.
`DELETE` is reserved for explicitly disabling the Reminders source.

`PUT /personal-data/reminders.fridge` remains server-side compatibility for the
already published `reminders_fridge` widget. This Companion neither writes that
source nor migrates it into grouped `reminders`.

The store retains only the latest value. Raw values are deleted at a finite
`expires_at` deadline, or retained until replacement/deletion when the deadline
is explicitly null on a supporting server. They are removed immediately after
the matching `DELETE /personal-data/{source_id}`. `GET /personal-data/status` returns
only source ID, fresh/stale/expired state, and generated/stale/expiry times. It
is deliberately not a read API for snapshot contents.

Ingestion and rendering remain separate. A PUT stores the snapshot and returns
without rendering, publishing, or writing History. After a successful response,
an accepted semantic change may fire a data-change event into the existing
opt-in page-refresh machinery; render or delivery failure cannot change the PUT
result. The Health source begins with source-wide matching, while timestamp- or
TTL-only renewal emits no event. Existing schedules still handle date-boundary
refreshes and any page that did not opt in.

Raw snapshot values must not appear in logs, API errors, diagnostics, or normal
backups. Render outputs are already excluded from Tesserae backups. While a
render remains in the live cache, its ordinary History thumbnail necessarily
contains whatever was displayed, including reminder titles or health values.
Deleting a source does not retroactively alter an already rendered composition,
and an e-ink panel retains its prior pixels until another frame replaces them.

`PUT /personal-data/health.summary` atomically replaces one seven-date summary.
The user independently enables Activity, Sleep, and Workouts on the phone;
Companion lists every requested HealthKit type and uploadable field before
Apple's authorization sheet. It requests read access only. The three section
keys remain explicit and nullable, at least one section is non-null, and no
authorization status is uploaded because Apple does not expose individual read
denials to apps. Sleep is assigned by wake date while preserving its UTC start
and end. Workout publication IDs remain stable for the same workout on the same
Tesserae instance, but cannot be correlated across instances.

The Health source uses the same paired direct connection selected by the user.
It introduces no developer-operated relay and no Health-specific transport
path. The server operator remains responsible for protecting the Tesserae
server, its network connection, and its access controls. Calendar remains a
later source under this family.

## Photo framing

`POST /images` may include this optional intent when the server advertises
`image_framing`:

```json
{
  "device_ids": ["picpak-kitchen", "e1004-desk"],
  "fit": "fill",
  "framing": {
    "focus_x": 0.62,
    "focus_y": 0.38,
    "zoom": 1.35
  },
  "override_quiet_hours": false
}
```

`focus_x` and `focus_y` are normalized coordinates in the
EXIF-orientation-normalized source image as displayed. Tesserae 0.225.0 applies
orientation normalization before `SourceCrop`; the Companion also bakes
non-upright orientation into upload pixels. `zoom: 1` means ordinary Fill;
larger values crop more tightly, up to the advertised maximum. For each target,
the server first derives its ordinary Fill crop from normalized source and
target aspect ratios, divides both crop dimensions by `zoom`, centers the
result on the requested focus, and clamps it inside the source bounds. The
OpenAPI `ImageFraming` schema defines the exact formula.

This target-independent intent is important when one send contains both
portrait and landscape displays: each panel receives a different source crop
while preserving the user's chosen subject and zoom. Rotation is intentionally
deferred from this first slice. History may return the original framing, and a
client may reuse that intent to reproduce or re-target the composition.
Resolved per-target rectangles stay server-internal because they are derived
from a particular target set. Original-target resend continues through the
canonical retained-composition path.

## Remote image URLs and webpages

The two URL-backed actions remain separate because their failure modes,
resource limits, and server machinery differ:

- `/image-urls` fetches one remote still image, retains that fetched source as
  the History composition, and then applies the selected fit to each target;
- `/webpages` performs one top-level Chromium render, retains that screenshot
  as the History composition, and then applies the selected fit to each target.

Both routes fetch or render once per Job at a logical source size. Mixed target
dimensions do not cause per-display webpage renders; the existing push fan-out
adapts the one composition for each target group.

`/webpages` accepts an optional advanced `viewport_w` from 200 through 4096
logical pixels and defaults to 1280 when it is absent. The server owns the
logical capture height; the first app UI does not need to expose either
dimension.

The Web UI's iframe remains a deliberately lightweight preview. A site may
block that iframe with `X-Frame-Options` or CSP even though a top-level
server-side Chromium render succeeds. The Web UI's optional manual Server
preview and Companion `/webpages` must share one bounded rendering primitive,
including its render queue, timeout, concurrency cap, and short cache:

- a manual Web UI preview returns a PNG without publishing or writing History;
- a Companion `/webpages` Job publishes to explicit targets and writes
  canonical History.

Sharing the rendering primitive does not merge the callers' trust policies.
Current operator-driven Web UI fetches may allow same-host or private-network
destinations. Companion bearer tokens must always use a strict public-network
policy that refuses private, loopback, link-local, reserved, unspecified, and
embedded-credential URLs, with equivalent redirect checks and no client
override. A server adapter must therefore pass an explicit strict policy into
the shared primitive rather than inheriting an operator `allow_local` setting.

## Display and dashboard reads

Display status exposes raw `last_seen_at` plus optional server-derived
`fresh`, `stale`, or `unknown`. It does not promise generic
online/sleeping/offline truth because many e-ink devices intentionally sleep.
REST devices may also include `has_pending_render`: `true` means Tesserae has
rendered a newer full frame than the one most recently handed to the device.
Older compatible servers omit the field, and transports without a reliable
served signal report `false`.

When Tesserae retains that newer frame, `pending_render` identifies its opaque
`revision`, optional render time, and authenticated preview URL. Clients use
the revision with `GET /devices/{device_id}/preview?revision=...` to show a
separate Next Screen without replacing the last-served Current Screen. The
server returns `404` if that exact retained revision is no longer available.

Dashboard lists contain stable IDs, names, kind, bound device IDs, and an
optional web-management URL. Listing dashboards never triggers preview
renders.

When the capability probe advertises `previews`, the device endpoint returns
the last-served device-specific viewable PNG for REST polling devices, with a
content-addressed ETag. This represents the last full frame handed out by
`/frame`, not proof that the physical refresh completed. MQTT and push
transports fall back to the latest server render. Image fit and panel geometry
must already be applied. Renderer-specific palette and quantisation should be
represented when the renderer can expose a reusable PNG from that stage. It is
still not a guarantee that a newer on-glass patch or overlay is included. It
returns `404` when no retained served preview is available.

### Native panel preview extension

Under `previews`, a device may advertise `native_preview` with logical
`width`, `height` and an opaque `revision`. Only this field selects the
native preview. The hardware name, colour gamut and firmware never select
a route. Clients build the authenticated path from the device ID and pass
`?revision=...` to `native-preview` with `devices:read` and `dashboards:read`.
The server returns a PNG of page one of the active panel with recent values.
The device may have navigated elsewhere or be showing a temporary picture.

A configuration revision identifies the panel and layout. An ETag identifies
the actual image, which may change under the same revision. Revalidate with
`If-None-Match`. A `304` keeps the image. A `404` clears it until another
refresh. A change of source or revision invalidates the preview immediately.
Keep the panel dimensions used for sending separate from preview dimensions.
An optional `panel.refresh_floor_s` is advisory and does not control polling.

### Dashboard previews

The Dashboard endpoint returns a cached composition PNG, or `202` with
`Retry-After` while the server prepares one in the background. An optional
`device_id` selects target dimensions; otherwise Tesserae resolves the
Dashboard target or virtual panel. Both endpoints accept `If-None-Match` and
return `304` when the cached client image remains current. The app keeps its
aspect-correct placeholder whenever `previews` is absent or no image exists.

## History, composition previews, and resend

When the capability probe advertises `history`, Activity can combine immediate
Companion Job progress with canonical server History:

- `GET /history` returns push rows newest first with an opaque `before_id`
  cursor and server-bounded `limit`;
- rows include the source, friendly label, original target snapshot, outcome,
  optional error and duration, preview availability, server-computed
  resendability, the original image fit mode, and optional framing intent when
  known;
- `GET /history/{id}/preview` returns the retained composition PNG with
  ETag/304 semantics;
- `POST /history/{id}/resend` uses the same required `Idempotency-Key`,
  asynchronous Job, and quiet-hours policy as the existing writes.

A History preview always answers **what content was sent**. A dashboard
composition is already rendered at panel dimensions and is therefore close to
WYSIWYG before renderer-specific processing. A photo/file/URL composition is
the input image and does not represent its later Fit/Fill/Blur/Stretch/Center
or device treatment. The device preview answers **what full frame was most
recently served to that particular display**, while `has_pending_render`
indicates that a newer server render is waiting for its next wake.

V1 resend targets only the original device snapshot and republishes the
retained composition through the canonical server path. The original fit and
framing intent remain History metadata for reproduction or re-targeting;
resolved crop rectangles are not public state. Resend records a new History
row rather than mutating the original and returns `not_resendable` or
`not_found` when the retained composition is unavailable. A successful Job may include
`result.history_event_ids` so Activity can replace local Job progress with
canonical rows without timestamp heuristics.

## Writes, quiet hours, and jobs

All five writes accept:

- targets, with omitted dashboard targets meaning “use bindings”;
- `override_quiet_hours`, defaulting to `false`;
- a required `Idempotency-Key` header.

For dashboard push, image upload, image-URL push, webpage push, and History
resend, reuse of the same key and payload returns the original persisted Job.

The same credential, method, path, key, and payload returns the original job.
Reusing a key with a different payload returns `409 idempotency_conflict`.

Job lifecycle and business outcome are intentionally separate:

```json
{
  "job": {
    "id": "job_01JQUIET",
    "kind": "dashboard_push",
    "status": "succeeded",
    "target_device_ids": ["picpak-kitchen"],
    "created_at": "2026-07-28T15:00:00Z",
    "updated_at": "2026-07-28T15:00:01Z",
    "result": {
      "status": "quiet",
      "reason": "all_targets_in_quiet_hours",
      "device_ids": ["picpak-kitchen"]
    },
    "error": null
  }
}
```

- Lifecycle is `accepted`, `running`, `succeeded`, or `failed`.
- A successful outcome is `published` or `quiet`.
- `quiet` is not infrastructure failure; the server correctly respected
  policy without refreshing the target.
- A failed job has a stable machine `error.code` and safe diagnostic message.
- A History resend Job uses `kind: history_resend`.
- Remote-image and webpage Jobs use `kind: image_url_push` and
  `kind: webpage_push`.
- `history_event_ids`, when present, precisely correlate a terminal Job with
  the canonical History rows it created.

Companion's explicit user-initiated Send, Share, Dashboard Push, and Resend
actions request an override. Shortcuts continue to respect quiet hours by
default because they may run as automations, and expose an explicit override
parameter when immediate delivery is intended.

## Client and server implementation boundary

The server implementation should be a thin adapter over existing Tesserae
stores, `PushManager`, and the shared bounded webpage-render primitive, not a
second delivery or Chromium pipeline. The iOS app does not use firmware tokens,
the global webhook credential, Flask session cookies, privileged MCP, or
internal web routes.

The client includes a live `URLSession` transport and the base write path has
been verified against an edge Tesserae server and physical display. Contract
0.4.1, 0.5.0, accepted 0.6.0, and accepted 0.7.0 extensions remain
capability-gated until their matching server implementations and compatibility
evidence are recorded. For 0.7.0, the implemented EventKit UI supports explicit
list selection, manual refresh, process-lifetime change notifications, and a
catch-up check whenever the App becomes active. Foreground and EventKit
triggers share one debounced path; the App compares a locally stored digest of
the last successful payload and only republishes changed content or a missing
or non-fresh server snapshot. These mechanisms do not provide a guaranteed
background wakeup. The generic server adapter and latest-only snapshot
store are proposed in upstream Draft PR
[#183](https://github.com/dmellok/tesserae/pull/183); the separately published
Apple Reminders widget remains an opt-in community package.

## Contract checks

From the companion repository:

```sh
python -m pip install -r Contracts/requirements.txt
python -m pytest Contracts
swift test --package-path Packages/TesseraeKit
```

The Python checks validate every fixture against its OpenAPI component,
operation ID uniqueness, required endpoint coverage, Job/result separation,
idempotency headers, image-fit fallback and expansion, History composition
semantics, resend correlation, strict URL policy, single-render webpage
semantics, EXIF-orientation-normalized crop resolution, strict personal-data
schemas and metadata-only status, and the stateful local fixture server. Swift
tests decode the same JSON files into `TesseraeKit` models, exercise the
rotated-EXIF JPEG fixture, and verify Personal Data PUT/status/delete transport.
With
`TESSERAE_FIXTURE_BASE_URL` set, they also exercise the live transport from
pairing through publish polling.

## Remaining decisions

- first stable Tesserae release containing the base contract;
- first edge and stable Tesserae revisions implementing contract 0.4.1;
- first edge and stable Tesserae revisions implementing contract 0.5.0;
- first stable Tesserae revision including the additive 0.5.1 Dashboard icon;
- first stable Tesserae revision including the additive 0.5.2 exact pending
  preview metadata;
- first edge and stable Tesserae revisions implementing the accepted 0.6.0
  `image_framing` adapter and History/re-targeting semantics;
- maintainer review of the proposed 0.7.0 endpoint names, 24-hour stale
  threshold, 48-hour maximum TTL, and out-of-order replacement semantics;
- first edge and stable Tesserae revisions implementing the 0.7.0 snapshot
  store and bundled Reminders widget;
- the exact reusable PNG stage each packed renderer exposes as its
  device-specific preview.

## Native Dashboard settings (additive capability)

`dashboard_settings` advertises GET/PATCH
`/api/app/v1/dashboards/{dashboard_id}/settings`. GET requires `dashboards:read`;
PATCH requires the separately granted optional `dashboards:write` scope. This
capability is optional; older servers keep preview/push and web editing.

The response provides `kind`, `can_edit`, a whole-page `revision`, settings,
server-owned appearance choices, and Canvas inputs. Servers with only this
capability expose metadata settings for Grid dashboards. Input targets, source code, CSS, and layout never cross
this editing boundary. Unsupported input types remain read-only in the app.

PATCH carries the fetched revision plus only changed `settings`/`inputs` keys.
Omission preserves a value; explicit null clears supported nullable values.
Secret inputs return a configured flag without their value; empty replacement
text in the app preserves the original and Clear is a distinct action.
A `409 revision_conflict` keeps the draft until the user chooses to reload.
`400 invalid_request` may include `error.fields` keyed by `settings.name` or
`inputs.<name>` for inline errors; `403` is a permission failure, not a request
to pair again. Successful save returns the updated detail, invalidates cached
previews, and does not itself push to hardware. The app reuses existing preview
and push endpoints after saving.

The additive `dashboard_component_settings` capability extends the same response
with `schema_revision`, `components`, and `coverage`. Each component describes
one Grid cell, Canvas widget/data element, Code widget source, or binding.
Its fields reuse the input schema, with server-generated `field_id`, defaults,
override/mixed state, limits, clear/reset support, and dynamic-choice metadata.
Declared inputs take precedence over the corresponding discovered fields.
Components are grouped by instance even when several fragments use the same
widget. Component and field IDs are opaque; clients must not construct paths
into the saved document from a label or widget name. Unknown types and
unavailable widgets are displayed without erasing their data. Native clients send `X-Tesserae-Dashboard-Controls: 1` on settings GET,
choices GET and settings PATCH. Servers advertising `dashboard_native_controls`
then also expose conditional fields, sliders, location search and colors.
Without the header the existing read-only policy remains unchanged. Older
servers ignore this additive request header.

`visibility_conditions` is an AND array of `{field_id, expected}` entries.
Controllers use public field IDs, including declared inputs that cover a
component option. A scalar compares using the web form's primitive text
normalization; an array is any-of and `{not: scalar-or-array}` negates it.
A hidden controller hides its dependents. `visible` describes saved state;
new clients recompute conditions against their shared draft. Unresolvable,
cyclic, mixed or secret controllers keep an explanatory read-only field.
Hidden draft values remain available if revealed again; hidden changes and
resets are omitted from PATCH. The server independently evaluates the combined
candidate and rejects explicit hidden writes atomically.

Sliders carry `minimum`, `maximum`, `step` and optional `unit`; absent limits
use 0/100/1. Dragging snaps relative to the minimum, while precise numeric
entry is validated without silently clamping stored values. Colors keep their
existing CSS or theme string until explicitly edited. New color values must be
six-digit `#rrggbb`, matching the web editor; the native picker writes opaque hex.
`location_search` values use `{name?, country?, admin1?, latitude, longitude,
timezone?}`. Coordinates must be finite and in range; zones must be valid IANA
identifiers. Picking a search result replaces the place; manual coordinate
edits retain the existing zone and metadata unless explicitly edited.

PATCH adds `component_values` keyed by opaque field ID and `reset_fields` for
both declared and component fields. New clients send the fetched
`schema_revision` with every save; `409 schema_conflict` preserves the draft.
Reset deletes explicit overrides, null explicitly clears, and omission keeps
the current value. All sections validate and save atomically, with errors at
`component_values.<field_id>` or `reset_fields.<field_id>` as applicable.
The server rejects overlapping declared-input and component writes to the same
target. `value_state: mixed` has no single value to initialize; opening the
form preserves every target until an explicit edit or reset. Schema revisions
cover component targets and widget field definitions, while ordinary changes
to dynamic choice availability do not invalidate the whole form.
Older-server responses decode with empty components; their PATCH bodies omit
the extension keys. Defaults shown in a form are never implicitly persisted.

`GET /api/app/v1/dashboards/{id}/settings/fields/{field_id}/choices` uses
`dashboards:read`, `q`, `limit`, `offset`, and optional `schema_revision`.
It returns `status` (`ready` or `unavailable`), `choices`, pagination metadata,
and the schema revision. A provider failure remains distinct from an empty
result; `unavailable` can be retried without discarding the selection. Secret
and unrelated fields cannot be queried. Ordered multiselect
values retain their order; saved choices missing from the latest results stay
in the draft until explicitly removed. Newly introduced choices are validated
against the current provider; unchanged missing selections remain intact.
Secret fields omit values, defaults, and choices, and safe validation errors
never include submitted values.

Location fields reuse scoped choices: `q` searches Open-Meteo places or accepts
an explicit `latitude,longitude` pair. An empty query performs no upstream
request. Choices carry canonical location objects as values; provider failure
returns `unavailable` without exposing raw errors. Manual coordinate entry
remains available without search.

The shared examples include `dashboard-component-settings-response.json`,
`dashboard-component-settings-patch.json`, and
`dashboard-settings-choices-response.json`. They are copied directly from the
server contract fixtures and decoded by the Kit tests alongside the older
settings-only response.

## Known-MAC Bluetooth association

`POST /api/app/v1/devices/lookup` requires `devices:read` and accepts
`{"mac":"f8:5b:1b:4f:e8:44"}`. The MAC must already be known from an authenticated
Bluetooth record. The response is `{"device_id":"server-device-id"}`, or
`{"device_id":null}` for unknown or ambiguous matches. This read-only lookup
never claims a device, changes its configuration, or returns firmware tokens.
MACs are not exposed by the device list; some firmware endpoints treat them as
credentials. POST keeps the known MAC out of URL query logs.

The app ignores legacy device-list MAC fields and only associates existing
inventory IDs returned by this lookup. An older server's 404/405 means no
automatic MAC match; canonical device IDs and previously saved explicit
associations remain available. Query cancellation or a server switch discards the result.

## Server display mode

Self-hosted servers advertising `device_display_mode` support GET and PUT
`/api/app/v1/devices/{device_id}/display-mode`. Both need `devices:read` and
`dashboards:read`. PUT also needs `device_setup:write` and accepts only
`{"mode":"frames"}` or `{"mode":"native"}`. Both return HTTP 200 with
`device_id`, `mode`, `can_enable_native`, nullable `unavailable_reason` and
nullable `panel_name`. A 409 `native_unavailable` prompts a fresh read.
Switching to frames preserves the panel, including when native is unavailable.

Companion confirms the current session, device lookup, inventory and hardware
before writing. The server selection applies at the next Wi-Fi heartbeat.
In Bluetooth mode, the device waits until Automatic (Wi-Fi) resumes. Neither
operation changes the Bluetooth connection mode or sends a frame.

## Confirmed device modes

Servers advertising `device_mode_observations` accept
`PUT /api/app/v1/devices/{device_id}/mode-observation` with
`device_setup:write`. The body requires `mode` (`wifi` or `bluetooth`),
`observed_at` (RFC 3339), and `source` (`ios_ble`). A successful idempotent
write returns 204; older observations do not replace newer evidence.
Servers also advertising `device_status_observations` accept optional `battery`
(`percent`, `observed_at`) and `firmware` (`version`, `observed_at`). Each reading
keeps its own original collection time and merges independently of mode. Missing
values never erase readings. The app sends these fields only with that capability.
Device responses may expose the latest observation, readings and `received_at`.
These are advisory facts and do not change server transport or delivery rules.
The app persists confirmed observations before upload and retries them while
active, with acknowledgements scoped to the server and exact observation.
Bluetooth keys and image data never enter this report.
