# KeeneticKit

Shared Swift core of the Keenetic Policy Switcher apps (`ios/` and `macos/`).
A local SwiftPM package — no third-party dependencies, nothing fetched from
the network. Platforms: iOS 17, macOS 14. Built in the Swift 6 language mode
(complete strict concurrency).

## What is inside

```
Sources/KeeneticKit/
  Models/        Device, Policy, RCI DTOs and command builders
  Networking/    KeeneticClient (RCI over HTTP, challenge-response auth),
                 KeeneticClientProtocol, KeeneticError, Crypto
  Storage/       Settings (host/login in UserDefaults, password in Keychain),
                 KeychainStore, FavoritesStore
  ViewModels/    DeviceListViewModel (load/setPolicy/renameDevice/favorites)
```

Only what a UI needs is `public`: `Device`, `Policy`, `KeeneticClientProtocol`,
`KeeneticClient`, `KeeneticError`, `Settings`, `FavoritesStore` and
`DeviceListViewModel` (with its `LoadState`). DTOs, command builders,
`Crypto`, `KeychainStore` and the MAC helpers are `internal`; the tests reach
them through `@testable import KeeneticKit`.

## Tests

```sh
cd shared/KeeneticKit
swift test
```

Deterministic: no network and no live router. The client is exercised against
an in-process mock router (`MockRouter` + `MockURLProtocol`), and the view
model against a mock `KeeneticClientProtocol`. They also run from Xcode on
either platform.

### Fixtures need a source checkout

The router responses the tests parse live in the repo-root
[`fixtures/`](../../fixtures/), shared with the Go test suite, so they cannot
move into the package (SwiftPM can't bundle resources above the package
root). `Tests/KeeneticKitTests/Fixtures.swift` finds that folder from its own
source path via `#filePath`. The consequence: the tests only work when the
package is checked out as part of this repository, not when it is built or
tested detached from it.
