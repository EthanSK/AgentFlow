# H Chat tab zoom protocol 1

This separate protocol reads and changes Chrome's actual tab zoom. It does not select video players, send media commands, synthesize keys, or change zoom settings. Factors use scale units: `1.25` is 125%, `2` is 200%. H Chat owns absolute/relative percentage parsing and explicit repetition.

## Request and result

Post `com.ethansk.hellochat.tabZoom.request` with `userInfo["payload"]` containing one JSON object. Listen for `com.ethansk.hellochat.tabZoom.reply`, also with a JSON `payload`, and match the exact request ID. Never replay a timed-out set.

Both actions require exactly:

| Field | Type / meaning |
|---|---|
| `protocolVersion` | Integer `1` |
| `requestId` | New UUID per request |
| `action` | `inspect` or `set` |
| `issuedAt` | Integer Unix milliseconds; original 2500 ms freshness, at most 1000 ms future clock skew |
| `chromePID` | Positive Int32; caller freezes it before its first async operation |
| `chromeLaunchedAt` | Double Unix wall seconds from that exact `NSRunningApplication.launchDate` |
| `inputCounters` | Exactly four UInt32 HID-system counters: keyDown, leftMouseDown, rightMouseDown, otherMouseDown |

`set` additionally requires exactly `providerBinding` (the opaque UUID from inspect), `expectedFactor` (that inspection's actual factor), and `factor` (the desired factor, 0.25–5 inclusive). Zero/default reset, extra settings, repeat fields and non-finite values are rejected. This is the integration's explicit supported range, not a claim of Chrome's universal API range.

Freeze PID, lifetime and the four counters before inspect, and reuse them unchanged in set. Do not increment the key counter: this route emits no synthetic input. Do not replace the binding from a URL, title, another window, a new native connection or an updated observation. The binding expires at the *inspect* request's `issuedAt + 2500`; a later set does not extend it. Each binding is consumed once. Each layer remembers at most 64 fresh IDs and refuses excess capacity instead of evicting a fresh replay guard.

Results always include `protocolVersion`, `requestId`, `action`, `state`, `reason`, `stage`, `attempted`, `confirmed`, `changed` and `capabilities`.

| Field | Values / meaning |
|---|---|
| `state` | `ok`, `rejected`, `unavailable`, `uncertain` |
| `stage` | `inspect`, `prewrite`, `write`, `readback` |
| `attempted` | A setZoom invocation may have occurred; never retry on this flag or after a missing reply |
| `confirmed` | The requested observation or final actual factor is confirmed in the same context |
| `changed` | Only a confirmed factor change, not merely an attempted write |
| `reason` | Bounded fixed code; no page text, URL, raw browser error or credential |

A successful inspect also includes `providerBinding`, `providerInstanceID` (worker lifetime UUID), `windowID`, `tabID`, `factor`, `mode`, `scope`, `bindingExpiresAt`, and `defaultZoomFactor` when Chrome supplies that optional field. It is never guessed. A successful changed set includes `factor`, `previousFactor`, `requestedFactor`, the same actual settings and IDs. An already-at-factor set confirms without invoking `setZoom`.

Each confirmed set or no-op also returns a **new successor** `providerBinding`, under the original inspect expiry and unchanged proof/document/window/connection. The old token stays consumed. H Chat may use that successor for a new explicit same-occurrence revision, with a new request ID and `expectedFactor` equal to the last own confirmed factor. It retains the original inspected factor separately when computing a proportional revision; for example, a bare native step followed by “twenty” becomes originalFactor × 1.20, not lastStep × 1.20. No silence wait is added. Manual zoom, navigation, input or expiry still invalidate continuation. Uncertain or rejected results provide no continuation authority.

Before using a binding, require the successful inspect's **three** additive capabilities: `tabZoomV1`, `hostTabZoomV1`, `relayTabZoomV1`. These independently identify worker, native host and menu relay support. Older peers remain compatible with existing media protocols but cannot provide this operation; version or connection presence alone is not zoom support.

## Target and write boundary

The worker binds the focused normal Chrome window and its unique active, complete HTTP(S) tab, one root document ID, navigation/focus/zoom generations, current factor and effective settings. A constant scripting probe returns `0`, not page content. Pending navigation, unavailable document identity and manual/disabled zoom modes refuse before a write. The existing tabs/scripting/HTTP(S) permissions suffice; no permission is added.

Before inspect replies and immediately before the write, the existing native port obtains a correlated admission from its own native host. That host checks the original Chrome PID/lifetime/frontmost/counters and verifies that this host is descended from that Chrome process. The worker then checks its deadline and generations synchronously and invokes `chrome.tabs.setZoom` at most once. It re-reads factor/settings/document/context and native admission to confirm the result. The relay rechecks the original proof before delivering it.

Chrome offers **no atomic compare-and-set or document-conditioned setZoom**. A change observed before invocation is a refusal with `attempted=false`; API failure, expiry or a changed context after invocation is `uncertain` with `attempted=true`, with no retry or rollback. A request that loses its reply must also be treated as possibly performed. An unresolved write blocks another set until the actual API promise settles. Independent guard observations are not a guarantee that the OS/browser cannot change between them.

The protocol never changes `zoomSettings`, default zoom or scope. In `automatic` / `per-origin`, Chrome can apply its normal zoom effect to other same-origin tabs; `scope` reports that honestly. `manual` and `disabled` modes are unavailable because this integration cannot promise actual page scaling there.

## Isolated qualification

`node tests/test-tab-zoom.mjs` tests API targeting, deadlines, replay/binding guards, changed documents/input, modes, uncertainty and concurrent sets. `node tests/test-tab-zoom-background.mjs` runs the real worker/native-port adapter with inert Chrome APIs. `tests/HelloChatTabZoomContractTests.swift` compiles the production envelope and pure caller-proof matching without posting notifications or querying Chrome. `scripts/test.sh` includes these with existing media and native boundary regressions. Source, packaged files, loaded worker and live browser acceptance are separate evidence.
