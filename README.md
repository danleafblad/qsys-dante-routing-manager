# Dante Routing Manager for Q-SYS

Independent experimental Q-SYS plugin for managing Dante routing through the documented Dante Managed API. Not an Audinate or Q-SYS product.

**Version 0.8.0 — development preview for Q-SYS Designer 10.5.2.** Includes eight named preset slots with expandable device rows, parent and channel checkboxes, and independent RX channel scopes, plus slot-specific preview and recall with readback, a global routing lock, external recall pins and opt-in persistent startup connection. Dante Director is the only runtime backend. Test fixtures are confined to the automated test harness. Live recall is experimental: test only with non-production devices.

## Install or update

1. Download [Dante Routing Manager.qplug](dist/Dante%20Routing%20Manager.qplug) using the raw/download option (do not save the GitHub HTML page).
2. Close Q-SYS Designer. Replace the old file in your Windows user Documents folder under `QSC\Q-Sys Designer\Plugins` (often `%USERPROFILE%\Documents\QSC\Q-Sys Designer\Plugins`). If Documents is redirected, use the actual Documents folder.
3. Reopen Designer 10.5.2 and create a fresh blank test design. Drag **Dante Routing Manager** into the schematic from Schematic Elements > Plugins. The plugin header should say v0.8.0. Starting with a fresh design avoids relying on Designer component migration. If updating a saved v0.2 design, keep a backup: the plugin migrates schema-2 preset JSON as all-RX scope when Designer preserves the stored controls, but that Designer-level migration has not been tested.
4. Press F6 to emulate. There are three pages: Connection, Presets, and Recall.

## Live Director test

1. Generate a dedicated temporary API key (Settings > API Keys) scoped to the intended home/test site. Ensure the home Dante devices are enrolled and online. First try discovery and capture with a read-only key, if available.
2. Connection: enter the key and click **Connect to Director**. Select the intended site. Confirm the device/channel inventory agrees with Dante Controller.
3. Presets: use a new slot. If a slot contains an old test-mode preset, use Clear slot first; legacy test data is never converted to live routing. Check the receiving device(s) whose subscriptions you want to manage, expand any receiver and check/uncheck individual RX channels, then capture. **Include all RX** includes every online receiver with known RX channels and resets their channel scopes to all; unavailable/unknown devices are not silently included. Check the displayed selection and saved rows.
4. Make one harmless routing change via Dante Controller on a test receiver. Use an API key authorized for routing changes for the recall test.
5. Recall: click **Preview** on the intended slot row and inspect the proposed difference. Confirm that the only change(s) involve the intended receiver. Switch to **ACTIVE**, then click **Recall** on that row. Switch back to **READ ONLY** after testing.
6. The plugin refreshes routing, aborts if a displayed preview for that slot is stale, writes only differing subscriptions on selected receiver(s), and reads back status. Check the result against Dante Controller. The verification confirms reported subscription state, **not audible signal**.
7. Click **Disconnect** when done. If you saved a startup credential, click **Forget saved key** before sharing a design and revoke the credential when appropriate. Previous backups may still contain saved credentials.

