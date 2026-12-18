# Changelog

From 1.12.0 the package version is the bridge protocol version: the number in `pubspec.yaml`, the `protocol_version` that `GET /health` answers and the first heading below are always the same (a test pins them). Protocols 1.1.0 – 1.11.1 shipped by git only, as package version 0.0.6; they are listed here by protocol. An engine names the protocol it needs when an app's bridge is older.

## 1.12.0 — 2026-12-18

* **The package version is the bridge protocol version from this release on.** `pubspec.yaml` says `1.12.0` because the bridge answers `protocol_version: "1.12.0"` on `/health`; a test (`test/bridge/package_version_test.dart`) fails when the two, or the first heading of this file, differ. Updating the package now changes the app's `pubspec.lock`, so a build shows which bridge it carries. Protocols 1.1.0 – 1.11.1 shipped by git only, as package version 0.0.6.
* **Behaviour change — a tap on a disabled control is refused instead of reported done.** A tap by key, text or semantics (with `match`/`nth`), a `near` tap, `/long_press` and `/multi_tap` answer 422 — `… is present at (x, y) but its control FilledButton "Log in" is disabled — a tap would do nothing. A tap waits for it to be enabled; to check that it stays disabled, use expect_disabled.` — when the control the target belongs to is disabled by the rule behind `/screen`'s `enabled` and the state routes. Nothing is dispatched, and the engine re-tries the step for its timeout, so a tap on a button that enables a moment later (a form that validates, a page that finishes loading) lands when it can do something. Before, the tap went down on the disabled button, nothing happened, and the step passed.
* A control is refused only when a finger would get no reaction. The control must say it is disabled itself: a Material or Cupertino control (`ElevatedButton`, `IconButton`, `CupertinoButton`, `ListTile(enabled: false)`, …) or a custom `*Button` whose inner `InkWell` / `GestureDetector` has no `onTap`. It is still tapped when anything on the pointer's path reacts: something inside it (a custom button that fires on `onTapUp`, a raw `Listener`, an enabled `GestureDetector` in a disabled tile's title, a tooltip that opens on that gesture), or a tap handler or `Listener` around it (a card or row with its own `onTap`, the picker idiom `InkWell(onTap) > TextField(enabled: false)`, a drag handle). One ancestor does not count: a page wrapper showing at least half the screen's height (a keyboard-dismissing `GestureDetector` around a form, an app-wide listener), which reacts to every tap on the page. A bare `InkWell` or `GestureDetector` with no callbacks, and a widget that is part of no control, are tapped as before. `/tap_at` (a coordinate) is not gated.
* **Behaviour change:** `/type` and `/clear_text` refuse a disabled field — `TextField(enabled: false)`, a `TextField` whose `InputDecoration` has `enabled: false`, `CupertinoTextField(enabled: false)` — with 422, naming the field. Before, the value was written into the disabled field, which no person can do. A `readOnly` field and a field that already holds keyboard focus are unchanged.
* New route `POST /placement`: where a widget is and what a person sees of it — also for a widget under an overlay, which no other route answers for. The body is `{"locators": [{key | text | semantics, match?}, …]}` with one or two locators; the answer is `{"placements": [{found, state, rect, visible_rect?, covered_by?, reason?}, …]}`, every entry read in the same frame. `state` is `visible`, `covered` (another layer is in front of all of it: a tour's scrim, an overlay entry, or the page is under a dialog, sheet or menu), `hidden_page` (under an opaque page), `off_screen` or `not_shown`. `rect` is the whole layout rect, `visible_rect` the part inside the screen and its clipping ancestors. Visible matches answer first; with none, exactly one covered match answers. Several matches are `found: false` with the count, and the route takes no `nth` (a covered widget is in no `nth` list): give the widget a key.
* `GET /screen?covered=1` adds a top-level `covered` list: the addressable widgets under an overlay, each `{type, key?, text?, semantics?, rect, covered_by}`. Flat, with no `nth`, no `scrollIndex` and no children — a covered widget cannot be tapped, only checked. Without the parameter the answer is exactly what it was, and `elements` is the same with and without it. Not listed: widgets under an opaque page, on a closing route, offstage or off screen.
* For these two reads a pointer-transparent widget (a highlight ring inside an `IgnorePointer`) is judged by paint order: drawn over the scrim it is `visible`, drawn under it `covered`. `/screen`'s `elements`, `/is_visible` and the tap gate keep judging by hit test, as before. Known limits: a pointer-transparent scrim covers nothing, and a highlight that is only painted (a `CustomPainter` hole) is no widget and has no rect — give the highlight a widget with a `ValueKey`.
* Bridge protocol 1.12.0.

## 1.11.1 — 2026-11-04

* **A field is named by what its decoration declares, and a caption beside it names it on the field routes.** The dump's `field_name` is the wrapper's `labelText`, else `hintText`, else a Cupertino `placeholder` — never a text merely drawn inside the field (a dial-code prefix, a counter). `/get_text`, `/read`, `/wait_for_text`, `/find` and `/assert_exists` with a `text` that is a caption beside a field (same row or just below, within a row's height — the rule `/type` and `/clear_text` already use) answer for that field, so `wait_text "Phone number"` asserts the phone field's value. A declared name also resolves to the field on `/is_visible`, the waits and the assertions (a filled field's hint is faded out; the field is judged instead); taps are unchanged. Known limit: a heading drawn right above an unrelated field, within a row, reads that field's value. Bridge protocol 1.11.1.

## 1.11.0 — 2026-11-03

* **No tap while a navigation is in progress.** Every tap-like gesture — a tap by key, text or semantics (with `match`/`nth`), a `near` tap, `/long_press`, `/multi_tap`, `/tap_at` and the tap that focuses a field for `/type` or `/clear_text` — is refused while a route transition runs: a page push or pop, a dialog, bottom sheet or menu opening or closing, or a back-swipe. The refusal names it (`… is present at (…) but a page transition (/checkout opening) is in progress — a tap waits for it to end.`); nothing is dispatched, and the engine re-tries the step until the transition ends or the step's timeout runs out. Flutter ignores pointers only on a closing route, so a tap on a page still sliding in, or on a dialog still opening, used to land mid-animation. Content animations (spinners, shimmers, Lottie loops) never block a tap. A field that already has focus is typed into without a tap, as before.
* A route in a part of the tree that is not showing — an inactive `CupertinoTabScaffold` tab, a go_router shell branch, an offstage overlay entry — never counts as transitioning. Its ticker is muted there but stays active, so a push or pop left mid-flight in a hidden tab read as "animating" until the tab was shown again; `/wait_for_idle` timed out and the dump's `animating` stayed true.
* **Behaviour change:** `/multi_tap` passes the same gate as `/tap`: a missing, ambiguous or occluded target is refused (422) instead of being tapped at its centre. Bridge protocol 1.11.0.

## 1.10.1 — 2026-11-03

* **A tap goes to the control the step names, or is refused.** A tap on a label or control whose pointer another control's tap handler takes first used to be reported done while that other handler ran. Two cases: on iOS, a row scrolled under the status bar of a `Scaffold` (Flutter before 3.41 lays an opaque tap detector over the top safe area; a tap there scrolls a list to its top) — the tap said `reached GestureDetector` and nothing opened; and a translucent layer with its own `onTap` stacked in front of a button (it wins the gesture arena). Now the tap gate refuses the target as covered and names the handler (`the status-bar tap area at the top of the screen …`). Before refusing, a target that can be scrolled is revealed **centred** instead of at the leading edge where it was covered, so a row under the status bar is scrolled clear of it and tapped. Visibility is unchanged: a row under the status bar is still on screen (`/screen`, `/is_visible`). Bridge protocol 1.10.1.

## 1.10.0 — 2026-11-02

* **Behaviour change — typed text is a field's value, not text on screen.** A `text` locator matches only text the app draws (labels, hints, rows), never what a text field holds: on every route, in the dump's `text_nth`, for `near` anchors and scroll targets. A value typed into a search field no longer satisfies `expect_visible` / `expect_text`, no longer blocks `expect_not_visible`, and is no longer tapped by text. A field is named by its key, by the label / hint / placeholder drawn inside it (still its name once faded) or by a caption beside it; the dump's field node carries `field_name`, and `/get_text`, `/read`, `/wait_for_text`, `/find`, `/assert_exists` answer for the field when a `text` locator names it. `/type` and `/clear_text` no longer find a field by its value. A `text_nth` recorded against an older package can shift down by one where a field echoed a row. **Update the Flutternaut desktop first:** an older engine addresses a filled unkeyed field by its value, which this package no longer matches. Bridge protocol 1.10.0.

## 1.9.0 — 2026-11-02

* **A control's selection state.** A `/screen` node that carries `enabled` also carries `selected` (true / false) when the control it belongs to declares one, or `mixed: true` (and no `selected`) for a tristate in its mixed state; `checked` is unchanged. The state is read from the accessibility flags the control declares — `Semantics(checked: | toggled: | selected: | mixed:)` inside a checkbox, switch, radio, chip, tab, segment or navigation destination, or the wrapper an app puts around its own row's tap surface. A `ListTile`'s selected highlight is not a selection state.
* New route `POST /is_selected` (a `key`, `text` or `semantics` locator with `match` and `nth`): `{found, selected | mixed, control}`, or `{found: false, reason, final?}` when the locator names no control or one that declares no selection.

## 1.8.2 — 2026-10-17

* **A tap that would do nothing is refused.** A label under an ancestor whose own hit test refuses the pointer — a `Skeletonizer` with `ignorePointers` drawing a loading page's placeholder rows, any custom `hitTest` returning false, box or sliver — is refused as taking no taps, naming that ancestor; so is a label whose frontmost hit is an ancestor that handles no taps (a page's `Material`). The engine re-tries the refusal, so the tap lands on the real row once the page has loaded.
* A non-control the pointer reached is named with only its own text, never the first text under it.

## 1.8.1 — 2026-10-13

* A gated action whose only match is on a page, dialog or sheet hidden behind another route (an opaque page pushed over it) is refused as `… is on a page hidden behind the page on top (hidden route <name>) — it cannot be acted on until that page closes`, not as `occluded or off-screen`. Still a refusal the engine re-tries; a widget covered on the top route keeps the old wording. Bridge protocol 1.8.1.

## 1.8.0 — 2026-10-08

* **A widget under one logical pixel on a side is not on screen.** The bridge counted any rect with a positive width and height as showing, so a sliver a person cannot see — the next page of a `PageView` left 0.00002 px at the screen's edge by a fractional offset (seen with `requests_inspector`, which wraps the app in a `PageView`), or a wrapper positioned at the edge — was a `/screen` node, took `scrollIndex 0` while the real list was still loading, was swiped by `/swipe` (ten swipes, nothing moved, each reported done) and counted as `on_screen`. Now at least 1 logical px of a widget must show on both sides after clipping to the screen and its clipping ancestors. A sliver is no dump node (its children are judged on their own rects), takes no `scrollIndex` and no `nth`, is no `/swipe` candidate by index or by the direction-only auto-pick, is no `near` candidate, is not visible or `on_screen` to `/is_visible` and the visibility waits and assertions (`… exists but is off-screen or clipped to under 1 px`), and a tap on it is refused as off screen (`… shows under 1 px of itself — it is on a page or part of a list that is not showing`). Bridge protocol 1.8.0.
* The direction-only `/swipe` auto-pick ranks lists by the part of them that shows (clipped to the screen and their clipping ancestors), not by their whole rect. A list mostly off screen, or a `PageView` page with a sliver of itself showing, used to win as "the screen's main list" by pixels nobody sees.
* `/swipe` reports what it did to the list it acted on. Whenever it resolved a `Scrollable` — by `key`/`text` (the list itself, the one a keyed `ListView` builds, or the list the widget sits in), by `scrollIndex`, or by the auto-pick — `data` adds `moved` (logical px the scroll position changed along its axis, by the time the response is sent — the most any list sharing the drag moved: the list, one it sits in or one inside it on the same axis, as a `NestedScrollView` scrolls its header list before the inner one) and `room` (whether the list had more than 1 logical px to move in that direction before the gesture — a list resting a fraction of a pixel short of its end has none). A swipe that moved nothing is reported, never refused: `"moved": 0, "room": true` is a list that refused the drag (`NeverScrollableScrollPhysics`, a paged list that snapped back), `"room": false` a list already at its end. A coordinate swipe (`from`/`to`), a locator swipe that involves no list on the swipe's axis, and a swipe whose list left the tree (it opened another page) carry neither field.
* `/is_visible` adds `reason` when the widget is not visible — the same text the visibility assertions give (`… is on a route hidden behind a dialog/sheet/page …`, `no widget matches key "…"`).
* A gesture nothing reacts to (a swipe on a list whose physics refuse drags, on a static label) no longer leaves the request unanswered. A gesture runs inside a post-frame callback, where waiting for the end of a frame schedules none; with nothing on screen animating, the request waited until the engine gave up and reported the app busy. Each frame the gesture waits for is now asked for.
* **Compatibility:** a `scroll_index` or text `nth` saved against an older package can shift after upgrading, and only down: slivers no longer take a number, and nothing new is numbered. Re-record the step, or read the index again from the screen.

## 1.7.0 — 2026-10-07

* **A list on a page the user cannot see no longer takes a `scrollIndex` or a part in the auto-pick.** `/screen`'s `scrollIndex`, `/swipe` with `scrollIndex` and a `/swipe` with only a direction now count exactly the scrollables the dump shows. A list on a page kept under a pushed page, a bottom sheet, a dialog or a menu, a list on a page that is closing, and a list covered at every point (a painted loading layer, a drawer's scrim) are left out. Before, they were counted: the only list showing could read `scrollIndex 3` with 0–2 nowhere on screen, and the same page could fail with `Ambiguous scroll: 3 vertical scrollables` in one session and not in the next, depending on what had been opened before it. Bridge protocol 1.7.0.
* A direction-only scroll that used to report success while a dialog or sheet covered the list (the swipe landed on its barrier and nothing moved) now fails: `No vertical scrollable is visible to scroll "up": every list on that axis is off screen, covered, or on a page that is not showing. …`. The message names what may be in the way (a dialog, bottom sheet, menu or page over the list, a loading layer, a route transition still running) instead of suggesting a scroll target: a keyed swipe would land on the cover.
* A scroll gesture starts at a point of the list that shows and takes the pointer — the centre of its visible part, else the first of four inset points that is clear — not at the centre of its whole rect. While a page slides in (16 ms into an iOS push only its left edge shows) or out (48 ms into a pop the returning list's centre is still under the closing page), and when a card sits over the list's centre, the swipe used to land off the list, move nothing and report success. When no point of the list takes the pointer (a tap layer over all of it), the swipe is refused: `Cannot swipe the vertical scrollable at scrollIndex 0 @ (…) "up": no visible point of it takes the pointer — the pointer is taken by GestureDetector`.
* A layer in front of a widget covers it only where the layer paints. A page-wide tap or pointer layer (a `GestureDetector` or `Listener`, translucent or opaque) showing a banner at the top or a mini player at the bottom used to hide everything under it from `/screen` and the visibility checks; now the parts it does not paint over are visible (`partial` where it paints over some of a widget). Widgets under such a layer appear in the dump, pass `/assert_visible` and take part in `nth`, where they did not before. Visible is not tappable: the tap gate is unchanged, so a label under an opaque tap layer is still refused as reaching the layer instead.
* A default port that is already taken is explained for the platform the app runs on. On an Android device or emulator, or an iPhone, the message now says another app with the Flutternaut bridge is probably already running on this device and holds the port (every bridged app listens on the same device port, and only one app on a device can listen on a port): stop that app, or give this build its own port with `FlutternautBridge.ensureInitialized(port: …)` and set `bridge_port` to the same number in the Flutternaut engine config. Before, it blamed iOS simulators sharing the Mac's network stack on every platform. An iOS simulator keeps that explanation; a macOS app names another Mac app or a booted simulator; Windows and Linux name another app on the computer. It still throws `FlutternautBridgeException`.
* A request can name the app it is meant for in the `X-Flutternaut-App` header (the `app` that `/health` reports). The bridge of another app refuses it with `409 Conflict` — `This bridge belongs to <app>, but the request was meant for <requested app>: another app holds the bridge port. …` — before running anything, so a step can no longer be executed (and an assertion pass) in another bridged app that took the port after the app under test stopped. `/health` always answers. Every response carries `X-Flutternaut-App` with the app that answered. Without the header nothing changes; a blank header counts as none; a bridge that does not know its app (no `app` in `/health`) neither sends the header nor refuses.
* **Compatibility:** a `scroll_index` saved by a test recorded against an older package can shift after upgrading, and only down: lists on covered pages no longer take a number, and nothing new is numbered. Re-record the step, or read the index again from the screen. A text `nth` can shift up where a duplicate under a page-wide translucent layer is now visible.

## 1.6.1 — 2026-10-05

* `/swipe` takes an optional `fling` (default `true`, the old behaviour). With `"fling": false` the finger stops before it lifts, so a list moves about the requested distance and stops; before, a 300 px swipe released at speed and the list flung on (about 890 px on a 72 px-row list), so a search for a row just below the fold could skip it. Bridge protocol 1.6.1.

## 1.6.0 — 2026-10-05

* A `semantics` locator also matches a `Semantics(identifier:)` — exactly, then case-insensitively, like a label — on every locator route (`/tap`, `/long_press`, the visibility, state and lookup routes). `Semantics(identifier: 'btn:nav:search', child: GestureDetector(…))` is tapped by `semantics: "btn:nav:search"`; the tap lands on the control the `Semantics` wraps.
* A `/screen` node carries `semantics_id` when a `Semantics` with the same bounds names it (the node's own, or one a few levels up, through a `MergeSemantics`). An identifier on a section around several controls (`section:nav:bar` on a bar) names none of them. A repeated identifier adds `semantics_id_nth`/`semantics_id_matches`, the `nth` a `semantics` locator needs.
* `near` searches through containers. An unlabeled tap surface at least half the screen tall (an app-wide `GestureDetector` such as `requests_inspector`'s long-press layer, a keyboard-dismiss wrapper) or one with readable text centered inside it (a tile) is neither a candidate nor a stop: the icon buttons inside it are found. Before, the first unlabeled control from the root hid every control under it, so an app-wide wrapper left `near` with nothing.

## 1.5.1 — 2026-10-05

* A button's label in `/screen` is text the user can see. It used to be the first text anywhere inside it, so an app-wide `GestureDetector` (a keyboard-dismiss wrapper) was listed as a full-screen button named after text on a page kept underneath. The label search now skips hidden pages, offstage tabs and faded or clipped text, and stops at a scroll view, navigator or overlay: a detector around a whole page or list is a container, not a button.
* Words name a button: `[2] Bag · 73.48` is labelled "Bag · 73.48", not its count badge "2". A control that shows only digits or an icon keeps that text.
* A node whose label was read off a descendant reports `label_rect`, the rect of that text — what a `near` locator anchored on the label measures rows by.
* A scroll, swipe, fling or drag moves past the touch slop before it waits for a frame. On an app whose next frame took longer than a long press, a scroll used to fire an `onLongPress` wrapped around the app (e.g. `requests_inspector`) instead of scrolling.
* A tap target wholly outside the screen, or clipped away by its scroll view, is refused as off screen ("it is on a page or part of a list that is not showing"), not as a route transition, when no transition is running.
* `/type` and `/clear_text` by label skip labels and fields on a page kept underneath or in an offstage tab. A form pushed over a page with the same form used to type into — or be refused as covering — the hidden page's field.

## 1.5.0 — 2026-10-04

* **`/assert_enabled`, `/assert_disabled` and `/is_enabled` answer for the control the matched widget belongs to.** A button's label answers with the button's state, a switch tile's title with the tile, a field's label with the field. Before, they read the matched widget itself: a `Text` has no state, so a disabled button addressed by its label was reported **enabled**, and so were a FAB, a `CupertinoButton`, a keyed `Padding` around a button and any widget the old table did not know. The routes now honour `match`, `semantics` and `nth`, skip pages hidden under a dialog and offstage tabs (a target scrolled out of view still counts), name the control checked (`control`) and fail as ambiguous when two controls match. A widget that is part of no control — a caption, a static `ListTile` row — fails both ways with `final: true`.
* One enabled-state rule for the `/screen` dump and the state routes, following Flutter's own definitions (`ButtonStyleButton.enabled`: `onPressed` **or** `onLongPress`). A static `ListTile` (no `onTap`) no longer reads as a disabled control, and a `GestureDetector` that only handles drags is not a tap control (it is no longer a `near` candidate either).
* `/assert_text_equals` and `/assert_text_contains` see only **visible** text — the `/assert_visible` rule. Before, they searched the whole tree, so text on a page under a dialog or in an offstage tab satisfied them.
* Every `nth` indexes one list: the visible matches in reading order, stacked copies of one control counted once. `/tap`, `/long_press`, the visibility routes, the state routes and the dump's `text_nth`/`semantics_nth` agree. A tap then checks that the chosen match takes taps, and refuses it (naming what swallows the pointer) instead of skipping it when numbering — so a duplicate behind an `IgnorePointer` keeps its number.

## 1.4.0 — 2026-10-04

* A `text` locator takes `match: "starts_with"`: the widget's own text must begin with `text`, compared case-insensitively, with the same `nth`, ambiguity and hit-test rules as `contains`. `"Free"` matches "Free Trial" but not "Start Free Trial"; a miss reads `text starting with "…"`. It works wherever `contains` does — `/tap`, `/long_press`, the visibility routes (`/is_visible`, `/assert_visible`, `/assert_not_visible`, `/wait_until_visible`, `/wait_until_gone`) and the lookups (`/find`, `/get_text`, `/assert_exists`, `/wait_for`, …). `/type`, `/clear_text`, `/scroll`, `/swipe` and `/multi_tap` still match exactly.
* With `contains` or `starts_with`, a `text` that is empty or only whitespace is rejected with HTTP 400: it would match every text, so an assertion on it would pass whatever the screen shows.
* An unknown `match` value is now rejected with HTTP 400 — `match must be "exact", "contains" or "starts_with", got "<value>"`. Before, the bridge silently matched exactly.
* `/long_press` honours `match`. Before, it ignored the field, so `match: "contains"` was silently matched exactly.
* The `contains` locator text is normalized like the text it is compared with (inline-widget placeholders dropped, surrounding whitespace trimmed), so `" Log in "` finds "Log in".
* The bridge works in **debug, profile and release** builds. The README's setup snippet is now unconditional: call `await FlutternautBridge.ensureInitialized();` and remove the call (or pass `enabled: false`) from builds you publish to a store.
* **The bridge now listens on the device's loopback interface (`127.0.0.1`) instead of every interface.** The engine reaches it the same way as before (`adb forward`, the Mac's loopback for iOS simulators, `iproxy` for iPhones), but nothing on the device's network can. Pass `ensureInitialized(bindAddress: InternetAddress.anyIPv4)` to drive a device over Wi-Fi. New: `FlutternautBridge.instance.address`.
* An Android release build without the `INTERNET` permission can't open the bridge's socket. `ensureInitialized` now says exactly that, naming the manifest line to add. Before, it blamed another app on the port.
* An internal error (a `FlutterError` thrown while serving a request) is described by its summary, description and hint in every build mode. Before, a release build kept only the first line.
* A detached render object is treated as not laid out instead of failing the request.
* Known limitation: builds made with `--obfuscate` are not supported yet.
* A tap on a label (a `Text`, an `Icon`) is no longer reported as done when the pointer would be swallowed before reaching it. An `AbsorbPointer` splash or loading layer, the Navigator right after a navigation and a list that is still scrolling now get a refusal naming the cause, e.g. `AbsorbPointer(SplashSurface)` or "a list that is still scrolling". The engine re-tries a refused step, so the tap lands once the layer is gone. A tap handler that wraps an `AbsorbPointer` field on purpose (`InkWell(child: AbsorbPointer(TextField))`, the date-picker idiom) still takes the tap. `tap_at` refuses a point an `AbsorbPointer` swallows in the same way.
* A label under a painted `AbsorbPointer` layer (a splash held over a page that is already built) is no longer visible to `/screen`, `wait_visible` or `expect_visible`. A transparent absorber, or one that wraps the label, still hides nothing.
* The tap gate and its messages work the same in profile and release builds as in debug. They used `RenderObject.debugCreator`, which Flutter sets only in debug builds, to find the widget behind a render object; the widget is now looked up in the element tree. Before this, a tap handler wrapping an `AbsorbPointer` field went unrecognized outside debug, and `reached …` showed only render-object type names.
* The hint text of an empty field is now visible in `/screen` and to the visibility checks. Before, the field's (empty) editor counted as painting over it.

## 1.3.0 — 2026-10-02

* The bridge port can be chosen at launch: when the `FLUTTERNAUT_BRIDGE_PORT` environment variable is set in the app's process, the bridge binds that port instead of the `port:` argument or the default 8500. The Flutternaut engine sets it per iOS simulator (they share the Mac's ports) so several simulators can run tests at once. Nothing to change in your app.
* A `FLUTTERNAUT_BRIDGE_PORT` that is not a TCP port (digits only, 1–65535) makes `ensureInitialized()` throw a `FlutternautBridgeException`; the bridge never falls back to 8500.
* A port that cannot be bound now throws a `FlutternautBridgeException` that names the port, where it came from (environment variable, argument or default) and, for the default, the likely cause — another simulator's app already serving the bridge. Previously the raw `SocketException` was rethrown.
* `GET /health` adds `port` (the port the bridge is bound to) and, on an iOS simulator, `device_id` (the simulator's UDID, from `SIMULATOR_UDID`; absent on physical devices, Android and desktop). Bridge protocol 1.3.0.
* `ensureInitialized({int? port})` — `port` is now nullable (omitted = 8500, as before); `FlutternautBridge.defaultPort`, `FlutternautBridge.instance.port` and `FlutternautBridgeException` are new.
* The environment is read with C `getenv` through `dart:ffi` on iOS, where `Platform.environment` is empty. No new dependency. `dart:ffi` sits behind a conditional import, so an app that also targets the web keeps compiling (the bridge itself does not run on the web).

## 1.2.0 — 2026-10-01

* `/tap` and `/long_press` report the widget the gesture reached (`hit`), so a step can say where it landed.
* A request made while the app is in the background is answered with 422 instead of being left waiting; every request is answered.
* A wait that times out carries the last reason the widget was not there or not visible.

## 1.1.0 — 2026-09-30

* `/health` identifies the bridge: `protocol_version`, `instance_id`, the `app` it runs in and `first_frame` (false until the app has drawn its first frame).
* `/screen`'s `animating` is true only while a route transition runs; continuous content animations (a spinner, a Lottie loop) are reported separately in `animations`, so waiting for idle can end.
* One visibility rule for the `/screen` dump, the waits and the assertions, with a `reason` when a widget is not visible; a widget on a route hidden by a modal or being closed is not visible; coverage is sampled at five points.
* Text is normalized on both sides of every match; the `nth` a duplicate label needs is computed by the bridge (`text_nth`, `semantics_nth`).
* New route `/tap_at`: a gated tap at a screen coordinate.
## 0.0.6 — 2026-04-10

* Add `topics` to pubspec.yaml for pub.dev discoverability.
* Add pub version and license badges to README.
* Add dates to all CHANGELOG entries.
* Add example/README.md with link to getting started guide.
* Clarify `@FlutternautView` is optional with no runtime effect.

## 0.0.5 — 2026-04-08

* Document `@FlutternautView` annotation usage in README.
* Fix stale semantics documentation — update constructors table and `excludeSemantics` behavior.

## 0.0.4 — 2026-04-08

* Add `@FlutternautView` annotation for grouping elements by view/screen.
* View annotation propagates from StatefulWidget to its State class in the generator.
* Example app with 5 screens and test data covering all actions.

## 0.0.3 — 2026-03-28

* Update installation steps with generator CLI setup.

## 0.0.2 — 2026-03-20

* Fix homepage link.

## 0.0.1 — 2026-03-10

* Initial release.
* Semantics wrapper widget with named constructors for common UI patterns.
* Optional `description` parameter for AI test authoring metadata.
