# Dante Routing Manager for Q-SYS

A Q-SYS plugin that saves and recalls Dante routing presets through Dante Director. Choose which receivers and RX channels each preset covers, capture their current subscriptions, then recall them from a button, a UCI or control logic.

- Eight named presets, each limited to the receivers and RX channels you select
- Preview of exactly what will change before you recall
- Recall writes only the differences, then reads the routing back to verify it
- A Read Only / Active lock that blocks every recall, including pin triggers
- Recall input pins, plus Routing Ready and Busy output pins
- Optional saved connection, so it reconnects after a Core restart

**Version 1.0.0.** Developed for Q-SYS Designer 10.5.2 and in production use by its author. Other Designer versions have not been checked.

> This is an independent project. It is not made, endorsed or supported by Audinate or Q-SYS. Dante is a trademark of Audinate. Recalling a preset changes live audio routing, so try it on non-critical devices first.

## Requirements

- Dante Director, with the devices you want to control enrolled and online, and an API key. Dante Domain Manager (DDM) is not supported.
- Internet access from the Core (or from the PC running Designer when emulating) to `https://api.director.dante.cloud`.

## Install or update

1. Download `Dante Routing Manager.qplug` from the [latest release](https://github.com/danleafblad/qsys-dante-routing-manager/releases/latest). GitHub may replace the spaces in the file name with dots, which is fine.
2. Close Q-SYS Designer and put the file in `Documents\QSC\Q-Sys Designer\Plugins`. When updating, back up your design and remove the old plugin file first.
3. Reopen Designer and drag **Dante Routing Manager** into the schematic from Schematic Elements > Plugins. The plugin header should say v1.0.0.

The plugin has three pages: Connection, Presets and Recall.

## First preset

1. In Dante Director, create an API key (Settings > API Keys) limited to the site you want to control. A read-only key is enough for discovery, capture and preview; recall needs a key that can change routing.
2. **Connection:** enter the key, click **Connect to Director** and select the site. Check that the device list agrees with Dante Controller.
3. **Presets:** pick a slot and name it. Check the receivers to include, or expand a receiver with **▸** to choose individual RX channels. Click **Capture selected routing**.
4. Make one harmless routing change in Dante Controller on a test receiver.
5. **Recall:** click **Preview** on the slot and check that only the expected change is listed. Switch to **ACTIVE** and click **Recall**. Switch back to **READ ONLY** when you're done.
6. Check the result in Dante Controller. Verification confirms the reported subscription state, **not audible signal**.

## API key security

The key entry is unmasked and cleared on Connect. By default, the session key lives in Lua memory only; **Save current key + site** explicitly opts into persistence using a Q-SYS embedded Custom Controls component (see Q-SYS [Storing Secrets in Plugins](https://help.qsys.com/DeveloperHelp/Content/Code_Examples/Storing_Secrets_in_Plugins.htm)). This hides the key from normal plugin UI and pins, not from anyone who can extract design state; encryption at rest is not claimed. Protect the design, Core access, exports and backups, and use a dedicated least-privilege site-scoped API key. No API secret is stored in preset slots, logs, or source code. The API endpoint uses HTTPS and is fixed to Director.

## Configure unattended startup

1. Connect to Director with the dedicated key and select the intended site.
2. Click **Save current key + site**. Confirm the displayed saved site. The default boot mode is Read Only.
3. Optionally click **Boot: Read Only** to switch to **Boot: Active**. This is independent of the current mode at the top of the window. Saving a different key or site resets this preference to Read Only.
4. Save/deploy the design and test a Core reboot (or stop/restart emulation first). The plugin uses the exact saved site ID, never the first available site. Active is enabled only after successful discovery and inventory read, and no preset is automatically recalled. Connection timeouts, HTTP 429 and 5xx errors retry with 5/15/30/60-second backoff; authentication/authorization or missing-site errors stop and remain Read Only.
5. If using startup automation, expose **Routing Ready** (output) and optionally **Busy** (output). Routing Ready is high after a successful Director connection in Active mode and stays high during recall; Busy indicates requests or operations in progress. Gate external trigger logic on readiness and avoid issuing triggers while Busy is high. Early or busy triggers are ignored, not queued. Routing Ready is not a continuous reachability monitor; every recall still reads fresh routing.
6. **Disconnect** clears only the in-memory session and cancels startup retries. **Reconnect saved** connects to the saved site using its boot mode. **Forget saved key** clears the stored entry and disconnects. Clearing does not remove credentials from previous design backups; rotate/revoke when necessary.

## Routing lock and recall control pins

- **READ ONLY** is the default unless Boot Active was explicitly configured for the saved connection; manual connect, disconnect, and switching sites return to Read Only. It prevents both UI recall and pin-triggered recall; discovery, refresh, local preset editing, capture, and preview remain available.
- **ACTIVE** permits routing changes and stays enabled until manually locked, disconnected, or a different site is selected. Reconnecting the saved site follows the saved boot mode. Switching back to Read Only during a recall prevents the next receiver write; requests already dispatched cannot be cancelled or undone. The plugin reports partial results and does not roll back.
- On Recall, each of the eight rows has a Preview and Recall button. Preview reads only. Recall (UI or pin) performs a fresh preflight; if the current preview belongs to the same slot, it also checks for stale routing before writing. Without a preview, it calculates the current scoped diff and applies only changes. Busy triggers are ignored rather than queued.
- In Designer, select the component and expose the desired **Recall Slot 01** through **Recall Slot 08** control pins (internal names `RecallSlot1` through `RecallSlot8`). Wire Q-SYS trigger outputs or logic to these inputs; each slot number remains bound to that preset regardless of the Presets editor's selection or preset name. No pin can enable Active mode.

## Preset behavior and limitations

- Every slot stores its own name, management mode, site ID, receiver selection, per-device channel scopes and captured assignments in a hidden Q-SYS text control. Save your `.qsys` design to persist the control state. The maximum preset size has not been measured; the plugin checks each save and reports an error if the data was not stored intact.
- Capture reads fresh data and includes only the selected RX channels (all RX is the initial default for each checked receiver). Unassigned selected RX are explicitly saved; excluded RX are never changed. A device or channel selection edit invalidates that slot's old capture; other slots remain untouched. Unchecking a device removes its custom selection; checking it again includes all RX. Unchecking the last individual channel excludes the parent. Captures require at least one included RX.
- Click **▸** to show individual checkboxes immediately below a device. Multiple receivers can stay expanded independently of selection. The 19-row viewport has Up/Down controls (one row) and Page controls; continuation headers identify the receiver when scrolling through a large device. Each row shows its RX name, current TX channel@device subscription, and the reported API status. Use **Refresh routing** on the Presets page after external changes; this updates the displayed routing without changing the preset scope or capture. The display reflects the most recent successful read, not a continuous monitor or confirmation of audible signal. Unknown/incomplete/conflicting metadata is explicitly labeled. Clicking a mixed (dash) parent selects all channels; unchecking an all-selected parent clears it. Expanding/collapsing alone does not alter the scope.
- A preset is tied to its original site and mode. Connect to the matching site to make changes, or reset a slot with **Clear slot**.
- Preview blocks missing/offline receivers or transmitters, ambiguous TX names, changed RX channel counts (all-RX mode) or selected RX identities, and incomplete subscription metadata. Device IDs and RX indices identify the receiver; TX device/channel names identify the source. Renamed sources must be recaptured. Capture is not a network/cloud backup of everything.
- Recall sends one request per changed receiver in sequence; no operation is atomically applied across multiple devices. If a request fails, later writes stop, then verification reports the actual state. Partial changes are possible. There is no automatic rollback.
- A fresh readback retries four times for both assigned and cleared subscriptions. A response acknowledging a request is not proof of established audio. Live source changes can interrupt audio.
- Slots saved in test mode by versions before 0.8.0 are displayed as legacy test presets; their stored values remain intact until explicitly cleared, and the plugin will not apply them to Director.
- No DDM support. Recall input pins require Active mode, an accessible matching site and a captured preset. Unattended recall after startup requires a saved connection and Boot Active, with readiness gated logic. Shared Audio Group and AES67/ST 2110 subscriptions are outside the documented Managed API's supported scope.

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

## Support

Support is best-effort. Please open a GitHub issue with your plugin version, Designer version and the text of the Status field. Never post an API key or a design file that contains a saved one.

## License

Copyright (c) 2026 Dan Leafblad. All rights reserved. Licensing terms have not been decided yet.
