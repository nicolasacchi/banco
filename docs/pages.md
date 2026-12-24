# Free pages (release 2, D-290)

A free page is a small interactive scene written by an agent (a 3D solid, a simulation) that the lesson's components cannot do. It runs in the
browser inside a sandboxed iframe on its own origin, is validated in the server's Chrome on eight seeds, reviewed by an independent session,
and approved by the teacher for what it shows, never for its code. It never counts for a skill state. Design: SPEC B (private); decision D-262
and D-290.

## Flow

`banco page open KEY` (the card text and a skeleton) -> `banco page submit DIR --dry-run` -> submit -> the job validates in Chrome
(`banco page status|shots`) -> `banco page-review` by another model -> the lesson pins the page (`::: page`, `revision: latest`, in an
extra card beside a still visual) -> the teacher ticks "Ho provato ..." in `approve_topic`.

## Switch and storage

`BANCO_PAGES_ENABLED=1` turns the production mount on (default 0: the mount answers 404 and a card shows poster, caption and fallback without a
button). Page bytes are the source of truth: `BANCO_PAGES_DIR` (default `$BANCO_DATA_DIR/pages`); posters and screenshots `BANCO_PAGE_SHOTS_DIR`
(default `$BANCO_DATA_DIR/page_shots`). Both are under the bind-mounted data volume in production.

## What an installer sets up

- **Environment:** `PAGES_PORT=3300` (never published), `BANCO_PAGES_ORIGIN` and `BANCO_APP_ORIGIN` (the two public addresses, each with its own host name)
  and `BANCO_PAGES_ENABLED=0` until the self-test passes.
- **The proxy** sends the pages host to `PAGES_PORT`, strips the `Cookie` and `Authorization` request headers and leaves the app's
  `Content-Security-Policy` as it is. `banco health` tells: `pages.cookie_headers_seen` must stay 0. It counts from each restart, so send one request with a cookie after every deploy.
- **The self-test, before enabling:** `CONFIRM=1 bin/rails banco:pages_selftest`, then `/teacher/pages/selftest` in Chrome, Firefox, Safari on iPadOS or iOS and
  Chrome on Android: every "bloccato" row must hold in each of them.

- **The Chrome that validates** needs WebGL 2, in software where there is no graphics card. A local Chrome (tests, CI) is started with
  `ChromeRunner::WEBGL_FLAGS` for a page with `webgl: true` and with the plain flags, `--disable-gpu` included, for everything else (lessons, items, figures: drawn
  that way they are faster and two pictures are equal to the byte). The sidecar is one Chrome for both: `--use-gl=angle --use-angle=swiftshader
  --disable-gpu-rasterization` (`docs/validation.md`) gives WebGL 2 (tried with Chrome 158 and 160), never `--disable-gpu`, with `--hide-scrollbars` as the local one has (a phone's scroll bar takes no width; without it a page 390 px wide is drawn in 375); `--enable-unsafe-swiftshader`, which a later
  Chrome may ask for, does not change a lesson's pictures more than two runs without it differ (a few levels of colour on some pixels). A page with `webgl: true` in a Chrome without it gets no verdict: the
  validation is an `error` row that says so (before D-429 it was checked only in its fallback, and passed).

## Kit 1.1 and games (D-429)

A page of kit 1.1 may import `banco` (`bridge.mjs`), `banco/game` (`game.mjs`, the round of a game) and, when it declares `three@0.186.1`, `banco/stage`
(`stage.mjs` with `shapes.mjs`: camera, light, shadow, movements, choosing by pointer and keyboard, labels). `Pages::Kit::MODULES` names them, the shell's import map
holds the ones the version has and the page may use, and the scan (`Validation::PageChecks`) allows those of the newest kit. The stage brings three add-ons of the
same tarball by itself. Signatures: `briefs/page.md`, «Games».

- **Saved state.** `banco.save(object)` sends `{type: "save", data}` (at most 4 KB); the page around it keeps it on the device and gives it back as `saved` in `init`. Nothing goes to
  the server. The kit joins saves closer than a second (6 seconds after 100 of them in 10 minutes), so the 300 messages in 10 minutes are never reached by saving.
- **`fill`.** On the page «Giochi» the frame has the height of the window: `<html data-fill>`, and the page sends no `resize`. In a lesson the frame follows the content, down too.
- **Validation with kit 1.1** adds two passes on the first full seed: the page starts from what the scripted session saved (`E-PAGE-SAVED`), and with `fill` at 1280 x 700 and
  390 x 700 nothing scrolls sideways and no control is outside (`E-PAGE-FILL`; for a page with `"game": true` in its manifest not even below the edge). The session of a
  game looks at the controls again every few actions, so it goes through the turns. `W-PAGE-DRAW`: more than 80 draw calls at rest;
  `W-PAGE-SAVED`: a game that saved nothing, so its second start was not seen. The static checks refuse a manifest that hides what the page is (`E-PAGE-FLAGS`: three
  or a WebGL context without `webgl: true`, `createGame()` without `game: true`). `fallback_it` belongs to the pass without WebGL: a page of WebGL that shows it elsewhere got no
  context from the browser and gets no verdict (`E-CHROME-UNAVAILABLE`), another page gets `E-PAGE-ERROR`.
- **One guard for the messages.** The host of the validation runs the app's own guard (`app/javascript/lesson/free_page.js`) and says what it refused (`W-PAGE-MESSAGES`; over 50:
  `E-PAGE-ERROR`, there the app takes the page away). The kit sends nothing the guard refuses: the data of an event that cannot pass (over 1 KB, over 15 levels, half an emoji) are
  left out and the event goes without them. One table of messages is tested against the three (`test/javascript/pages_kit/messages.test.mjs`).
- **A state of an older revision.** The kit takes from the saved world only the values of the same kind as the start values; when the first scene or turn throws, it tries once
  more with the same state (a phone may have no graphics to give for a moment). If that fails too, the world starts again, the rounds stay and an error is reported (validation hears it as
  `E-PAGE-SAVED`); what is stored is not touched before he has finished a turn. A game that cannot start at all shows `fallback_it`. A history too long for 4 KB forgets its oldest questions first.

## New kit versions

A released kit directory never changes (`lib/pages_kit/LOCK`, checked by `test/lib/pages_kit_test.rb`). A fix is a new directory (`1.0`, `1.1`, next `1.2`) and
`Pages::Kit::DEFAULT`; then `bin/pages-kit-lock` and `bin/revalidate-pages --kit 1.2`. The pages app serves a revision only with a kit of one of its passed validations.

## Three.js is vendored once

`vendor/pages/three@0.186.1` is the one copy of three for pages; if T10 needs three in `public/vendor`, it links or reuses this copy rather than adding a second one of about 2 MB.
