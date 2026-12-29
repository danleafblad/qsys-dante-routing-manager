# Dante Routing Manager for Q-SYS

Independent experimental Q-SYS plugin for managing Dante routing through the documented Dante Managed API. Not an Audinate or Q-SYS product.

**Version 0.1.0 — read-only development preview.** Target: Q-SYS Designer 10.5.2. No routing changes, presets recalled, devices renamed, or enrolment changes are implemented.

## Install and test

1. Download [Dante Routing Manager.qplug](dist/Dante%20Routing%20Manager.qplug) (use the raw/download option; do not save the GitHub HTML page).
2. On Windows, copy it to your user Documents folder under `QSC\Q-Sys Designer\Plugins` (e.g. `%USERPROFILE%\Documents\QSC\Q-Sys Designer\Plugins`). If Documents is redirected, use the actual Documents folder.
3. Open/restart Designer 10.5.2, create a blank design, and drag **Dante Routing Manager** from Schematic Elements > Plugins (user plugins) to the schematic.
4. Press F6 to emulate. Double-click the plugin and click **Load mock data**. Choose Demo Receiver and verify the four RX assignments. Click **Capture site routing** and confirm 3 assigned, 4 RX captured, 1 unavailable.
5. For a live test, create a temporary, least-privilege API key in Dante Director (Settings > API Keys) restricted to the intended home/test site. Ensure the home devices are enrolled and online. Do not use a production client's credentials.
6. Enter the test key in the API key field and click **Connect to Director**. The plugin reads sites, selects the first site and retrieves its devices and channels. Choose the desired site and device. Compare assignments with Dante Controller.
7. Click **Capture site routing** to preview the returned RX assignments. Capture includes unassigned channels and unresolved subscriptions; it is not a verified-audio snapshot. It is session-only and is cleared on refresh/site change/reset.
8. Click **Reset / clear key** before saving/sharing the Q-SYS design. Revoke the temporary key when done. Do not share a screenshot with an entered key, or commit a design containing it.

The key is entered in a normal text field (not masked), cleared immediately when Connect is pressed, and held in Lua runtime memory until reset/restart or reconnect. It is not shipped in this repository. No raw API response is logged. If an API request fails, the status field displays a generic error. HTTPS uses the fixed Director service endpoint.

Live emulation and actual Core behavior require hands-on verification. If live HTTPS fails during emulation, verify internet/DNS and API key/site permissions; try Audinate's official Postman collection with the same key. Do not disable TLS security to make the test work.

## Development

- `src/plugin.lua` — plugin definitions, control panel, layout
- `src/model.lua` — data normalization, channel display, snapshot model and mock fixture
- `src/runtime.lua` — read-only HTTPS/GraphQL requests, event handling, diagnostics
- `tools/build.py` — deterministic concatenation/build
- `tests/run.lua` — mocked Designer controls and HTTP client, request/response assertions

From the repository root:

```sh
python3 tools/build.py
lua tests/run.lua
```

Lua tests use a mock JSON codec and HTTP client. They do not prove real Q-SYS UI rendering, runtime JSON handling, TLS, or Director API compatibility. The packaged plugin uses Q-SYS's `rapidjson` and `HttpClient`.

## Roadmap

- Confirm live Director API discovery in Designer 10.5.2 Emulate mode.
- Add DDM endpoint support with secure certificate handling.
- Add multiple named preset slots and a verified persistent storage design.
- Add explicit selection of receiver devices/channels, preflight/diff, subscription mutations and verification.
- Report partial failures and offer explicit rollback.
- Add UCI/control pins, import/export and XML routing import.

## References

- [Q-SYS Basic Plugin Framework](https://help.qsys.com/DeveloperHelp/Content/Code_Examples/Basic_Plugin_Framework.htm)
- [Q-SYS Reserved Functions](https://help.qsys.com/DeveloperHelp/Content/Standards_Definitions/Reserved_Functions.htm)
- [Dante Managed API](https://www.getdante.com/products/network-management/dante-managed-api/)
- [Audinate Postman examples](https://www.postman.com/audinate/dante-managed-api/overview)