The key entry is unmasked and cleared on Connect. By default, the session key lives in Lua memory only; **Save current key + site** explicitly opts into persistence using a Q-SYS embedded Custom Controls component (see Q-SYS [Storing Secrets in Plugins](https://help.qsys.com/DeveloperHelp/Content/Code_Examples/Storing_Secrets_in_Plugins.htm)). This hides the key from normal plugin UI and pins, not from anyone who can extract design state; encryption at rest is not claimed. Protect the design, Core access, exports and backups, and use a dedicated least-privilege site-scoped API key. No API secret is stored in preset slots, logs, or source code. The API endpoint uses HTTPS and is fixed to Director.

## Configure unattended startup

1. Connect to Director with the dedicated key and select the intended site.
2. Click **Save current key + site**. Confirm the displayed saved site. The default boot mode is Read Only.
3. Optionally click **Boot: Read Only** to switch to **Boot: Active**. This is independent of the current mode at the top of the window. Saving a different key or site resets this preference to Read Only.
4. Save/deploy the design and test a Core reboot (or stop/restart emulation first). The plugin uses the exact saved site ID, never the first available site. Active is enabled only after successful discovery and inventory read, and no preset is automatically recalled. Connection timeouts, HTTP 429 and 5xx errors retry with 5/15/30/60-second backoff; authentication/authorization or missing-site errors stop and remain Read Only.
5. If using startup automation, expose **Routing Ready** (output) and optionally **Busy** (output). Routing Ready is high after a successful Director connection in Active mode and stays high during recall; Busy indicates requests or operations in progress. Gate external trigger logic on readiness and avoid issuing triggers while Busy is high. Early or busy triggers are ignored, not queued. Routing Ready is not a continuous reachability monitor; every recall still reads fresh routing.
6. **Disconnect** clears only the in-memory session and cancels startup retries. **Reconnect saved** connects to the saved site using its boot mode. **Forget saved key** clears the stored entry and disconnects. Clearing does not remove credentials from previous design backups; rotate/revoke when necessary.
7. Embedded storage and control pins are exercised in simulated tests, but actual Core reboot persistence and pin wiring require hands-on validation. Keep a backup before updating an existing plugin instance.

## Routing lock and recall control pins

- **READ ONLY** is the default unless Boot Active was explicitly configured for the saved connection; manual connect, disconnect, and switching sites return to Read Only. It prevents both UI recall and pin-triggered recall; discovery, refresh, local preset editing, capture, and preview remain available.
- **ACTIVE** permits routing changes and stays enabled until manually locked, disconnected, or a different site is selected. Reconnecting the saved site follows the saved boot mode. Switching back to Read Only during a recall prevents the next receiver write; requests already dispatched cannot be cancelled or undone. The plugin reports partial results and does not roll back.
- On Recall, each of the eight rows has a Preview and Recall button. Preview reads only. Recall (UI or pin) performs a fresh preflight; if the current preview belongs to the same slot, it also checks for stale routing before writing. Without a preview, it calculates the current scoped diff and applies only changes. Busy triggers are ignored rather than queued.
- In Designer, select the component and expose the desired **Recall Slot 01** through **Recall Slot 08** control pins (internal names `RecallSlot1` through `RecallSlot8`). Wire Q-SYS trigger outputs or logic to these inputs; each slot number remains bound to that preset regardless of the Presets editor's selection or preset name. No pin can enable Active mode. Actual Designer pin exposure/wiring needs a hands-on test.

## Preset behavior and limitations

- Every slot stores its own name, management mode, site ID, receiver selection, per-device channel scopes and captured assignments in a hidden Q-SYS text control. Save your `.qsys` design to persist the control state; actual Core persistence/reboot behavior and maximum storage size have not been validated.
- Capture reads fresh data and includes only the selected RX channels (all RX is the initial default for each checked receiver). Unassigned selected RX are explicitly saved; excluded RX are never changed. A device or channel selection edit invalidates that slot's old capture; other slots remain untouched. Unchecking a device removes its custom selection; checking it again includes all RX. Unchecking the last individual channel excludes the parent. Captures require at least one included RX.
- Click **▸** to show individual checkboxes immediately below a device. Multiple receivers can stay expanded independently of selection. The 19-row viewport has Up/Down controls (one row) and Page controls; continuation headers identify the receiver when scrolling through a large device. Each row shows its RX name, current TX channel@device subscription, and the reported API status. Use **Refresh routing** on the Presets page after external changes; this updates the displayed routing without changing the preset scope or capture. The display reflects the most recent successful read, not a continuous monitor or confirmation of audible signal. Unknown/incomplete/conflicting metadata is explicitly labeled. Clicking a mixed (dash) parent selects all channels; unchecking an all-selected parent clears it. Expanding/collapsing alone does not alter the scope. The checkbox visuals use native flat Q-SYS toggle controls; actual Designer layout still needs hands-on verification.
- A recipe is tied to its original site and mode. Connect to the matching site to make changes, or reset a slot with **Clear slot**.
- Preview blocks missing/offline receivers or transmitters, ambiguous TX names, changed RX channel counts (all-RX mode) or selected RX identities, and incomplete subscription metadata. Device IDs and RX indices identify the receiver; TX device/channel names identify the source. Renamed sources must be recaptured. Capture is not a network/cloud backup of everything.
- Recall sends one request per changed receiver in sequence; no operation is atomically applied across multiple devices. If a request fails, later writes stop, then verification reports the actual state. Partial changes are possible. No automatic rollback in this release.
- A fresh readback retries four times for both assigned and cleared subscriptions. A response acknowledging a request is not proof of established audio. Live source changes can interrupt audio.
- Old test-mode slots are displayed as legacy test presets; their stored values remain intact until explicitly cleared, and the plugin will not apply them to Director.
- No DDM support. Recall input pins require Active mode, an accessible matching site and a captured preset. Unattended recall after startup requires a saved connection and Boot Active, with readiness gated logic. Shared Audio Group and AES67/ST 2110 subscriptions are outside the documented Managed API's supported scope.
- Live HTTPS, actual Q-SYS UI rendering and design-storage behavior require hands-on testing. This release is not production-ready.

## Development

```sh
python3 tools/build.py
lua tests/run.lua
```

- `src/plugin.lua` — Q-SYS component, controls and page layout
- `src/model.lua` — discovery, normalized inventory
- `src/preset.lua` — site/receiver/channel selection, capture, preflight, diff and readback verification
- `src/runtime.lua` — state machine, JSON slot storage, HTTPS/GraphQL operations
- `tools/build.py` — deterministic concatenation
- `tests/run.lua` — mocked Q-SYS controls, JSON codec, Director HTTP responses and timer, tests of parent/child checkbox scope, single-column expansion, subscription readouts and refresh, multi-receiver expansion and scroll viewport, slot-specific control pins and routing lock, saved startup credentials, exact-site reconnect, retry, ready/busy outputs, v0.2 migration, independent selection, restore, scoped recall, preflight, mutation shape, explicit clear and partial failure

GitHub Actions performs a rebuild, checks that the committed plugin is current, validates Lua syntax and runs the simulated integration test suite. Those tests do not exercise Q-SYS's actual rapidjson implementation, HTTP stack, UI, or Dante Director.

## References

- [Q-SYS Basic Plugin Framework](https://help.qsys.com/DeveloperHelp/Content/Code_Examples/Basic_Plugin_Framework.htm)
- [Q-SYS Reserved Functions](https://help.qsys.com/DeveloperHelp/Content/Standards_Definitions/Reserved_Functions.htm)
- [Dante Managed API](https://www.getdante.com/products/network-management/dante-managed-api/)
- [Audinate Postman examples](https://www.postman.com/audinate/dante-managed-api/overview)
