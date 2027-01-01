# Changelog

## 1.0.0 — First stable release
- No functional changes from 0.8.0. Controls, pins, plugin ID and saved preset and startup formats are unchanged.
- Released under the MIT license.
- Rewrote the README for general use.

## 0.8.0 — Director-only runtime
- Removed the Load mock data and Simulate alternate routing controls, in-plugin simulated inventory, and simulated recall path.
- All discovery, capture, recall and verification now use the Director API. Test fixtures live exclusively in the automated test harness.
- Existing Director presets and startup settings retain their storage schemas; legacy test presets are blocked until explicitly cleared.

## 0.7.0 — Persistent startup connection
- Opt-in embedded credential and exact site ID storage (not a claim of encryption at rest).
- Configurable Read Only / Active boot mode, automatic reconnect with bounded retry backoff for transient errors.
- Routing Ready and Busy output pins, no automatic recall or queued early triggers.
- Save, reconnect, disconnect and forget actions; changed key/site resets Boot Active.
- Tests cover reboot simulation, exact-site selection, delayed connection, fail-closed startup, pin-triggered recall and credential clearing.

## 0.6.0 — Scrollable receiver tree and slot recall controls
- Multiple independently expanded receivers, row/page scrolling with continuation headers.
- Recall list with eight individual Preview and Recall buttons, independent of preset editor selection.
- Default Read Only / Active routing lock on all pages; guards all recall paths including exposed trigger input pins.
- Fresh preflight for direct recall; stale-preview check when applicable, scoped diff, sequential writes and readback retained.
- Read Only stops any remaining receiver writes (cannot undo in-flight requests). No preset storage schema change.

## 0.5.0 — Single-column RX routing view
- One indented checkbox row per RX channel with current TX channel@device and subscription status.
- Compact expansion arrows and 12 channels per page.
- Refresh routing directly from Presets, retaining the expanded device on same-site refresh.
- Explicit display of unassigned, missing or conflicting metadata; no change to preset storage or recall scope.
- Added simulated layout, subscription display and refresh/readback tests.

## 0.4.0 — Expandable channel checkboxes
- Replaced channel dropdowns with inline expandable channel checkbox rows.
- Parent checkbox selects all RX; mixed state displays a dash; unchecking the last child excludes the parent.
- Expand an unchecked device to select only the desired channels.
- Six device headers per page, up to twelve channel checkboxes in two columns per expanded page.
- Retains the v0.3 storage schema and scoped recall behavior.
- Added tests covering expansion/collapse, mixed/all/none states, right-column toggles and paging.

## 0.3.0 — Device checkboxes and receive-channel scopes
- Replaced receiver list/toggle action with checkbox-style per-device controls and paginated rows.
- Each included device has a channel dropdown with all, clear and individual RX toggles.
- Added channel-level capture, mutation and readback scope; excluded channels stay untouched.
- Schema-2 presets load as all-RX scopes; saved captures are preserved if Designer retains the slot storage.
- Automated tests cover partial channel recall, migration, pagination and existing safeguards.

## 0.2.0 — Scoped preset development preview
- Eight named slots with independent site-bound receiver selections and saved RX routes.
- Capture fresh assignments, explicit unassigned channels, and display the saved routes.
- Mock alternate routing simulation; live preview, arming, diff-only recall and readback.
- Preflight aborts missing/offline devices, changed RX identity or stale preview.
- Sequential per-receiver updates stop on error; partial results are reported.
- Preset JSON stored in hidden Q-SYS text controls; actual Designer/Core persistence not yet verified.
- Added simulated tests for scope isolation, restore, clearing, preflight, errors and readback.

## 0.1.0 — Development preview
- Read-only Director site, device and channel discovery.
- Mock offline data and in-memory site routing capture preview.
- HTTP, GraphQL and invalid JSON failure reporting; stale response guards.
- Initial source build and mock test harness.
- No recall, persistent presets, DDM or production Core validation yet.
