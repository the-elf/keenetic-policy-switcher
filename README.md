# keenetic-policy-switcher

Change the access policy (connection policy / PBR) of devices registered on a Keenetic
router, from your phone or laptop, over the router's undocumented RCI HTTP API.

> ⚠️ **Unofficial project.** Not affiliated with or endorsed by Keenetic. Behavior depends
> on your KeeneticOS version. Use at your own risk. See [`docs/api-notes.md`](docs/api-notes.md)
> for the router/firmware this was verified against and the exact RCI paths and formats.

This is a monorepo: each platform client is an independent implementation of the same
protocol, in its own top-level directory with its own build root.

| Platform | Where | Status |
|---|---|---|
| Web (Go, self-contained binary) | [`web/`](web/README.md) | Available |
| iOS (native SwiftUI) | [`ios/`](ios/README.md) | Available |
| macOS (menu bar utility) | [`macos/`](macos/README.md) | Available, with a shareable installer |
| Shared Swift core (iOS + macOS) | [`shared/KeeneticKit`](shared/KeeneticKit/README.md) | Available |
| Android | `android/` | Planned |

The macOS client is the only one that ships as a package: `macos/build-installer.sh`
produces a universal `.pkg` that installs the app and starts it at login, so it can be
handed to someone without Xcode. See [`macos/README.md`](macos/README.md) for signing and
notarization. The other clients are built from source.

## Shared protocol source of truth

- [`docs/api-notes.md`](docs/api-notes.md) — the RCI protocol, as reverse-engineered on a
  real router: authentication, device/policy listing, writing a policy, response formats.
  The Go client and the Swift clients implement this document independently; iOS and macOS
  share one Swift implementation, `shared/KeeneticKit`.
- [`fixtures/`](fixtures/) — sanitized real router responses, shared by the Go and Swift (`shared/KeeneticKit`)
  test suites so the implementations can't quietly drift out of sync with each other.

## Security

Every client holds full administrative access to your router (the admin login and
password). Never expose a client's access, or the router's admin interface, to the
internet — keep everything inside a trusted home network. See each platform's README for
specifics.

## License

See [`LICENSE`](LICENSE).
