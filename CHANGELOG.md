# Changelog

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
