# Keenetic RCI notes

The RCI API is not officially documented, and response shapes vary between
KeeneticOS versions. Everything below was captured from a live router during
initial API exploration, using the same login flow the app itself implements.

This document is the shared source of truth for **every** platform client (the
Go web app and the iOS app), so they don't drift apart. Sanitized copies of the
responses, used by the tests of both clients, live in the shared `fixtures/`
directory at the repository root; each platform wires them into its own test
setup (the Go module reads them from `fixtures/`, the iOS target bundles them as
test resources).

## Router

- Model: **Keenetic Giga (KN-1010)**, `hw_id=KN-1010`, arch `mips`.
- Firmware: **release `4.03.C.6.3-9`**, `title 4.3.6.3`.
- Source: `GET /rci/show/version`.

## 1. Authentication

Two-step challenge-response:

1. `GET /auth` on an unauthenticated session → `401` with the headers
   `X-NDM-Realm` (`"Keenetic Giga"`) and `X-NDM-Challenge` (a random string).
2. `md5 = MD5("<login>:<realm>:<password>")` (hex).
3. `sha = SHA256("<challenge>" + md5)` (hex).
4. `POST /auth` with `{"login": "<login>", "password": "<sha>"}` → `200`, and the
   session is established via `Set-Cookie`. A standard `cookiejar` handles the
   rest.

`GET /auth` on an already-authenticated session answers `200` — that is a normal
case, not an error.

## 2. Device list — `GET /rci/show/ip/hotspot/host`

Returns **all** registered hosts (45 in the captured sample), not just the online
ones. Fields actually present:

- `mac` — the MAC address; the key used for matching.
- `name` — human-readable name. **For offline hosts it equals the MAC address**
  (there is no separate "unknown" marker — worth keeping in mind when rendering).
- `hostname` — the raw DHCP/system name; may differ from `name` and may be an
  empty string for offline hosts.
- `ip` — IP address; `"0.0.0.0"` for offline hosts.
- `active` — **this is the online/offline flag** (bool). Offline hosts have
  `active: false` and `link: "down"`.
- `via` — duplicates the MAC.
- A pile of Wi-Fi-specific fields (`rssi`, `mode`, `ssid`, `txrate`, `ap`, …),
  present only for active wireless clients and not needed here.

**There is no `policy` field in this response at all** — the current policy has
to come from somewhere else.

## 3. Current host policy — `GET /rci/show/rc/ip/hotspot/host`

A separate, shorter running-config branch (44 entries for 45 hosts in the sample;
one host has no entry here at all because it never received an explicit setting).
Fields:

- `mac`
- `permit` (bool) — whether internet access is allowed.
- `access` — the string `"permit"`, a textual duplicate of `permit`; unused.
- `policy` — **present only when a policy is explicitly assigned to the host**
  (31 of 44 entries in the sample; the other 13 have no such field, meaning the
  host runs on the default policy).

So `ListDevices` takes the list, name, IP and online flag from
`/rci/show/ip/hotspot/host`, then looks each MAC up in a map built from
`/rci/show/rc/ip/hotspot/host`. No entry, or an entry without a `policy` field,
means `policy_id = "default"`.

## 4. Policy list — `GET /rci/show/rc/ip/policy`

Returns an object (not an array) keyed by the router's internal `PolicyN` names:

```json
{
  "Policy0": { "description": "With VPN", "permit": [...] },
  "Policy1": { "description": "ru_vpn", "permit": [...] },
  "Policy2": { "description": "No VPN", "permit": [...] }
}
```

(`description` values translated from the router owner's original Russian-language
names for readability — the field itself just holds whatever free-text name was
typed into the admin panel.)

`description` is the human-readable name shown in the admin panel. `permit` is
the policy's interface list, not needed here.

`GET /rci/show/ip/policy` returns the same data plus live routing tables
(`route4`, `table4`, `mark`) — more than required, so `/rci/show/rc/ip/policy` is
used as the lighter and sufficient source.

This router has three policies, and none of them is named `Policy0`/`Policy1` in
its description — so **never treat the numeric suffix as carrying meaning**; the
display name comes strictly from `description`.

`GET /rci/show/rc` (the whole running-config in one blob) returned an empty `{}`,
so that path is unusable here.

## 5. Writing a policy and saving

Confirmed on the live device. A batch to `POST /rci/`:

```json
[
  { "ip": { "hotspot": { "host": { "mac": "<MAC>", "permit": true, "policy": "Policy2" } } } },
  { "system": { "configuration": { "save": {} } } }
]
```

The save command is mandatory — without it the change is lost on reboot. Sending
both commands in one batch also avoids losing the write if power is cut between
two separate requests.

Live check: `fa:1b:2c:3d:4e:54` (demo_iphone) was switched `Policy0` → `Policy2`,
confirmed visually on the device (VPN dropped), re-read from
`/rci/show/rc/ip/hotspot/host` where `policy` had indeed become `"Policy2"`, then
switched back to `Policy0` and confirmed by re-reading again.

### Successful write response

