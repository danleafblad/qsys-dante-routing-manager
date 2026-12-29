# Dante Routing Manager for Q-SYS

Independent experimental Q-SYS plugin for managing Dante routing through the documented Dante Managed API. Not an Audinate or Q-SYS product.

**Version 0.5.0 — development preview for Q-SYS Designer 10.5.2.** Includes eight named preset slots with expandable device rows, parent and channel checkboxes, and independent RX channel scopes, plus explicit preview/apply with readback. Only Dante Director and simulated data are supported in this build. Live recall is experimental: test only with non-production devices.

## Install or update

1. Download [Dante Routing Manager.qplug](dist/Dante%20Routing%20Manager.qplug) using the raw/download option (do not save the GitHub HTML page).
2. Close Q-SYS Designer. Replace the old file in your Windows user Documents folder under `QSC\Q-Sys Designer\Plugins` (often `%USERPROFILE%\Documents\QSC\Q-Sys Designer\Plugins`). If Documents is redirected, use the actual Documents folder.
3. Reopen Designer 10.5.2 and create a fresh blank test design. Drag **Dante Routing Manager** into the schematic from Schematic Elements > Plugins. The plugin header should say v0.5.0. Starting with a fresh design avoids relying on Designer component migration. If updating a saved v0.2 design, keep a backup: the plugin migrates schema-2 preset JSON as all-RX scope when Designer preserves the stored controls, but that Designer-level migration has not been tested.
4. Press F6 to emulate. There are three pages: Connection, Presets, and Recall.

## Test mock mode first

1. Connection: click **Load mock data**. The Home test site should contain 5 devices, including Demo Receiver and Demo Lobby.
2. Presets: select slot 01 and enter a name (e.g. Auditorium). Check the square next to Demo Receiver. Its channel count should show **4 / 4 RX**. Leave Demo Lobby unchecked.
3. Click **Capture selected routing**. Expect 3 assigned / 4 RX saved. The fourth channel is explicitly unassigned.
4. Select slot 02 and name it Lobby. Check Demo Lobby only and capture. Expect 1 assigned / 1 RX saved.
5. Connection: click **Simulate alternate routing (mock only)**. This changes both demo receivers, without HTTP requests.
6. Recall: select the Auditorium slot, click **Preview recall**, expect 4 changes across 1 receiver, and click **Apply preview**. Expect 4/4 captured RX verified. In Connection, select Demo Lobby: its source should still be Demo Playback / Left.
7. Recall the Lobby slot. Expect 1 change and 1/1 verified. Inspect Demo Lobby; its source should now be Demo Mixer / Right.
8. Create another slot. Check Demo Receiver, click the **▸** arrow next to it, and uncheck RX 2 and RX 3. The parent checkbox should display a dash and its count should show **2 / 4 RX**. Capture (1 assigned / 2 RX saved), simulate alternate routing again, and recall. Only RX 1 and RX 4 should return to their saved assignments. RX 2 and RX 3 and the Lobby receiver must be left unchanged. Alternatively, expand an unchecked receiver and check only the channels you want.
9. Save the design with the mock presets, stop emulation, and reopen/re-emulate. Load mock data again; check that slot names, selected devices and captures survive. This actual Q-SYS Designer persistence test is still needed; the automated test simulates stored control values.

## Live Director test

1. Generate a dedicated temporary API key (Settings > API Keys) scoped to the intended home/test site. Ensure the home Dante devices are enrolled and online. First try discovery and capture with a read-only key, if available.
2. Connection: enter the key and click **Connect to Director**. Select the intended site. Confirm the device/channel inventory agrees with Dante Controller.
3. Presets: use a new slot (mock and Director presets are not interchangeable). Check the receiving device(s) whose subscriptions you want to manage, expand any receiver and check/uncheck individual RX channels, then capture. **Include all RX** includes every online receiver with known RX channels and resets their channel scopes to all; unavailable/unknown devices are not silently included. Check the displayed selection and saved rows.
4. Make one harmless routing change via Dante Controller on a test receiver. Use an API key authorized for routing changes for the recall test.
5. Recall: click **Preview recall** and inspect the proposed difference. Confirm that the only change(s) involve the intended receiver. **Arm live recall** and then click **Apply preview**.
6. The plugin refreshes routing, aborts if the preview is stale, writes only differing subscriptions on selected receiver(s), and reads back status. Check the result against Dante Controller. The verification confirms reported subscription state, **not audible signal**.
7. Click **Reset / clear key** before saving/sharing the design and revoke the temporary key when done.

