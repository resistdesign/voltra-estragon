# Voltra for Estragon

Native application-state and cloud-service tooling for [Estragon](https://github.com/papercraftgames/Estragon) and Godot. Familiar [Voltra](https://github.com/resistdesign/voltra) client capabilities, built for Gogo, not translated React hooks.

## What's included

| Tool | Contract |
|---|---|
| `Application` | Optional explicit application scope: state, services, navigation |
| `ApplicationState` | Stable named or object-identity cells, shared across views and controllers |
| `ApplicationStateValue` | Observable value, local modification tracking, functional updates, remote publish |
| `ApplicationStateLoader` | Automatic/manual RPC, status, errors, invalidation, cancellation, latest-result protection |
| `ServiceConfig` / `Services` | Named service endpoints, base paths, timeout, authorization/token provider |
| `Service` / `RequestTicket` | Native cancellable HTTP, generic request and Voltra RPC, stable result envelopes |
| `RemoteProcedureCall` | Reusable service/path/default-argument descriptor |
| `TypeInfoORMClient` | All nine Voltra CRUD, list and relationship routes |
| `Navigation` | Observable in-memory history, route matching with path parameters |

No webview, JavaScript runtime, custom rendering engine, polling or mandatory autoload. Native Godot owns HTTP and object lifetime; Gogo's compiler owns observable property getters and signals.

## Install

Target: Godot 4.x with Estragon. Development/CI pins Estragon **v0.1.0-beta.61**, and targets the same official Linux 4.0.4 and 4.7 engine versions as Estragon.

1. Install [Estragon](https://github.com/papercraftgames/Estragon/releases/tag/v0.1.0-beta.61) using its standalone addon ZIP (extract into your project). Enable `res://addons/estragon/editor/plugin.cfg`. The toolkit itself can also work with a direct Yarn Estragon installation; use your actual installed paths in your own GGX views.
2. Install Voltra for Estragon using either distribution below (after the first release), or copy `voltra_estragon/` from a source checkout. Keep native and Gogo files together.
3. If your project uses `gogo.config.json`, append `"voltra_estragon"` to its `source_roots`; otherwise normal Estragon discovery finds it. Don't put the Gogo sources inside `node_modules`, `vendor` or `generated`, which the compiler excludes. The Estragon build service generates the files under `voltra_estragon/generated/` when you build/Play.
4. Preload the generated Gogo scripts and the native GDScript services. Create state and loaders once, outside render functions.

**Yarn distribution** (from the Godot project root, with a node_modules-based Yarn installation):

```bash
yarn add --exact --ignore-scripts @resistdesign/voltra-estragon@beta
yarn voltra-estragon-install
```

The explicit installer copies only verified toolkit sources from the npm package into `voltra_estragon/`, because Gogo excludes `node_modules` from source discovery. It does not modify project configuration, run lifecycle scripts, or overwrite unmanaged/modified sources. Close Godot before upgrading: upgrade the dependency with Yarn, then run `yarn voltra-estragon-install --update`. A previous managed installation is retained in a hidden backup; existing script UID sidecars are preserved when available. Add `"voltra_estragon"` to configured source roots yourself.

**Godot-only distribution:** download the versioned `voltra-estragon-<version>.zip` and SHA-256 checksum from [GitHub Releases](https://github.com/resistdesign/voltra-estragon/releases). Verify the checksum, then extract into a fresh project root (or back up and remove the old toolkit folder first). The ZIP contains only the toolkit directory; no Node runtime is required. For source checkouts, copy the source directory manually.

See [release policy and owner setup](docs/RELEASING.md). The registry and ZIP installation commands require a published release.

## Quick start

In your Gogo Node host (assuming standalone Estragon):

```gdscript
extends Node2D
const Element = preload("res://addons/estragon/runtime/composition/element.gd")
const Text = preload("res://addons/estragon/runtime/node/text.gd")
const App = preload("res://voltra_estragon/generated/Application.gd")
const Loader = preload("res://voltra_estragon/generated/ApplicationStateLoader.gd")
const Config = preload("res://voltra_estragon/ServiceConfig.gd")

var app: App
@bindable var profile: Loader

func _ready() -> void:
    app = App.new(self)
    var api = app.services.register(&"api", Config.new("api.example.com", "/v1"))
    profile = Loader.new(app.state.get_value(&"profile"), api, "/profile")

func build_view() -> Element:
    var name: String = "No profile"
    if profile != null and profile.value is Dictionary:
        name = str(profile.value.get("name", "Unknown"))
    return <Text text={name} />

func refresh_profile() -> void:
    await profile.make_request()
```

`profile.value`, `profile.modified`, `profile.loading`, `profile.latest_error` and `profile.status` read the existing Gogo observables. Assign `profile.value = next_value` or call `profile.set_value(next_value)` to edit the shared value. No signals to wire for rendering. Do not start requests inside `build_view()`: reactive render functions are pure descriptions, and ordinary helper calls cache their explicit arguments.

For a typed editable model, use your own class-level Gogo `@bindable` model and hydrate the JSON result into that model at an explicit boundary. Direct typed model properties work with Estragon's implicit two-way binding; the generic Variant value cell is not itself a typed input endpoint. Raw array/dictionary in-place mutation is not observed: replace the value or use `update(transform)` returning a new object.

## Shared state

```gdscript
var cell = app.state.get_value(&"settings", {"volume": 80})
cell.value = {"volume": 50}      # modified = true
cell.publish({"volume": 75})    # modified = false
cell.update(func(previous): return {"volume": previous.volume + 5})
```

Calling `get_value` with the same identifier returns the same cell. Initial values apply only when the identifier is first created. Create an application scope per independent session/feature or share one explicitly. `reset(id)` and `clear()` reset values without replacing cells, so mounted consumers remain attached.

## Services and requests

```gdscript
var api = app.services.register(&"api", Config.new("api.example.com", "/v1"))
api.config.authorization = access_token
# Or: api.config.authorization_provider = auth_model.get_access_token
var result = await api.make_remote_procedure_call("/profile", ["user-id"])
if result.status == "success":
    print(result.value)
else:
    print(result.error)
```

Voltra RPC sends a JSON array of positional arguments via POST. Standard HTTP is also supported via `make_request(path, method, body, options)`. The `start_request` / `start_remote_procedure_call` methods return a ticket with `wait()`, `cancel()`, `done`, `result` and `completed`. Completion is retained even if it happens before waiting. Requests are children of the supplied live owner Node and are cancelled when they leave the SceneTree. Each call receives a separate HTTPRequest.

All request APIs return the same result Dictionary:

- `status`: `success`, `error` or `cancelled`.
- `value`: JSON result, or text/bytes when requested; an empty response is null.
- `error`: null or `{kind, message, data}` for configuration, transport, HTTP and JSON decoding failures.
- `status_code`, `headers`: HTTP metadata (0 when no response arrived).

Options: `cancel_pending_on_new_request` (same service, method and URL), `response_type` (`json`, `text`, `bytes`), `headers` (non-reserved custom headers), `send_json_null`. Bearer tokens are resolved per request, never persisted, and rejected over HTTP unless the caller explicitly enables `allow_insecure_auth` for a trusted local fixture. Native TLS validation stays enabled. Redirects are not followed. Supply JSON-compatible plain data, or call a typed Gogo model's `to_data()`.

## Loaders

`Loader.new(cell, service, path, options)` supports:

- `args`: default positional RPC arguments; `manual` defaults to false.
- `reset_on_error`: clear the cell on an accepted error (default false).
- `cancel_pending_on_new_request`: abort older tickets owned by this loader (default false).

`make_request(args)` / `make_remote_procedure_call(args)` return the result envelope. Omitted args use the configured args; pass an empty Array to override defaults. `set_args(args, reload)` updates defaults. `invalidate()` schedules an automatic reload; manual loaders are explicitly refreshed with `make_request()`. Superseded responses never publish or emit completion. `cancel_pending_request()` invalidates current work; `dispose()` permanently disables a loader. Explicitly dispose feature-owned loaders on teardown if their service owner outlives them. A successful latest server result clears the dirty flag, including if a local edit occurred while the request was in flight (matching Voltra). Keep unsaved edits in a separate cell if desired. Distinct loaders sharing a cell coordinate through the cell but do not share request sequences.

## ORM and navigation

```gdscript
const ORM = preload("res://voltra_estragon/TypeInfoORMClient.gd")
var orm = ORM.new(api, "/orm")
var result = await orm.list("Item", {"limit": 20})
app.navigation.push("/items/42")
var route = app.navigation.match_path("/items/:id", app.navigation.path)
```

ORM methods: `create`, `read`, `update`, `delete`, `list`, `create_relationship`, `delete_relationship`, `list_relationships`, `list_related_items`. Optional trailing arguments are omitted rather than sent as null. The actual server contract determines available filters, field names and permissions. Navigation is in-memory absolute path/history and matching (literal segments or `:param`); not a browser history, platform deep-link handler, or full Voltra nested Route component. Consume `navigation.path` directly in GGX to switch views.

## Development and verification

Install the pinned Estragon standalone ZIP at this repository root. Use Python 3 for the local fixture and a Godot binary:

```bash
GODOT_BIN=/path/to/godot bash tests/run.sh
```

The script cold-builds Gogo with Estragon's actual native build service, then exercises real loopback HTTP, RPC envelopes, authorization, cancellation/stale results, shared state, automatic loading, ORM route arguments, navigation, and retained native GGX output. It rejects unexpected Godot errors and missing success markers. No external cloud access, secrets or application accounts are needed.

For the interactive example, run `python3 tests/server.py` and open the project in Godot; build/Play the Profile scene and click **Load profile**.

## Boundaries

This initial client toolkit deliberately excludes the React form renderer/TypeInfo AutoForm, the server-side API/ORM/index/IaC stack, browser routing adapters, storage/persistence and OAuth flows. It is not a port of React. Do not treat TypeInfo client compatibility or platform support as verified beyond completed test runs. Keep Estragon's own compiler/runtime as the sole rendering and reactive system.

Upstream contracts: [Voltra client state](https://github.com/resistdesign/voltra/blob/main/src/app/utils/ApplicationState.tsx), [loader](https://github.com/resistdesign/voltra/blob/main/src/app/utils/ApplicationStateLoader.tsx), [service](https://github.com/resistdesign/voltra/blob/main/src/app/utils/Service.ts), [ORM client](https://github.com/resistdesign/voltra/blob/main/src/app/utils/TypeInfoORMClient.ts), [Estragon bindables](https://github.com/papercraftgames/Estragon/blob/main/docs/BINDABLE_PROPERTIES.md).

MIT.
