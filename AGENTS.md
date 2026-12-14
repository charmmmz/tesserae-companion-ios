# UI conventions

For SwiftUI work, follow the UI conventions in `DESIGN.md` and reuse
`App/Sources/DesignSystem/TesseraeToolbarActions.swift` and `TesseraeTheme`.

- Put page actions in one `TesseraeToolbarActions` capsule. Root pages use
  `TesseraeRootToolbar`, which adds Settings.
  Use one `.tesseraeTabSendChrome()` per tab container to keep the 56-point Send
  button above navigation and outside split-view columns. Keep it 16 points
  inward and 12 points above the bottom tab bar or bottom safe area. Use
  `.tesseraeTabSendViewport(isSelected:)` on each tab to reserve space.
  Let display details scroll behind Send. Keep the last row reachable above
  it at the end of the scroll. Hide the shared button in
  Dashboard settings and on Cloud Dashboard details that offer Push.
  Messages appear 8 points below the window's top safe area, directly below
  the Dynamic Island/status bar, above navigation and presented sheets.
  Pages reserve space for any persistent message overlap.
  Do not create separate trailing toolbar items, local button sizing, or custom
  capsule backgrounds in feature views.
- Keep the same fixed `ToolbarItem` ID for a logical action group across pages,
  even when its buttons or width change. The shared capsule uses
  `"tesserae-page-actions"`. Give other logical items their own stable IDs.
  Do not derive these IDs from the page, action count, or a new UUID. View IDs
  and accessibility identifiers do not replace the `ToolbarItem` ID.
- Pushed selection pages use the same capsule, including single Done actions.
  Custom sheet-header icons use `.tesseraeModalChromeButtonStyle()`; preview
  overlays use `.tesseraeIconActionLabel()` so Dynamic Type cannot overflow
  their action targets. These shared helpers own sizing and icon styling.
- Keep native Back and modal Cancel/Done in their semantic placements. Use
  accessible SF Symbol labels for simple Save/Done, Cancel/Close, Back, and Add
  actions. Keep complex operations and destructive confirmations descriptive.
- Use `.tesseraeScreenBackground()` on ordinary pages. For Forms/Lists, hide the
  system scroll background. Preserve deliberate photo/camera canvases and the
  original colours of display previews.
- Preserve disabled/loading states, permissions, draft protection, localized
  accessibility names, and minimum 44-point action targets.
- Run `python3 Scripts/check_ui_conventions.py` and relevant existing simulator
  UI flows after UI changes; inspect captured images before updating screenshots.
- When a README screen changes, refresh its original simulator capture and
  update both the image `src` and link `href`. Use a new descriptive filename
  for a visibly changed capture, remove superseded unused images, and update
  `docs/images/readme/README.md` with the capture point and provenance.

## Interaction design

Apply these principles when designing, implementing, and reviewing UI changes.

- **Visual continuity.** Carry a recognizable element into detail. When opening
  Dashboard settings from a card, reuse its name and the selected display's
  preview at the same aspect ratio. Keep preview context separate from bindings
  and Push targets.
- **Navigation hierarchy.** Move just the image between a visible thumbnail
  and the detail preview. Keep a single image visible during the transition.
  Fade the list out and the detail controls in at their final positions
  and normal size. Keep search and actions still as the image moves. Reverse
  the transition on Back and follow the swipe through cancellation.
  Keep inline expansion within the card. Use a standard push for deeper
  settings or an unavailable image match, and a sheet for a focused task
  such as Push.
- **Progressive disclosure.** Show essential information and primary actions
  first. Reveal secondary details in place when useful. Keep Dashboard title
  navigation, inline preview expansion, and Push as distinct actions.
- **Preserve context.** Retain search, scroll position, expanded groups, and
  selection on return. Match a Dashboard card by group and Dashboard ID. After
  paging through Library photos, return to the current photo if visible.
- **Immediate feedback.** Show progress and outcomes near the affected control,
  device, or task. Distinguish submission from confirmed display updates and
  offer a clear recovery action on failure.
- **Content first.** Show available, authorized content while refreshing in the
  background. Respect account and server boundaries. Reserve space for missing
  previews so loading does not move controls or interrupt editing.
- **Send outcomes.** Preserve per-display results. An unconfirmed submission
  should offer a way to inspect Activity before any new write. Keep possible
  duplicate confirmations and never retry on a different connection.
- **Local updates.** Update only the affected content, such as a battery
  reading, playback state, or job status. Keep surrounding controls stable
  and preserve unsaved edits during refreshes.
- **Reversible, accessible motion.** Keep transitions brief and interruptible.
  Protect drafts on both Back and swipe gestures. Respect Reduce Motion by
  avoiding large movements and zooms. Convey identity and status with text
  and VoiceOver labels even when motion is disabled.

For changed flows, check entry and return, including cancelled gestures, slow
or missing previews, repeated items across groups, and Reduce Motion as applicable.