The key uses an unmasked temporary text field, clears on Connect and stays in Lua memory until Reset or restart. It is never stored in the preset slots. Do not save or share a design while the key is entered. No API headers or raw responses are logged. The API endpoint uses HTTPS and is fixed to Director.

## Preset behavior and limitations

- Every slot stores its own name, management mode, site ID, receiver selection, per-device channel scopes and captured assignments in a hidden Q-SYS text control. Save your `.qsys` design to persist the control state; actual Core persistence/reboot behavior and maximum storage size have not been validated.
- Capture reads fresh data and includes only the selected RX channels (all RX is the initial default for each checked receiver). Unassigned selected RX are explicitly saved; excluded RX are never changed. A device or channel selection edit invalidates that slot's old capture; other slots remain untouched. Unchecking a device removes its custom selection; checking it again includes all RX. Unchecking the last individual channel excludes the parent. Captures require at least one included RX.
- The device table has 6 receivers per page. Click **▸** to show individual checkboxes immediately below a device (one receiver expanded at a time). Channels appear one per row, with up to 12 visible per page. Each row shows its RX name, current TX channel@device subscription, and the reported API status. Use **Refresh routing** on the Presets page after external changes; this updates the displayed routing without changing the preset scope or capture. The display reflects the most recent successful read, not a continuous monitor or confirmation of audible signal. Unknown/incomplete/conflicting metadata is explicitly labeled. **Prev RX / Next RX** appears for larger receivers. Clicking a mixed (dash) parent selects all channels; unchecking an all-selected parent clears it. Expanding/collapsing alone does not alter the scope. The checkbox visuals use native flat Q-SYS toggle controls; actual Designer layout still needs hands-on verification.
- A recipe is tied to its original site and mode. Connect to the matching site to make changes, or reset a slot with **Clear slot**.
- Preview blocks missing/offline receivers or transmitters, ambiguous TX names, changed RX channel counts (all-RX mode) or selected RX identities, and incomplete subscription metadata. Device IDs and RX indices identify the receiver; TX device/channel names identify the source. Renamed sources must be recaptured. Capture is not a network/cloud backup of everything.
- Recall sends one request per changed receiver in sequence; no operation is atomically applied across multiple devices. If a request fails, later writes stop, then verification reports the actual state. Partial changes are possible. No automatic rollback in this release.
- A fresh readback retries four times for both assigned and cleared subscriptions. A response acknowledging a request is not proof of established audio. Live source changes can interrupt audio.
- Mock mode never uses the network, and neither mock preset nor captures can be applied to Director.
- No DDM support, unattended recall or control pins yet. Shared Audio Group and AES67/ST 2110 subscriptions are outside the documented Managed API's supported scope.
- Live HTTPS, actual Q-SYS UI rendering and design-storage behavior require hands-on testing. This release is not production-ready.

## Development

```sh
python3 tools/build.py
lua tests/run.lua
```

- `src/plugin.lua` — Q-SYS component, controls and page layout
- `src/model.lua` — discovery, normalized inventory, mock fixtures
- `src/preset.lua` — site/receiver/channel selection, capture, preflight, diff and readback verification
- `src/runtime.lua` — state machine, JSON slot storage, HTTPS/GraphQL operations
- `tools/build.py` — deterministic concatenation
- `tests/run.lua` — mocked Q-SYS controls, JSON codec, HTTP client and timer, tests of parent/child checkbox scope, single-column expansion, subscription readouts and refresh, device/channel pagination, v0.2 migration, independent selection, restore, scoped recall, preflight, mutation shape, explicit clear and partial failure

GitHub Actions performs a rebuild, checks that the committed plugin is current, validates Lua syntax and runs the simulated integration test suite. Those tests do not exercise Q-SYS's actual rapidjson implementation, HTTP stack, UI, or Dante Director.

## References

- [Q-SYS Basic Plugin Framework](https://help.qsys.com/DeveloperHelp/Content/Code_Examples/Basic_Plugin_Framework.htm)
- [Q-SYS Reserved Functions](https://help.qsys.com/DeveloperHelp/Content/Standards_Definitions/Reserved_Functions.htm)
- [Dante Managed API](https://www.getdante.com/products/network-management/dante-managed-api/)
- [Audinate Postman examples](https://www.postman.com/audinate/dante-managed-api/overview)
