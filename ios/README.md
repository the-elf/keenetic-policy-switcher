# keenetic-policy-switcher (iOS)

[← back to the monorepo overview](../README.md)

A native SwiftUI app for a home network: it lists the devices registered on a Keenetic
router, lets you change each one's access policy (connection policy / PBR), rename it,
and favorite it. Unlike the web client, it has no server component — it talks directly
to the router's RCI API from the device, over your local network.

> ⚠️ **Unofficial project.** Not affiliated with or endorsed by Keenetic. Uses
> the router's undocumented API (RCI); behavior depends on your KeeneticOS
> version. Use at your own risk.

## ⚠️ Security

The app holds **full administrative access to your router** (the admin login and
password) on whichever device it runs on. It only works on the router's local network
(no KeenDNS/remote-access support — the router doesn't return the auth challenge headers
through an external domain). The login and router host are stored in `UserDefaults`; the
password is stored in the Keychain only, and never touches `UserDefaults`, `Info.plist`,
or source (see `Storage/KeychainStore.swift`).

## Verified on

- Router: **Keenetic Giga (KN-1010)**
- Firmware: **KeeneticOS 4.3.6.3** (release `4.03.C.6.3-9`)

The exact RCI paths and response formats captured from this router are documented in
[`docs/api-notes.md`](../docs/api-notes.md) — shared with the web client, since both
implement the same protocol independently. Other firmware versions may differ.

## Running

Requires Xcode 16+ (Swift 6, iOS 17+ deployment target).

```sh
open KeeneticPolicySwitcher.xcodeproj
```

Select the `KeeneticPolicySwitcher` scheme and run on a simulator or a device on the
same network as the router. On first launch the app shows a settings screen (no
credentials saved yet) — enter the router's host (e.g. `http://192.168.1.1`), admin
login, and password. There's no `.env`: everything is entered and stored on-device.

`project.yml` is the [XcodeGen](https://github.com/yonaskolb/XcodeGen) source of truth
for the checked-in `.xcodeproj` — if you change targets/schemes there, regenerate with
`xcodegen generate` before opening Xcode.

## Tests

```sh
xcodebuild test -project KeeneticPolicySwitcher.xcodeproj -scheme KeeneticPolicySwitcher \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

Or just `Cmd+U` in Xcode with the `KeeneticPolicySwitcher` scheme selected. All tests are
deterministic and need neither network access nor a live router: the RCI client is
tested against a mock router (`MockRouter.swift`/`MockURLProtocol.swift`), and the view
model against a mock `KeeneticClientProtocol` conformer. Fixtures — sanitized copies of
real router responses, with no real MACs or device names — live in the repo-root
[`fixtures/`](../fixtures/), shared with the Go test suite so the two platforms can't
drift out of sync; `project.yml` wires that folder in as a test resource.

## Layout

```
KeeneticPolicySwitcher/
  App.swift              # @main entry; picks Settings vs. device list, rebuilds the client on credential changes
  Models/                # Device, Policy, RCI request/response DTOs and command builders
  Networking/             # KeeneticClient (RCI over HTTP), auth, KeeneticError
  Storage/                # Settings (UserDefaults), KeychainStore (password), FavoritesStore (UserDefaults, local-only)
  ViewModels/             # DeviceListViewModel: load/setPolicy/setName/toggleFavorite, optimistic updates
  Views/                  # DeviceListView, DeviceRowView, SettingsView
KeeneticPolicySwitcherTests/
project.yml               # XcodeGen project definition
../docs/api-notes.md      # RCI paths and formats observed on a real router
../fixtures/               # shared test fixtures (see Tests above)
```

Favorites here are local to the device (`UserDefaults`) rather than shared, since this
app has no server of its own to hold shared state — unlike the web client, where
favorites are stored server-side and shared across every browser that opens the page.