```json
[
  {
    "ip": { "hotspot": { "host": {
      "permit": { "status": [{ "status": "message", "code": "19007440",
        "ident": "Hotspot::Manager",
        "message": "rule \"permit\" applied to host \"fa:1b:2c:3d:4e:54\"." }] },
      "policy": { "status": [{ "status": "message", "code": "19007840",
        "ident": "Hotspot::Manager",
        "message": "policy \"Policy2\" applied to host \"fa:1b:2c:3d:4e:54\"." }] }
    } } }
  },
  {
    "system": { "configuration": { "save": {
      "status": [{ "status": "message", "code": "8912996",
        "ident": "Core::System::StartupConfig",
        "message": "saving (http/rci)." }]
    } } }
  }
]
```

The field that distinguishes success from failure is `status.status`. In the
confirmed successful case it is `"message"`. The failure shape (`"error"`) was
not reproduced live — breaking a real configuration just to observe it was not
worth it — but the
`{ "status": [{ "status": "...", "code": "...", "message": "..." }] }` structure
is common to RCI write responses. The client must inspect the `status` of every
entry rather than trusting the HTTP code: the router can answer `200` while the
body carries `status: "error"`.

## 5a. Renaming a device — `known.host`, not `ip.hotspot.host`

The `name` field returned by `/rci/show/ip/hotspot/host` (§2) is **not**
writable on that same node: a batch like

```json
[
  { "ip": { "hotspot": { "host": { "mac": "<MAC>", "name": "<new name>" } } } },
  { "system": { "configuration": { "save": {} } } }
]
```

is confirmed live to be a silent no-op — the router answers `200` with an
**empty** `{"ip":{"hotspot":{"host":{}}}}` (no `status` entries at all, unlike
a real `permit`/`policy` write, which always echoes a `status` block even on
failure), and the name is unchanged on the next read. This held both for an
unregistered host (no entry in `/rci/show/rc/ip/hotspot/host` — writing even
`permit` alone to such a host fails outright with `Hotspot::Manager: host
"<MAC>" is unregistered.`) and for a fully registered one.

The actual write path was captured from the router's own admin UI (DevTools →
Network, while renaming a device through "Мои устройства"): a separate
top-level RCI object, `known.host`:

```json
[
  { "known": { "host": { "mac": "<MAC>", "name": "<new name>" } } },
  { "system": { "configuration": { "save": {} } } }
]
```

Live check: `0a:1b:2c:3d:4e:56` (Demo-Laptop, offline) was renamed to
`RCI-Explore-KnownHost`, confirmed by re-reading
`/rci/show/ip/hotspot/host`, then reverted and re-confirmed.

### Successful write response

```json
[
  {
    "known": { "host": {
      "status": [{ "status": "message", "code": "9175042",
        "ident": "Core::KnownHosts",
        "message": "host \"RCI-Explore-KnownHost\" has been updated." }]
    } }
  },
  {
    "system": { "configuration": { "save": {
      "status": [{ "status": "message", "code": "8912996",
        "ident": "Core::System::StartupConfig",
        "message": "saving (http/rci)." }]
    } } }
  }
]
```

Same `status.status` convention as §5: `"message"` on success, and
`checkRCIErrors`/`checkRCIErrors` (shared with every other write) needs no
change to handle it correctly. `permit`/`policy` are untouched by this write
— `known.host` is a wholly separate object from `ip.hotspot.host`, so there
is no risk of resetting a device's access/policy while renaming it.

Confirmed validation rule: **names must be unique across `known.host`
records.** Writing a name already assigned to a different MAC fails with:

```json
{ "known": { "host": { "status": [{ "status": "error", "code": "...",
  "ident": "Core::KnownHosts",
  "message": "the name \"demo_watch\" is already assigned to the host 2e:1b:2c:3d:4e:55." }] } } }
```

— caught by the same `status.status != "message"` check as every other
write, surfaced as a 502 by the Go handler (`handleSetDeviceName`) with the
router's specific message logged server-side. Live-checked end-to-end
through the actual HTTP API (not just the Go client in isolation): renaming
a previously-unregistered host (`b6:1b:2c:3d:4e:57`, no prior
`ip.hotspot.host` entry — the case that fails outright for `permit`/`policy`
writes, see above) to a name already held by another MAC failed with this
exact error; freeing the name up (renaming the other host first) and
retrying succeeded and persisted.

Still not characterized: an empty name (rejected client-side before it ever
reaches the router, on both platforms — see `SetDeviceName`/`setName`), and
truncation/character limits.

## Implementation summary

The logic below is language-neutral and applies to every platform client (Go and
iOS alike); the function names happen to match the Go implementation.

- `ListDevices` merges `/rci/show/ip/hotspot/host` (name, IP, online) with
  `/rci/show/rc/ip/hotspot/host` (policy and permit, keyed by MAC); a missing
  entry or a missing `policy` field means the default policy.
- `ListPolicies` reads `/rci/show/rc/ip/policy`, uses `description` as the
  display name, and prepends a synthetic `{"id": "default", "name": "Default"}`.
- `SetPolicy` issues a single `POST /rci/` batch (policy write + save). Resetting
  to the default is `"policy": {"no": true}` — this follows the RCI convention of
  `{"no": true}` for clearing a configuration node, and was not verified live on
  its own.
- `SetDeviceName` issues a single `POST /rci/` batch against `known.host`
  (name write + save) — a separate RCI object from `SetPolicy`'s
  `ip.hotspot.host`; see §5a.
- Response checking walks the whole body; any nested `status[].status` other than
  `"message"` is treated as a failure.
