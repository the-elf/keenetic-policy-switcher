# keenetic-policy-switcher (macOS)

[← back to the monorepo overview](../README.md)

A menu bar utility for a home network: click the icon, pick a policy for one of your
favorite devices. Like the iOS app, it has no server component and talks directly to the
Keenetic router's RCI API over the local network. All protocol, auth, storage and view-model
code lives in [`shared/KeeneticKit`](../shared/KeeneticKit/README.md); this folder holds
only the AppKit/SwiftUI platform layer.

> ⚠️ **Unofficial project.** Not affiliated with or endorsed by Keenetic. Uses the router's
> undocumented API (RCI). Use at your own risk. The app holds **full administrative access
> to your router** on this Mac; keep it on a trusted local network.

## Building and running

Requires Xcode 16+ (Swift 6) and macOS 14+.

```sh
open KeeneticPolicySwitcherMac.xcodeproj   # scheme: KeeneticPolicySwitcherMac
# or
xcodebuild -project KeeneticPolicySwitcherMac.xcodeproj -scheme KeeneticPolicySwitcherMac \
  -destination 'platform=macOS' build
```

`project.yml` is the [XcodeGen](https://github.com/yonaskolb/XcodeGen) source of truth for
the checked-in `.xcodeproj`; after editing it run `xcodegen generate`.

Core tests run from the package (`cd ../shared/KeeneticKit && swift test`). The macOS tests
(`xcodebuild ... -scheme KeeneticPolicySwitcherMac -destination 'platform=macOS' test`)
cover `MenuModelBuilder`, the menu's device ordering, and the installer's constants. The
test bundle is deliberately not hosted by the app: it compiles the AppKit-free files
`MenuModel.swift`, `MenuModelBuilder.swift` and `DeviceOrdering.swift` directly, so no
`NSApplication` or status item is ever started.

`PackagingConsistencyTests` reads `project.yml`, `build-installer.sh`, `packaging/` and this
README, and fails if they disagree about the target name, bundle identifier, installed
paths, minimum macOS, architectures or package version. Installing cannot catch that kind of
drift — the package installs fine and the login agent just points at a path that no longer
exists — so it is checked here instead. Keep the two paths under "Sharing a macOS installer"
accurate: the tests assert they are present, and they double as the uninstall instructions.

## Installing on this Mac

For your own machine, skip the package:

```sh
./install.sh
```

It builds Release, quits a running copy, replaces `/Applications/KeeneticPolicySwitcherMac.app`
and launches the result, so the menu bar icon reflects the current checkout. Nothing is set
up to start at login — that is what the installer below adds. Use `install.sh` while
developing, `build-installer.sh` when handing the app to someone else.

## Sharing a macOS installer

Run `./build-installer.sh` on the development Mac. The result is
`build/installer/PolicySwitcher-1.0.pkg`, a universal (Apple Silicon + Intel)
installer for macOS 14+. The recipient does not need Xcode or other dependencies.
The package includes only the built app and a login agent, never router settings,
passwords, or favorites. Building does not install or enable anything on this Mac.

Installation requires an administrator password and installs:

- `/Applications/KeeneticPolicySwitcherMac.app`
- `/Library/LaunchAgents/com.keeneticpolicyswitcher.macos.login.plist`

The agent opens the app once at each graphical login for **all users** of the Mac,
starting with the next login. It does not restart the app after Quit. Each user has
separate router settings and credentials. To use it immediately, open the installed
app from Applications, find the shield in the menu bar, and open Settings. Allow
local-network access when prompted. macOS background-item controls may require the
user to allow the login agent. Quit the app before installing an update.

By default the script keeps the project's development signing. This is **not a
notarized distribution**: downloaded packages/apps may be blocked by Gatekeeper.
For a trusted private copy, the recipient may need to approve the package and app
in System Settings → Privacy & Security after attempting to open them. See
[Apple's instructions](https://support.apple.com/102445).

For Developer ID distribution, provide installed signing identities and an existing
`notarytool` keychain profile (requires an Apple Developer account):

```sh
APP_SIGN_IDENTITY='Developer ID Application: Your Name (TEAMID)' \
INSTALLER_SIGN_IDENTITY='Developer ID Installer: Your Name (TEAMID)' \
NOTARY_PROFILE='your-notarytool-profile' ./build-installer.sh
```

The script submits the installer to Apple, staples the ticket, and assesses it.
The identities must belong to the project's configured development team.

To uninstall, quit the app and remove the two installed paths above with
administrator privileges, then log out and in. Router preferences and the Keychain
password are retained; use Reset in the app's Router settings first if you want to
erase them as well.

## Menu bar lifecycle

- `LSUIElement` is set: no Dock icon, no app switcher entry, no main menu. On launch the
  only thing on screen is the status item (`shield.lefthalf.filled`, template image; muted
  while the router is not configured or unreachable with no data).
- The SwiftUI `App` has only an empty `Settings {}` scene; `AppDelegate` creates
  `MenuBarController`, which owns the `NSStatusItem`, the `NSMenu` and the long-lived
  `Settings`, `FavoritesStore`, `KeeneticClient` and `DeviceListViewModel`.
- Because there is no main menu, shortcuts live on the menu items: Refresh `⌘R`,
  Settings… `⌘,`, Quit `⌘Q`. Quit is the only way to exit.
- `Settings…` opens a standard window (Router and Devices tabs). Only one such window
  exists; choosing `Settings…` again brings the existing one to the front.
- Saving or resetting in the Router tab rebuilds the client and view model immediately — no
  restart. If credentials end up incomplete the menu shows "Router not configured".

## Menu structure

The menu is data-driven in three steps: `MenuModelBuilder` (pure function over
`[Device]`, `[Policy]`, `LoadState`, in-flight MACs, favorite MACs, `hasCredentials`) returns
a `MenuModel`; `MenuRenderer` turns it into `NSMenuItem`s without making decisions;
`MenuBarController` wires the two to the view model. Device items are two-line
`attributedTitle`s (system fonts, `secondaryLabelColor`), no custom views.

Policy switching: a click calls `viewModel.setPolicy`. While a write for that MAC is in
flight its policy items are disabled and clicks are ignored; on success the menu re-renders
from view-model state with no extra request (the controller observes the view model).

**Write errors use a standard `NSAlert`** (`.warning`, one OK button, `NSApp.activate()`,
`alertMessage` cleared) — the option §7.4 prefers; an error row in the menu was not needed.
While the Settings window is the key window its own `.alert` (bound to the same
`alertMessage`) shows the error instead, so the user never gets two alerts for one failure.

## Refresh strategy

- No background polling: a closed menu means zero traffic.
- `menuWillOpen` opens the menu immediately from cached state. If the last successful load
  is older than `RefreshPolicy.cacheTTL` (10 s, `MenuBar/RefreshPolicy.swift`, the only
  place the number appears) a load starts in the background; the open menu shows
  `Updating…` and is updated in place when it finishes. The menu never waits on the network.
- `Refresh` / `Try Again` always load, ignoring the TTL. The Devices tab loads by the same
  TTL rule on appearance and has its own refresh button (also forced).
- After a successful write `lastLoadedAt` is not extended, so the next open after 10 s
  re-reads the router and confirms it.

## Settings window

- Router tab: see above. Devices tab: grouped list of all devices with favorite star,
  presence dot, inline-editable name (Enter or focus loss; a blank name is rejected by the
  core), `IP · MAC` / `Offline · MAC` caption and a policy picker that becomes
  `ProgressView` + `Updating…` during a write.
- The tab and the menu share one `DeviceListViewModel`, passed through `ViewModelHolder`
  (an observable box). When a credentials change rebuilds the view model, the open window
  switches to the new instance automatically.

## Where data lives

- Router host and login: `UserDefaults` of this app (`com.keeneticpolicyswitcher.macos`).
- Password: the macOS Keychain only, never `UserDefaults`, `Info.plist` or source.
- Favorites: `UserDefaults`, local to this Mac. Nothing is synced with the iOS app or the
  web version (there is no backend and no iCloud).

## Entitlements and signing

`KeeneticPolicySwitcherMac.entitlements` enables the App Sandbox and
`com.apple.security.network.client` (outgoing connections to the router) and nothing else.
`Info.plist` carries `NSAllowsLocalNetworking` (the router admin is plain `http://`) and
`NSLocalNetworkUsageDescription`; on macOS 15+ the system asks for Local Network
permission on first contact with the router. If it is denied, requests simply time out.

`CODE_SIGN_STYLE` is `Automatic` and `DEVELOPMENT_TEAM` is pinned to `4BD62ZB667` in
`project.yml`, so local builds are **Development-signed**. This is deliberate: an ad-hoc
signed sandboxed app has no stable Keychain identity, and the router password lives in the
Keychain. Verified: `codesign -dv` on the built product reports `TeamIdentifier=4BD62ZB667`
rather than `adhoc`, with the sandbox and network entitlements intact.

Another contributor must replace `DEVELOPMENT_TEAM` in `project.yml` with their own team id
and run `xcodegen generate`. Alternatively clear it and accept ad-hoc signing, with the
Keychain caveat: Keychain writes may fail, in which case Save shows the Keychain error and
leaves host/login untouched.
